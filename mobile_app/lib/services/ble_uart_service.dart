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

/// Manages Bluetooth LE scanning, auto-discovery of UART characteristics
/// (HM-10/AT-09/HC-08/MLT-BT05 FFE0/FFE1, Nordic UART Service, or fallback),
/// newline-delimited RX buffering, and serialized 20-byte-safe TX writes.
class BleUartService {
  // Standard BLE GATT service UUIDs to skip during generic fallback discovery
  static const Set<String> _standardServices = {'1800', '1801', '180a', '180f'};

  static const String _hm10ServiceShort = 'ffe0';
  static const String _hm10CharShort = 'ffe1';

  static const String _nusServiceUuid = '6e400001-b5a3-f393-e0a9-e50e24dcca9e';
  static const String _nusRxWriteUuid = '6e400002-b5a3-f393-e0a9-e50e24dcca9e';
  static const String _nusTxNotifyUuid = '6e400003-b5a3-f393-e0a9-e50e24dcca9e';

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

  // Serializes BLE writes so rapid taps never collide in Android's GATT queue
  Future<void> _writeQueue = Future.value();

  Stream<String> get incomingLines => _lineController.stream;
  Stream<bool> get connectionChanges => _connectionController.stream;
  Stream<List<ScanResult>> get scanResults => FlutterBluePlus.scanResults;
  Stream<bool> get isScanning => FlutterBluePlus.isScanning;

  bool get isConnected => _device != null && _endpoint != null;

  /// Requests Android 12+ BLE permissions (or Location on Android <= 11).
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

    // On Android 12+, scan + connect are required; on <= 11, location is required.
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
        'Bluetooth permissions denied. Please allow Nearby Devices in Settings.',
      );
    }
    await ensureBluetoothOn();
    await FlutterBluePlus.stopScan();
    await FlutterBluePlus.startScan(timeout: timeout);
  }

  Future<void> stopScan() async {
    await FlutterBluePlus.stopScan();
  }

  Future<BleUartEndpoint> connect(BluetoothDevice device) async {
    await disconnect();
    await stopScan();

    await device.connect(
      autoConnect: false,
      timeout: const Duration(seconds: 10),
    );

    // Keep default 23-byte BLE MTU (requesting MTU 247 causes many cheap
    // BLE UART modules to drop the connection after 1-2 seconds).
    final services = await device.discoverServices();
    final endpoint = _findUartEndpoint(services);
    if (endpoint == null) {
      await device.disconnect();
      throw Exception(
        'No BLE UART service found on ${device.platformName.isEmpty ? device.remoteId : device.platformName}.',
      );
    }

    _device = device;
    _endpoint = endpoint;
    _rxBuffer.clear();

    await endpoint.rxNotifyChar.setNotifyValue(true);
    _rxSub = endpoint.rxNotifyChar.onValueReceived.listen(_onBytesReceived);

    var sawConnected = false;
    _connSub = device.connectionState.listen((state) {
      if (state == BluetoothConnectionState.connected) {
        sawConnected = true;
      } else if (sawConnected && state == BluetoothConnectionState.disconnected) {
        _cleanupLocalState();
        _connectionController.add(false);
      }
    });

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

  /// Sends one ASCII command line with a trailing '\n', chunked to 20-byte BLE packets.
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
    final useWithoutResponse = ep.txWriteChar.properties.writeWithoutResponse;

    for (var offset = 0; offset < payload.length; offset += _bleChunkBytes) {
      final end = (offset + _bleChunkBytes < payload.length)
          ? offset + _bleChunkBytes
          : payload.length;
      final chunk = payload.sublist(offset, end);

      await ep.txWriteChar.write(
        chunk,
        withoutResponse: useWithoutResponse,
      );
    }
  }

  void _onBytesReceived(List<int> bytes) {
    if (bytes.isEmpty) return;

    final chunk = utf8.decode(bytes, allowMalformed: true);
    _rxBuffer.write(chunk);

    final buffered = _rxBuffer.toString();
    if (!buffered.contains('\n')) return;

    final parts = buffered.split('\n');
    _rxBuffer.clear();

    // Keep any incomplete trailing fragment for the next BLE packet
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
    // 1. Priority: HM-10 / AT-09 / HC-08 / MLT-BT05 (FFE0 / FFE1)
    for (final service in services) {
      if (_matchesShortUuid(service.uuid, _hm10ServiceShort)) {
        for (final c in service.characteristics) {
          if (_matchesShortUuid(c.uuid, _hm10CharShort) &&
              _canNotify(c) &&
              _canWrite(c)) {
            return BleUartEndpoint(
              txWriteChar: c,
              rxNotifyChar: c,
              profileLabel: 'HM-10 BLE UART (FFE0/FFE1)',
            );
          }
        }
      }
    }

    // 2. Priority: Nordic UART Service (NUS)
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

    // 3. Fallback: Any custom GATT service with writable + notifiable characteristics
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
  }
}
