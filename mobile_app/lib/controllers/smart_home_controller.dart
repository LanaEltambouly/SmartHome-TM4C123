import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';

import '../models/door_log_entry.dart';
import '../models/smart_home_state.dart';
import '../services/ble_uart_service.dart';
import '../services/classic_bt_service.dart';
import '../services/door_log_storage.dart';

enum _ActiveTransport { none, classic, ble }

/// Connects Bluetooth (HC-05 Classic SPP or BLE UART) with the TM4C123 protocol:
///   App -> Board: LAMP:1|0, PLUG:1|0, LIMIT:<int>, STATUS?
///   Board -> App: TEMP:<float>, DOOR:OPEN|CLOSED, ALARM:1|0, ACK:<cmd>,
///                 and LAMP:1|0 / PLUG:1|0 in response to STATUS?
class SmartHomeController extends ChangeNotifier {
  final ClassicBtService classicBt;
  final BleUartService ble;
  final DoorLogStorage _doorStorage;

  SmartHomeState _state = const SmartHomeState();
  SmartHomeState get state => _state;

  _ActiveTransport _transport = _ActiveTransport.none;

  StreamSubscription<String>? _classicLineSub;
  StreamSubscription<bool>? _classicConnSub;
  StreamSubscription<String>? _classicErrSub;
  StreamSubscription<String>? _bleLineSub;
  StreamSubscription<bool>? _bleConnSub;

  // Prevents initial STATUS? snapshot from adding fake entries to the door log
  bool _awaitingStatusSnapshot = false;
  Timer? _statusSnapshotTimer;
  Timer? _lampPendingTimer;
  Timer? _plugPendingTimer;
  Timer? _limitPendingTimer;

  static const int _maxConsoleLines = 100;

  SmartHomeController({
    ClassicBtService? classicBtService,
    BleUartService? bleService,
    DoorLogStorage? doorStorage,
  })  : classicBt = classicBtService ?? ClassicBtService(),
        ble = bleService ?? BleUartService(),
        _doorStorage = doorStorage ?? DoorLogStorage() {
    _classicLineSub = classicBt.incomingLines.listen((line) {
      if (_transport == _ActiveTransport.classic) _handleIncomingLine(line);
    });
    _classicConnSub = classicBt.connectionChanges.listen((connected) {
      if (_transport == _ActiveTransport.classic) {
        _handleConnectionChange(connected);
      }
    });
    _classicErrSub = classicBt.errors.listen((msg) {
      _appendConsole('ERR', msg);
    });
    _bleLineSub = ble.incomingLines.listen((line) {
      if (_transport == _ActiveTransport.ble) _handleIncomingLine(line);
    });
    _bleConnSub = ble.connectionChanges.listen((connected) {
      if (_transport == _ActiveTransport.ble) {
        _handleConnectionChange(connected);
      }
    });
    _loadDoorLog();
  }

  Future<void> _loadDoorLog() async {
    final saved = await _doorStorage.load();
    _update(_state.copyWith(doorLog: saved));
  }

  Future<void> connectClassic(ClassicBtDevice device) async {
    await disconnect();
    _transport = _ActiveTransport.classic;

    _update(_state.copyWith(
      connectionStatus: BleConnectionStatus.connecting,
      connectedDeviceName: device.name,
      clearError: true,
    ));

    try {
      await classicBt.connect(device);
      _update(_state.copyWith(
        connectionStatus: BleConnectionStatus.connected,
        connectedDeviceName: device.name,
        connectedProfileLabel: 'HC-05 Classic (SPP)',
        clearError: true,
      ));
      _appendConsole('SYS', 'Connected to ${device.name} (HC-05 Classic SPP)');

      await Future<void>.delayed(const Duration(milliseconds: 250));
      if (_state.isConnected && _transport == _ActiveTransport.classic) {
        await requestStatus();
      }
    } catch (e) {
      _transport = _ActiveTransport.none;
      _update(_state.copyWith(
        connectionStatus: BleConnectionStatus.disconnected,
        clearConnectedDevice: true,
        errorMessage: e.toString().replaceFirst('Exception: ', ''),
      ));
      rethrow;
    }
  }

  Future<void> connectBle(BluetoothDevice device) async {
    await disconnect();
    _transport = _ActiveTransport.ble;

    final name = device.platformName.isNotEmpty
        ? device.platformName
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

      // Give HM-10 a brief moment after enabling notifications, then sync state
      await Future<void>.delayed(const Duration(milliseconds: 250));
      if (_state.isConnected && _transport == _ActiveTransport.ble) {
        await requestStatus();
      }
    } catch (e) {
      _transport = _ActiveTransport.none;
      _update(_state.copyWith(
        connectionStatus: BleConnectionStatus.disconnected,
        clearConnectedDevice: true,
        errorMessage: e.toString().replaceFirst('Exception: ', ''),
      ));
      rethrow;
    }
  }

  Future<void> disconnect() async {
    final prev = _transport;
    _transport = _ActiveTransport.none;
    if (prev == _ActiveTransport.classic) {
      await classicBt.disconnect();
    } else if (prev == _ActiveTransport.ble) {
      await ble.disconnect();
    }
    _clearTimersAndDisconnectState();
    if (prev != _ActiveTransport.none) {
      _appendConsole('SYS', 'Disconnected');
    }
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
      if (_transport == _ActiveTransport.classic) {
        await classicBt.sendLine(cmd);
      } else if (_transport == _ActiveTransport.ble) {
        await ble.sendLine(cmd);
      } else {
        throw Exception('Not connected to a Bluetooth device.');
      }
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
    if (!connected &&
        _state.connectionStatus != BleConnectionStatus.disconnected) {
      _transport = _ActiveTransport.none;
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
      // ALARM is the final line of Protocol_SendStatus(), so end snapshot mode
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
    _classicLineSub?.cancel();
    _classicConnSub?.cancel();
    _classicErrSub?.cancel();
    _bleLineSub?.cancel();
    _bleConnSub?.cancel();
    classicBt.dispose();
    ble.dispose();
    super.dispose();
  }
}
