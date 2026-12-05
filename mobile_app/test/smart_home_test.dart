import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:smart_home_app/controllers/smart_home_controller.dart';
import 'package:smart_home_app/models/door_log_entry.dart';
import 'package:smart_home_app/services/ble_uart_service.dart';
import 'package:smart_home_app/services/door_log_storage.dart';

class _FakeBleUartService extends BleUartService {
  final List<String> sentCommands = [];
  final StreamController<bool> _fakeConn = StreamController<bool>.broadcast();

  @override
  Stream<bool> get connectionChanges => _fakeConn.stream;

  void simulateConnected(bool connected) => _fakeConn.add(connected);

  @override
  Future<void> sendLine(String line) async {
    sentCommands.add(line);
  }

  @override
  void dispose() {
    _fakeConn.close();
    super.dispose();
  }
}

class _InMemoryDoorLogStorage extends DoorLogStorage {
  List<DoorLogEntry> saved = [];

  @override
  Future<List<DoorLogEntry>> load() async => List.of(saved);

  @override
  Future<void> save(List<DoorLogEntry> entries) async {
    saved = List.of(entries);
  }

  @override
  Future<void> clear() async {
    saved = [];
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('BLE 20-byte fragmented packets reassemble cleanly on newline', () async {
    final ble = BleUartService();
    final lines = <String>[];
    final sub = ble.incomingLines.listen(lines.add);

    // Simulate HM-10 / HC-05 LE splitting a 46-byte STATUS? reply across 3 packets
    ble.feedIncomingBytes(utf8.encode('LAMP:0\nPLUG:1\nDOOR:C'));
    ble.feedIncomingBytes(utf8.encode('LOSED\r\nTEMP:27.5\nALA'));
    ble.feedIncomingBytes(utf8.encode('RM:0\n'));

    await Future<void>.delayed(Duration.zero);

    expect(lines, [
      'LAMP:0',
      'PLUG:1',
      'DOOR:CLOSED',
      'TEMP:27.5',
      'ALARM:0',
    ]);

    await sub.cancel();
    ble.dispose();
  });

  test('Controller syncs STATUS?, handles ACKs, alarms, and door logs', () async {
    final ble = _FakeBleUartService();
    final storage = _InMemoryDoorLogStorage();
    final ctrl = SmartHomeController(
      bleService: ble,
      doorStorage: storage,
      autoLoadLog: false,
    );

    ble.simulateConnected(true);
    await Future<void>.delayed(Duration.zero);
    expect(ctrl.state.isConnected, isTrue);

    // 1. STATUS? snapshot updates state WITHOUT creating fake door log entries
    await ctrl.requestStatus();
    expect(ble.sentCommands.last, 'STATUS?');

    ble.feedIncomingBytes(
      utf8.encode('LAMP:0\nPLUG:1\nDOOR:CLOSED\nTEMP:28.4\nALARM:0\n'),
    );
    await Future<void>.delayed(Duration.zero);

    expect(ctrl.state.lampOn, isFalse);
    expect(ctrl.state.plugOn, isTrue);
    expect(ctrl.state.doorOpen, isFalse);
    expect(ctrl.state.temperatureC, 28.4);
    expect(ctrl.state.alarmActive, isFalse);
    expect(ctrl.state.doorLog, isEmpty);

    // 2. Live DOOR:OPEN and DOOR:CLOSED transitions ARE logged with timestamps
    ble.feedIncomingBytes(utf8.encode('DOOR:OPEN\n'));
    await Future<void>.delayed(Duration.zero);
    expect(ctrl.state.doorOpen, isTrue);
    expect(ctrl.state.doorLog.length, 1);
    expect(ctrl.state.doorLog.first.isOpen, isTrue);

    ble.feedIncomingBytes(utf8.encode('DOOR:CLOSED\n'));
    await Future<void>.delayed(Duration.zero);
    expect(ctrl.state.doorOpen, isFalse);
    expect(ctrl.state.doorLog.length, 2);
    expect(ctrl.state.doorLog.first.isOpen, isFalse);

    // 3. Lamp, Plug, Limit commands & ACKs
    await ctrl.setLamp(true);
    expect(ble.sentCommands.last, 'LAMP:1');
    expect(ctrl.state.lampPending, isTrue);
    ble.feedIncomingBytes(utf8.encode('ACK:LAMP:1\n'));
    await Future<void>.delayed(Duration.zero);
    expect(ctrl.state.lampOn, isTrue);
    expect(ctrl.state.lampPending, isFalse);

    await ctrl.setTempLimit(25);
    expect(ble.sentCommands.last, 'LIMIT:25');
    ble.feedIncomingBytes(utf8.encode('ACK:LIMIT:25\nALARM:1\n'));
    await Future<void>.delayed(Duration.zero);
    expect(ctrl.state.tempLimitC, 25);
    expect(ctrl.state.limitPending, isFalse);
    expect(ctrl.state.alarmActive, isTrue);

    ctrl.dispose();
  });
}
