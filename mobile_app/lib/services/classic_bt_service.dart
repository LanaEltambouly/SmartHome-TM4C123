import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';

class ClassicBtDevice {
  final String name;
  final String address;

  const ClassicBtDevice({
    required this.name,
    required this.address,
  });

  bool get isLikelyHc05 {
    final lower = name.toLowerCase();
    return lower.contains('hc-05') ||
        lower.contains('hc05') ||
        lower.contains('hc-06') ||
        lower.contains('hc06') ||
        lower.contains('smarthome') ||
        lower.contains('spp');
  }
}

/// Bridges Dart to Android's native Bluetooth Classic SPP (RFCOMM) socket
/// implemented in MainActivity.kt (used by HC-05 / HC-06 modules).
class ClassicBtService {
  static const MethodChannel _method =
      MethodChannel('com.asu.smarthome/bt_classic');
  static const EventChannel _events =
      EventChannel('com.asu.smarthome/bt_classic_events');

  final StreamController<String> _lineController =
      StreamController<String>.broadcast();
  final StreamController<bool> _connectionController =
      StreamController<bool>.broadcast();
  final StreamController<String> _errorController =
      StreamController<String>.broadcast();

  StreamSubscription<dynamic>? _eventSub;
  bool _connected = false;

  ClassicBtService() {
    if (Platform.isAndroid) {
      _eventSub = _events.receiveBroadcastStream().listen(
        _onNativeEvent,
        onError: (_) {},
      );
    }
  }

  Stream<String> get incomingLines => _lineController.stream;
  Stream<bool> get connectionChanges => _connectionController.stream;
  Stream<String> get errors => _errorController.stream;
  bool get isConnected => _connected;

  Future<bool> ensurePermissions() async {
    if (!Platform.isAndroid) return false;
    final statuses = await [
      Permission.bluetoothConnect,
      Permission.bluetoothScan,
      Permission.locationWhenInUse,
    ].request();

    final connectOk = statuses[Permission.bluetoothConnect]?.isGranted ?? false;
    final locOk = statuses[Permission.locationWhenInUse]?.isGranted ?? false;
    return connectOk || locOk;
  }

  Future<List<ClassicBtDevice>> getPairedDevices() async {
    final granted = await ensurePermissions();
    if (!granted) {
      throw Exception(
        'Bluetooth permission denied. Please allow Nearby Devices in Settings.',
      );
    }

    try {
      final raw = await _method.invokeMethod<List<dynamic>>('getBondedDevices');
      final devices = (raw ?? const []).map((item) {
        final map = Map<String, dynamic>.from(item as Map);
        return ClassicBtDevice(
          name: (map['name'] as String?) ?? 'Unnamed Device',
          address: (map['address'] as String?) ?? '',
        );
      }).toList();

      // Put HC-05 / HC-06 modules at the top of the list
      devices.sort((a, b) {
        final aScore = a.isLikelyHc05 ? 0 : 1;
        final bScore = b.isLikelyHc05 ? 0 : 1;
        if (aScore != bScore) return aScore.compareTo(bScore);
        return a.name.toLowerCase().compareTo(b.name.toLowerCase());
      });

      return devices;
    } on PlatformException catch (e) {
      throw Exception(e.message ?? 'Could not list paired Bluetooth devices.');
    }
  }

  Future<void> connect(ClassicBtDevice device) async {
    final granted = await ensurePermissions();
    if (!granted) {
      throw Exception('Bluetooth Connect permission denied.');
    }
    try {
      await _method.invokeMethod<void>('connect', {'address': device.address});
      _connected = true;
    } on PlatformException catch (e) {
      _connected = false;
      throw Exception(e.message ?? 'Could not connect to ${device.name}.');
    }
  }

  Future<void> sendLine(String line) async {
    try {
      await _method.invokeMethod<void>('sendLine', {'line': line});
    } on PlatformException catch (e) {
      throw Exception(e.message ?? 'Bluetooth Classic write failed.');
    }
  }

  Future<void> disconnect() async {
    _connected = false;
    try {
      await _method.invokeMethod<void>('disconnect');
    } catch (_) {}
  }

  void _onNativeEvent(dynamic raw) {
    if (raw is! Map) return;
    final type = raw['type'] as String?;
    if (type == 'line') {
      final line = raw['data'] as String?;
      if (line != null && line.isNotEmpty) {
        _lineController.add(line);
      }
    } else if (type == 'state') {
      final connected = raw['connected'] == true;
      _connected = connected;
      _connectionController.add(connected);
    } else if (type == 'error') {
      final msg = raw['message'] as String?;
      if (msg != null && msg.isNotEmpty) {
        _errorController.add(msg);
      }
    }
  }

  void dispose() {
    _eventSub?.cancel();
    _lineController.close();
    _connectionController.close();
    _errorController.close();
  }
}
