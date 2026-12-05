import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:permission_handler/permission_handler.dart';

class BleUartEndpoint {
  final BluetoothCharacteristic txWriteChar;
  final BluetoothCharacteristic rxNotifyChar;
  final String profileLabel;

  const BleUartEndpoint({
    required this.txWriteChar,
    required this.rxNotifyChar,
    required this.profileLabel,
  });
}

/// Pure, simple BLE UART client designed for HC-05 LE / HM-10 / AT-09 / BT05 /
/// JDY / NUS modules:
/// - Connects with `mtu: null` so BLE 4.0/4.2 modules don't drop after 1-2s.
/// - Retries once on transient Android GATT Error 133 after clearing cache.
/// - Auto-discovers FFE0 (FFE1 or FFE1+FFE2), FFF0, NUS, Microchip, or generic UART.
/// - Buffers fragmented notifications and splits strictly on '\n'.
/// - Chunks outgoing lines to 20 bytes and serializes writes.
class BleUartService {
  static const Set<String> _standardServices = {'1800', '1801', '180a', '180f'};

  static const String _nusServiceUuid = '6e400001-b5a3-f393-e0a9-e50e24dcca9e';
  static const String _nusRxWriteUuid = '6e400002-b5a3-f393-e0a9-e50e24dcca9e';
  static const String _nusTxNotifyUuid = '6e400003-b5a3-f393-e0a9-e50e24dcca9e';

  static const String _microchipServiceUuid =
      '49535343-fe7d-4ae5-8fa9-9fafd205e455';
  static const String _microchipTxNotifyUuid =
      '49535343-1e4d-4bd9-ba61-23c647249616';
  static const String _microchipRxWriteUuid =
      '49535343-8841-43f4-a8d4-ecbe34729bb3';

  static const int _bleChunkBytes = 20;

  BluetoothDevice? _device;
  BleUartEndpoint? _endpoint;
  StreamSubscription<List<int>>? _rxSub;
  StreamSubscription<BluetoothConnectionState>? _connSub;

  final StringBuffer _rxBuffer = StringBuffer();
  final StreamController<String> _lineController =
      StreamController<String>.broadcast();
  final StreamController<bool> _connectionController =
      StreamController<bool>.broadcast();
  final StreamController<String> _logController =
      StreamController<String>.broadcast();

  Future<void> _writeQueue = Future.value();

  Stream<String> get incomingLines => _lineController.stream;
  Stream<bool> get connectionChanges => _connectionController.stream;
  Stream<String> get diagnosticLogs => _logController.stream;
  Stream<List<ScanResult>> get scanResults => FlutterBluePlus.scanResults;
  Stream<bool> get isScanning => FlutterBluePlus.isScanning;

  bool get isConnected => _device != null && _endpoint != null;

  Future<bool> ensurePermissions() async {
    if (!Platform.isAndroid) return true;

    final statuses = await [
      Permission.bluetoothScan,
      Permission.bluetoothConnect,
      Permission.locationWhenInUse,
    ].request();

    final scanOk = statuses[Permission.bluetoothScan]?.isGranted ?? false;
    final connectOk = statuses[Permission.bluetoothConnect]?.isGranted ?? false;
    final locOk = statuses[Permission.locationWhenInUse]?.isGranted ?? false;

    return (scanOk && connectOk) || locOk;
  }

  Future<void> ensureBluetoothOn() async {
    final adapterState = await FlutterBluePlus.adapterState.first;
    if (adapterState != BluetoothAdapterState.on) {
      if (Platform.isAndroid) {
        await FlutterBluePlus.turnOn();
      } else {
        throw Exception('Please turn on Bluetooth first.');
      }
    }
  }

  Future<void> startScan({Duration timeout = const Duration(seconds: 8)}) async {
    final granted = await ensurePermissions();
    if (!granted) {
      throw Exception(
        'Bluetooth permission denied. Allow Nearby Devices in Settings.',
      );
    }
    await ensureBluetoothOn();
    await FlutterBluePlus.stopScan();
    await FlutterBluePlus.startScan(timeout: timeout);
  }

  Future<void> stopScan() async {
    try {
      await FlutterBluePlus.stopScan();
    } catch (_) {}
  }

