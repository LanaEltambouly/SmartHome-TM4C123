import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';

import '../models/door_log_entry.dart';
import '../models/smart_home_state.dart';
import '../services/ble_uart_service.dart';
import '../services/door_log_storage.dart';

/// Connects the BLE UART stream with the TM4C123 ASCII protocol:
///   App -> Board: LAMP:1|0, PLUG:1|0, LIMIT:<int>, STATUS?
///   Board -> App: TEMP:<float>, DOOR:OPEN|CLOSED, ALARM:1|0, ACK:<cmd>,
///                 and LAMP:1|0 / PLUG:1|0 in response to STATUS?
class SmartHomeController extends ChangeNotifier {
  final BleUartService ble;
  final DoorLogStorage _doorStorage;

  SmartHomeState _state = const SmartHomeState();
  SmartHomeState get state => _state;

  StreamSubscription<String>? _lineSub;
  StreamSubscription<bool>? _connSub;
  StreamSubscription<String>? _diagSub;

  // Prevents initial STATUS? snapshot from adding fake entries to the door log
  bool _awaitingStatusSnapshot = false;
  Timer? _statusSnapshotTimer;
  Timer? _lampPendingTimer;
  Timer? _plugPendingTimer;
  Timer? _limitPendingTimer;

  static const int _maxConsoleLines = 100;

  SmartHomeController({
    BleUartService? bleService,
    DoorLogStorage? doorStorage,
    bool autoLoadLog = true,
  })  : ble = bleService ?? BleUartService(),
        _doorStorage = doorStorage ?? DoorLogStorage() {
    _lineSub = ble.incomingLines.listen(_handleIncomingLine);
    _connSub = ble.connectionChanges.listen(_handleConnectionChange);
    _diagSub = ble.diagnosticLogs.listen((msg) => _appendConsole('BLE', msg));
    if (autoLoadLog) {
      _loadDoorLog();
    }
  }

  Future<void> _loadDoorLog() async {
    final saved = await _doorStorage.load();
    _update(_state.copyWith(doorLog: saved));
  }

  Future<void> connectBle(BluetoothDevice device) async {
    final name = device.platformName.trim().isNotEmpty
        ? device.platformName.trim()
        : device.remoteId.str;

    _update(_state.copyWith(
      connectionStatus: BleConnectionStatus.connecting,
      connectedDeviceName: name,
      clearError: true,
    ));

    try {
      final endpoint = await ble.connect(device);
      _update(_state.copyWith(
        connectionStatus: BleConnectionStatus.connected,
        connectedDeviceName: name,
        connectedProfileLabel: endpoint.profileLabel,
        clearError: true,
      ));
      _appendConsole('SYS', 'Connected to $name (${endpoint.profileLabel})');

      // Give HC-05 LE / HM-10 a moment after CCCD enable before sending STATUS?
      await Future<void>.delayed(const Duration(milliseconds: 350));
      if (_state.isConnected) {
        await requestStatus();
      }
    } catch (e) {
      _update(_state.copyWith(
        connectionStatus: BleConnectionStatus.disconnected,
        clearConnectedDevice: true,
        errorMessage: e.toString().replaceFirst('Exception: ', ''),
      ));
      rethrow;
    }
  }

  Future<void> disconnect() async {
    await ble.disconnect();
    _clearTimersAndDisconnectState();
    _appendConsole('SYS', 'Disconnected');
  }

  Future<void> setLamp(bool on) async {
    if (!_state.isConnected) return;
    _update(_state.copyWith(lampPending: true, clearError: true));
    _lampPendingTimer?.cancel();
    _lampPendingTimer = Timer(const Duration(seconds: 2), () {
      if (_state.lampPending) {
        _update(_state.copyWith(lampPending: false));
      }
    });
    await _sendCommand(on ? 'LAMP:1' : 'LAMP:0');
  }

  Future<void> setPlug(bool on) async {
    if (!_state.isConnected) return;
    _update(_state.copyWith(plugPending: true, clearError: true));
    _plugPendingTimer?.cancel();
    _plugPendingTimer = Timer(const Duration(seconds: 2), () {
      if (_state.plugPending) {
        _update(_state.copyWith(plugPending: false));
      }
    });
    await _sendCommand(on ? 'PLUG:1' : 'PLUG:0');
  }

  Future<void> setTempLimit(int limitC) async {
    if (!_state.isConnected) return;
    _update(_state.copyWith(limitPending: true, clearError: true));
    _limitPendingTimer?.cancel();
    _limitPendingTimer = Timer(const Duration(seconds: 2), () {
      if (_state.limitPending) {
        _update(_state.copyWith(limitPending: false));
      }
    });
    await _sendCommand('LIMIT:$limitC');
  }

  Future<void> requestStatus() async {
    if (!_state.isConnected) return;
    _awaitingStatusSnapshot = true;
    _statusSnapshotTimer?.cancel();
    _statusSnapshotTimer = Timer(const Duration(seconds: 2), () {
      _awaitingStatusSnapshot = false;
    });
    await _sendCommand('STATUS?');
  }

