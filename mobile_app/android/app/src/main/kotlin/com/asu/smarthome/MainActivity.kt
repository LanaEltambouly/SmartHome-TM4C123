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
import java.io.IOException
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
            val devices = adapter.bondedDevices.orEmpty()
                .mapNotNull { dev ->
                    val name = dev.name?.trim()
                    if (name.isNullOrEmpty()) null
                    else mapOf("name" to name, "address" to dev.address)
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
                    // Best-effort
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

    /**
     * Tries insecure RFCOMM first (most stable for HC-05 on Android 12-15 because
     * it avoids strict MITM encryption renegotiation drops), then secure RFCOMM,
     * then channel-1 reflection fallback.
     */
    @SuppressLint("MissingPermission")
    private fun connectRfcommWithFallback(device: BluetoothDevice): BluetoothSocket {
        var lastError: Exception? = null

        // 1. Insecure SPP RFCOMM (preferred for paired HC-05 modules)
        try {
            val insecure = device.createInsecureRfcommSocketToServiceRecord(SPP_UUID)
            try {
                insecure.connect()
                return insecure
            } catch (e: IOException) {
                try { insecure.close() } catch (_: IOException) {}
                lastError = e
            }
        } catch (e: Exception) {
            lastError = e
        }

        // 2. Standard secure SPP RFCOMM
        try {
            val secure = device.createRfcommSocketToServiceRecord(SPP_UUID)
            try {
                secure.connect()
                return secure
            } catch (e: IOException) {
                try { secure.close() } catch (_: IOException) {}
                lastError = e
            }
        } catch (e: Exception) {
            lastError = e
        }

        // 3. Direct RFCOMM channel 1 reflection fallback
        try {
            val method = device.javaClass.getMethod(
                "createInsecureRfcommSocket",
                Int::class.javaPrimitiveType
            )
            val fallback = method.invoke(device, 1) as BluetoothSocket
            try {
                fallback.connect()
                return fallback
            } catch (e: IOException) {
                try { fallback.close() } catch (_: IOException) {}
                lastError = e
            }
        } catch (e: Exception) {
            lastError = e
        }

        throw IOException(lastError?.message ?: "RFCOMM connection failed")
    }

    /**
     * Raw byte-stream reader (matches Serial Bluetooth Terminal behavior):
     * buffers ASCII bytes and emits complete '\n'-terminated lines.
     */
    private fun startReaderThread(socket: BluetoothSocket) {
        val thread = Thread {
            val buffer = ByteArray(1024)
            val lineBuf = StringBuilder()
            var disconnectReason: String? = null

            try {
                val input = socket.inputStream
                while (!Thread.currentThread().isInterrupted && activeSocket === socket) {
                    val count = input.read(buffer)
                    if (count < 0) {
                        disconnectReason = "Remote closed connection (EOF)"
                        break
                    }
                    if (count == 0) continue

                    for (i in 0 until count) {
                        val ch = (buffer[i].toInt() and 0xFF).toChar()
                        if (ch == '\n') {
                            val line = lineBuf.toString().replace("\r", "").trim()
                            lineBuf.setLength(0)
                            if (line.isNotEmpty()) {
                                emitEvent(mapOf("type" to "line", "data" to line))
                            }
                        } else if (ch != '\r' && lineBuf.length < 256) {
                            lineBuf.append(ch)
                        }
                    }
                }
            } catch (e: IOException) {
                disconnectReason = e.message ?: "Bluetooth socket IO error"
            } finally {
                if (activeSocket === socket) {
                    disconnectReason?.let { reason ->
                        emitEvent(mapOf("type" to "error", "message" to reason))
                    }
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
                val bytes = "$line\n".toByteArray(Charsets.ISO_8859_1)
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