  Future<BleUartEndpoint> connect(BluetoothDevice device) async {
    await disconnect();
    await stopScan();
    // Let Android radio exit scan mode before initiating GATT connection
    await Future<void>.delayed(const Duration(milliseconds: 200));

    // Connect with `mtu: null` so flutter_blue_plus does NOT send requestMtu(512),
    // which causes HC-05 LE / HM-10 / CC2541 modules to drop after 1-2 seconds.
    Object? lastErr;
    for (var attempt = 1; attempt <= 2; attempt++) {
      try {
        await device.connect(
          autoConnect: false,
          mtu: null,
          timeout: const Duration(seconds: 15),
        );
        lastErr = null;
        break;
      } catch (e) {
        lastErr = e;
        _logController.add('Connect attempt $attempt failed: $e');
        try {
          await device.disconnect();
        } catch (_) {}
        if (attempt < 2) {
          await Future<void>.delayed(const Duration(milliseconds: 500));
        }
      }
    }
    if (lastErr != null) {
      throw Exception('Could not connect: $lastErr');
    }

    // Small settle pause before service discovery (helps cheap BLE 4.0 chips)
    await Future<void>.delayed(const Duration(milliseconds: 300));
    final services = await device.discoverServices();

    final endpoint = _findUartEndpoint(services);
    if (endpoint == null) {
      final found = services.map((s) => _shortUuid(s.uuid)).join(', ');
      _logController.add('Services found: [$found]');
      await device.disconnect();
      throw Exception('No BLE UART service found on this device.');
    }

    _device = device;
    _endpoint = endpoint;
    _rxBuffer.clear();

    // Small pause before enabling CCCD notifications
    await Future<void>.delayed(const Duration(milliseconds: 200));
    await endpoint.rxNotifyChar.setNotifyValue(true);
    _rxSub = endpoint.rxNotifyChar.onValueReceived.listen(feedIncomingBytes);

    var sawConnected = false;
    _connSub = device.connectionState.listen((state) {
      if (state == BluetoothConnectionState.connected) {
        sawConnected = true;
      } else if (sawConnected &&
          state == BluetoothConnectionState.disconnected) {
        final reason = device.disconnectReason;
        if (reason != null) {
          _logController.add(
            'BLE disconnected (code ${reason.code}: ${reason.description})',
          );
        }
        _cleanupLocalState();
        _connectionController.add(false);
      }
    });

    _logController.add(
      'Using ${endpoint.profileLabel} '
      '(TX:${_shortUuid(endpoint.txWriteChar.uuid)}, '
      'RX:${_shortUuid(endpoint.rxNotifyChar.uuid)})',
    );
    _connectionController.add(true);
    return endpoint;
  }

  Future<void> disconnect() async {
    final dev = _device;
    _cleanupLocalState();
    if (dev != null) {
      try {
        await dev.disconnect();
      } catch (_) {}
    }
    _connectionController.add(false);
  }

  /// Sends one ASCII command line with '\n', chunked to 20 bytes and serialized.
  Future<void> sendLine(String line) {
    final completer = Completer<void>();
    _writeQueue = _writeQueue.whenComplete(() async {
      try {
        await _writeLineInternal(line);
        completer.complete();
      } catch (err, st) {
        completer.completeError(err, st);
      }
    });
    return completer.future;
  }

  Future<void> _writeLineInternal(String line) async {
    final ep = _endpoint;
    if (ep == null) {
      throw Exception('Not connected to a Bluetooth LE device.');
    }

    final payload = utf8.encode('$line\n');
    final preferNoResp = ep.txWriteChar.properties.writeWithoutResponse;
    final canWithResp = ep.txWriteChar.properties.write;

    for (var offset = 0; offset < payload.length; offset += _bleChunkBytes) {
      final end = (offset + _bleChunkBytes < payload.length)
          ? offset + _bleChunkBytes
          : payload.length;
      final chunk = payload.sublist(offset, end);

      try {
        await ep.txWriteChar.write(chunk, withoutResponse: preferNoResp);
      } catch (e) {
        // Fallback if the module rejects writeWithoutResponse
        if (preferNoResp && canWithResp) {
          await ep.txWriteChar.write(chunk, withoutResponse: false);
        } else {
          rethrow;
        }
      }
    }
  }

  /// Exposed for unit tests: feeds raw BLE notification bytes into the '\n' framer.
  void feedIncomingBytes(List<int> bytes) {
    if (bytes.isEmpty) return;

    final chunk = utf8.decode(bytes, allowMalformed: true);
    _rxBuffer.write(chunk);

    final buffered = _rxBuffer.toString();
    if (!buffered.contains('\n')) return;

    final parts = buffered.split('\n');
    _rxBuffer.clear();

    final trailing = parts.removeLast();
    if (trailing.isNotEmpty) {
      _rxBuffer.write(trailing);
    }

    for (final rawLine in parts) {
      final clean = rawLine.replaceAll('\r', '').trim();
      if (clean.isNotEmpty) {
        _lineController.add(clean);
      }
    }
  }