  Future<void> clearDoorLog() async {
    await _doorStorage.clear();
    _update(_state.copyWith(doorLog: const []));
  }

  void clearError() {
    _update(_state.copyWith(clearError: true));
  }

  Future<void> _sendCommand(String cmd) async {
    try {
      _appendConsole('TX', cmd);
      await ble.sendLine(cmd);
    } catch (e) {
      _update(_state.copyWith(
        lampPending: false,
        plugPending: false,
        limitPending: false,
        errorMessage:
            'Send failed: ${e.toString().replaceFirst('Exception: ', '')}',
      ));
    }
  }

  void _handleConnectionChange(bool connected) {
    if (connected) {
      _update(_state.copyWith(
        connectionStatus: BleConnectionStatus.connected,
        clearError: true,
      ));
    } else if (_state.connectionStatus != BleConnectionStatus.disconnected) {
      _clearTimersAndDisconnectState();
      _appendConsole('SYS', 'Connection lost');
    }
  }

  void _clearTimersAndDisconnectState() {
    _lampPendingTimer?.cancel();
    _plugPendingTimer?.cancel();
    _limitPendingTimer?.cancel();
    _statusSnapshotTimer?.cancel();
    _awaitingStatusSnapshot = false;

    _update(_state.copyWith(
      connectionStatus: BleConnectionStatus.disconnected,
      clearConnectedDevice: true,
      lampPending: false,
      plugPending: false,
      limitPending: false,
    ));
  }

  void _handleIncomingLine(String line) {
    _appendConsole('RX', line);

    if (line.startsWith('TEMP:')) {
      final value = double.tryParse(line.substring(5).trim());
      if (value != null) {
        _update(_state.copyWith(
          temperatureC: value,
          lastTempUpdated: DateTime.now(),
        ));
      }
      return;
    }

    if (line == 'DOOR:OPEN' || line == 'DOOR:CLOSED') {
      final isOpen = (line == 'DOOR:OPEN');
      final shouldLog = !_awaitingStatusSnapshot;

      if (shouldLog) {
        final entry = DoorLogEntry(isOpen: isOpen, timestamp: DateTime.now());
        final updatedLog = [entry, ..._state.doorLog];
        _update(_state.copyWith(doorOpen: isOpen, doorLog: updatedLog));
        _doorStorage.save(updatedLog);
      } else {
        _update(_state.copyWith(doorOpen: isOpen));
      }
      return;
    }

    if (line == 'ALARM:1' || line == 'ALARM:0') {
      final active = (line == 'ALARM:1');
      if (active && !_state.alarmActive) {
        HapticFeedback.heavyImpact();
      }
      _awaitingStatusSnapshot = false;
      _statusSnapshotTimer?.cancel();
      _update(_state.copyWith(alarmActive: active));
      return;
    }

    if (line == 'LAMP:1' || line == 'LAMP:0') {
      _update(_state.copyWith(lampOn: line == 'LAMP:1', lampPending: false));
      return;
    }

    if (line == 'PLUG:1' || line == 'PLUG:0') {
      _update(_state.copyWith(plugOn: line == 'PLUG:1', plugPending: false));
      return;
    }

    if (line.startsWith('ACK:')) {
      _handleAck(line.substring(4));
      return;
    }
  }

  void _handleAck(String ackedCommand) {
    if (ackedCommand == 'LAMP:1' || ackedCommand == 'LAMP:0') {
      _lampPendingTimer?.cancel();
      _update(_state.copyWith(
        lampOn: ackedCommand == 'LAMP:1',
        lampPending: false,
      ));
    } else if (ackedCommand == 'PLUG:1' || ackedCommand == 'PLUG:0') {
      _plugPendingTimer?.cancel();
      _update(_state.copyWith(
        plugOn: ackedCommand == 'PLUG:1',
        plugPending: false,
      ));
    } else if (ackedCommand.startsWith('LIMIT:')) {
      _limitPendingTimer?.cancel();
      final parsed = int.tryParse(ackedCommand.substring(6).trim());
      _update(_state.copyWith(
        tempLimitC: parsed ?? _state.tempLimitC,
        limitPending: false,
      ));
    }
  }

  void _appendConsole(String dir, String text) {
    final now = DateTime.now();
    final ts =
        '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}:${now.second.toString().padLeft(2, '0')}';
    final entry = '[$ts] $dir: $text';
    final next = [entry, ..._state.consoleLog];
    if (next.length > _maxConsoleLines) {
      next.removeRange(_maxConsoleLines, next.length);
    }
    _state = _state.copyWith(consoleLog: next);
    notifyListeners();
  }

  void _update(SmartHomeState next) {
    _state = next;
    notifyListeners();
  }

  @override
  void dispose() {
    _lampPendingTimer?.cancel();
    _plugPendingTimer?.cancel();
    _limitPendingTimer?.cancel();
    _statusSnapshotTimer?.cancel();
    _lineSub?.cancel();
    _connSub?.cancel();
    _diagSub?.cancel();
    ble.dispose();
    super.dispose();
  }
}
