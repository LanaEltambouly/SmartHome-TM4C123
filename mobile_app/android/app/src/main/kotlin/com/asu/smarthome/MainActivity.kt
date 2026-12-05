package com.asu.smarthome

import android.annotation.SuppressLint
import android.bluetooth.BluetoothAdapter
import android.bluetooth.BluetoothDevice
import android.bluetooth.BluetoothManager
import android.bluetooth.BluetoothSocket
import android.content.Context
import android.os.Handler
import android.os.Looper
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel
import java.io.BufferedReader
import java.io.IOException
import java.io.InputStreamReader
import java.io.OutputStream
import java.util.UUID
import java.util.concurrent.Executors

class MainActivity : FlutterActivity() {
    companion object {
        private const val METHOD_CHANNEL = "com.asu.smarthome/bt_classic"
        private const val EVENT_CHANNEL = "com.asu.smarthome/bt_classic_events"
        private val SPP_UUID: UUID = UUID.fromString("00001101-0000-1000-8000-00805F9B34FB")
    }

    private val mainHandler = Handler(Looper.getMainLooper())
    private val ioExecutor = Executors.newSingleThreadExecutor()
    private val writeExecutor = Executors.newSingleThreadExecutor()

    private var eventSink: EventChannel.EventSink? = null
    @Volatile
    private var activeSocket: BluetoothSocket? = null
    @Volatile
    private var outputStream: OutputStream? = null
    @Volatile
    private var readThread: Thread? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        EventChannel(flutterEngine.dartExecutor.binaryMessenger, EVENT_CHANNEL)
            .setStreamHandler(object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                    eventSink = events
                }

                override fun onCancel(arguments: Any?) {
                    eventSink = null
                }
            })

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, METHOD_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "getBondedDevices" -> handleGetBondedDevices(result)
                    "connect" -> {
                        val address = call.argument<String>("address")
                        if (address.isNullOrBlank()) {
                            result.error("INVALID_ARG", "Missing Bluetooth MAC address.", null)
                        } else {
                            handleConnect(address, result)
                        }
                    }
                    "sendLine" -> {
                        val line = call.argument<String>("line") ?: ""
                        handleSendLine(line, result)
                    }
                    "disconnect" -> {
                        closeSocket(notifyFlutter = true)
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun getBluetoothAdapter(): BluetoothAdapter? {
        val manager = getSystemService(Context.BLUETOOTH_SERVICE) as? BluetoothManager
        return manager?.adapter
    }

    @SuppressLint("MissingPermission")
    private fun handleGetBondedDevices(result: MethodChannel.Result) {
        try {
            val adapter = getBluetoothAdapter()
            if (adapter == null) {
                result.error("NO_BT", "This device does not support Bluetooth.", null)
                return
            }
            if (!adapter.isEnabled) {
                result.error("BT_OFF", "Please turn on Bluetooth first.", null)
                return
            }
            val devices = adapter.bondedDevices.orEmpty().map { dev ->
                mapOf(
                    "name" to (dev.name ?: "Unnamed Device"),
                    "address" to dev.address
                )
            }
            result.success(devices)
        } catch (se: SecurityException) {
            result.error(
                "PERMISSION_DENIED",
                "Bluetooth permission denied. Allow Nearby Devices in Settings.",
                se.message
            )
        } catch (e: Exception) {
            result.error("BT_ERROR", e.message ?: "Failed to list paired devices.", null)
        }
    }

    @SuppressLint("MissingPermission")
    private fun handleConnect(address: String, result: MethodChannel.Result) {
        ioExecutor.execute {
            closeSocket(notifyFlutter = false)
            try {
                val adapter = getBluetoothAdapter()
                    ?: throw IOException("This device does not support Bluetooth.")
                if (!adapter.isEnabled) {
                    throw IOException("Please turn on Bluetooth first.")
                }

                try {
                    adapter.cancelDiscovery()
                } catch (_: SecurityException) {
                    // Discovery cancellation is best-effort
                }

                val device: BluetoothDevice = adapter.getRemoteDevice(address)
                val socket = connectRfcommWithFallback(device)

                activeSocket = socket
                outputStream = socket.outputStream
                startReaderThread(socket)

                emitEvent(mapOf("type" to "state", "connected" to true))
                mainHandler.post { result.success(null) }
            } catch (se: SecurityException) {
                mainHandler.post {
                    result.error(
                        "PERMISSION_DENIED",
                        "Bluetooth Connect permission denied.",
                        se.message
                    )
                }
            } catch (e: Exception) {
                closeSocket(notifyFlutter = false)
                mainHandler.post {
                    result.error(
                        "CONNECT_FAILED",
                        "Could not connect to HC-05 ($address): ${e.message ?: "check power & pairing"}",
                        null
                    )
                }
            }
        }
    }

    @SuppressLint("MissingPermission")
    private fun connectRfcommWithFallback(device: BluetoothDevice): BluetoothSocket {
        val secure = device.createRfcommSocketToServiceRecord(SPP_UUID)
        try {
            secure.connect()
            return secure
        } catch (primaryError: IOException) {
            try {
                secure.close()
            } catch (_: IOException) {
            }
            // Fallback to insecure RFCOMM (helps with some HC-05 modules on newer Android)
            val insecure = device.createInsecureRfcommSocketToServiceRecord(SPP_UUID)
            try {
                insecure.connect()
                return insecure
            } catch (_: IOException) {
                try {
                    insecure.close()
                } catch (_: IOException) {
                }
                throw primaryError
            }
        }
    }

    private fun startReaderThread(socket: BluetoothSocket) {
        val thread = Thread {
            try {
                val reader = BufferedReader(InputStreamReader(socket.inputStream, Charsets.UTF_8))
                while (!Thread.currentThread().isInterrupted && activeSocket === socket) {
                    val line = reader.readLine() ?: break
                    val clean = line.replace("\r", "").trim()
                    if (clean.isNotEmpty()) {
                        emitEvent(mapOf("type" to "line", "data" to clean))
                    }
                }
            } catch (_: IOException) {
                // Socket closed or out of range
            } finally {
                if (activeSocket === socket) {
                    closeSocket(notifyFlutter = true)
                }
            }
        }
        thread.isDaemon = true
        readThread = thread
        thread.start()
    }

    private fun handleSendLine(line: String, result: MethodChannel.Result) {
        writeExecutor.execute {
            try {
                val out = outputStream
                    ?: throw IOException("Not connected to HC-05.")
                val bytes = "$line\n".toByteArray(Charsets.UTF_8)
                out.write(bytes)
                out.flush()
                mainHandler.post { result.success(null) }
            } catch (e: Exception) {
                mainHandler.post {
                    result.error("WRITE_FAILED", e.message ?: "Bluetooth send failed.", null)
                }
            }
        }
    }

    private fun closeSocket(notifyFlutter: Boolean) {
        val sock = activeSocket
        activeSocket = null
        outputStream = null
        readThread?.interrupt()
        readThread = null
        if (sock != null) {
            try {
                sock.close()
            } catch (_: IOException) {
            }
        }
        if (notifyFlutter) {
            emitEvent(mapOf("type" to "state", "connected" to false))
        }
    }

    private fun emitEvent(payload: Map<String, Any>) {
        mainHandler.post {
            eventSink?.success(payload)
        }
    }

    override fun onDestroy() {
        closeSocket(notifyFlutter = false)
        ioExecutor.shutdownNow()
        writeExecutor.shutdownNow()
        super.onDestroy()
    }
}