  BleUartEndpoint? _findUartEndpoint(List<BluetoothService> services) {
    // 1. HM-10 / HC-05 LE / AT-09 / BT05 / JDY (service FFE0: FFE1 or FFE1+FFE2)
    for (final service in services) {
      if (_matchesShortUuid(service.uuid, 'ffe0')) {
        BluetoothCharacteristic? shared;
        BluetoothCharacteristic? notifyChar;
        BluetoothCharacteristic? writeChar;
        for (final c in service.characteristics) {
          if (_matchesShortUuid(c.uuid, 'ffe1') && _canNotify(c) && _canWrite(c)) {
            shared = c;
            break;
          }
          if (_matchesShortUuid(c.uuid, 'ffe1') && _canNotify(c)) {
            notifyChar = c;
          }
          if (_matchesShortUuid(c.uuid, 'ffe2') && _canWrite(c)) {
            writeChar = c;
          }
        }
        if (shared != null) {
          return BleUartEndpoint(
            txWriteChar: shared,
            rxNotifyChar: shared,
            profileLabel: 'BLE UART (FFE0/FFE1)',
          );
        }
        if (notifyChar != null && writeChar != null) {
          return BleUartEndpoint(
            txWriteChar: writeChar,
            rxNotifyChar: notifyChar,
            profileLabel: 'BLE UART (FFE0/FFE1+FFE2)',
          );
        }
      }
    }

    // 2. FFF0 UART modules (FFF1 notify + FFF2 write or shared)
    for (final service in services) {
      if (_matchesShortUuid(service.uuid, 'fff0')) {
        BluetoothCharacteristic? notifyChar;
        BluetoothCharacteristic? writeChar;
        for (final c in service.characteristics) {
          if (_canNotify(c) && notifyChar == null) notifyChar = c;
          if (_canWrite(c) && writeChar == null) writeChar = c;
        }
        if (notifyChar != null && writeChar != null) {
          return BleUartEndpoint(
            txWriteChar: writeChar,
            rxNotifyChar: notifyChar,
            profileLabel: 'BLE UART (FFF0)',
          );
        }
      }
    }

    // 3. Nordic UART Service (NUS)
    for (final service in services) {
      if (service.uuid.str.toLowerCase() == _nusServiceUuid) {
        BluetoothCharacteristic? txWrite;
        BluetoothCharacteristic? rxNotify;
        for (final c in service.characteristics) {
          final id = c.uuid.str.toLowerCase();
          if (id == _nusRxWriteUuid && _canWrite(c)) txWrite = c;
          if (id == _nusTxNotifyUuid && _canNotify(c)) rxNotify = c;
        }
        if (txWrite != null && rxNotify != null) {
          return BleUartEndpoint(
            txWriteChar: txWrite,
            rxNotifyChar: rxNotify,
            profileLabel: 'Nordic UART (NUS)',
          );
        }
      }
    }

    // 4. Microchip Transparent UART
    for (final service in services) {
      if (service.uuid.str.toLowerCase() == _microchipServiceUuid) {
        BluetoothCharacteristic? txWrite;
        BluetoothCharacteristic? rxNotify;
        for (final c in service.characteristics) {
          final id = c.uuid.str.toLowerCase();
          if (id == _microchipRxWriteUuid && _canWrite(c)) txWrite = c;
          if (id == _microchipTxNotifyUuid && _canNotify(c)) rxNotify = c;
        }
        if (txWrite != null && rxNotify != null) {
          return BleUartEndpoint(
            txWriteChar: txWrite,
            rxNotifyChar: rxNotify,
            profileLabel: 'Microchip UART',
          );
        }
      }
    }

    // 5. Generic fallback: any custom service with notify + write
    for (final service in services) {
      final shortId = _shortUuid(service.uuid);
      if (_standardServices.contains(shortId)) continue;

      BluetoothCharacteristic? txWrite;
      BluetoothCharacteristic? rxNotify;
      for (final c in service.characteristics) {
        if (txWrite == null && _canWrite(c)) txWrite = c;
        if (rxNotify == null && _canNotify(c)) rxNotify = c;
      }
      if (txWrite != null && rxNotify != null) {
        return BleUartEndpoint(
          txWriteChar: txWrite,
          rxNotifyChar: rxNotify,
          profileLabel: 'BLE UART (${shortId.toUpperCase()})',
        );
      }
    }

    return null;
  }

  static bool _canNotify(BluetoothCharacteristic c) =>
      c.properties.notify || c.properties.indicate;

  static bool _canWrite(BluetoothCharacteristic c) =>
      c.properties.writeWithoutResponse || c.properties.write;

  static String _shortUuid(Guid guid) {
    final s = guid.str.toLowerCase();
    if (s.length == 4) return s;
    if (s.startsWith('0000') && s.endsWith('-0000-1000-8000-00805f9b34fb')) {
      return s.substring(4, 8);
    }
    return s;
  }

  static bool _matchesShortUuid(Guid guid, String targetShort) =>
      _shortUuid(guid) == targetShort.toLowerCase();

  void _cleanupLocalState() {
    _rxSub?.cancel();
    _rxSub = null;
    _connSub?.cancel();
    _connSub = null;
    _endpoint = null;
    _device = null;
    _rxBuffer.clear();
  }

  void dispose() {
    _cleanupLocalState();
    _lineController.close();
    _connectionController.close();
    _logController.close();
  }
}
