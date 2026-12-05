import 'door_log_entry.dart';

enum BleConnectionStatus {
  disconnected,
  connecting,
  connected,
}

class SmartHomeState {
  final BleConnectionStatus connectionStatus;
  final String? connectedDeviceName;
  final String? connectedProfileLabel;

  final bool lampOn;
  final bool plugOn;
  final bool? doorOpen;
  final double? temperatureC;
  final DateTime? lastTempUpdated;
  final int tempLimitC;
  final bool alarmActive;

  final bool lampPending;
  final bool plugPending;
  final bool limitPending;

  final List<DoorLogEntry> doorLog;
  final List<String> consoleLog;
  final String? errorMessage;

  const SmartHomeState({
    this.connectionStatus = BleConnectionStatus.disconnected,
    this.connectedDeviceName,
    this.connectedProfileLabel,
    this.lampOn = false,
    this.plugOn = false,
    this.doorOpen,
    this.temperatureC,
    this.lastTempUpdated,
    this.tempLimitC = 40, // Matches firmware DEFAULT_TEMP_LIMIT_C
    this.alarmActive = false,
    this.lampPending = false,
    this.plugPending = false,
    this.limitPending = false,
    this.doorLog = const [],
    this.consoleLog = const [],
    this.errorMessage,
  });

  bool get isConnected => connectionStatus == BleConnectionStatus.connected;
  bool get isConnecting => connectionStatus == BleConnectionStatus.connecting;

  SmartHomeState copyWith({
    BleConnectionStatus? connectionStatus,
    String? connectedDeviceName,
    bool clearConnectedDevice = false,
    String? connectedProfileLabel,
    bool? lampOn,
    bool? plugOn,
    bool? doorOpen,
    bool clearDoorOpen = false,
    double? temperatureC,
    bool clearTemperature = false,
    DateTime? lastTempUpdated,
    int? tempLimitC,
    bool? alarmActive,
    bool? lampPending,
    bool? plugPending,
    bool? limitPending,
    List<DoorLogEntry>? doorLog,
    List<String>? consoleLog,
    String? errorMessage,
    bool clearError = false,
  }) {
    return SmartHomeState(
      connectionStatus: connectionStatus ?? this.connectionStatus,
      connectedDeviceName: clearConnectedDevice
          ? null
          : (connectedDeviceName ?? this.connectedDeviceName),
      connectedProfileLabel: clearConnectedDevice
          ? null
          : (connectedProfileLabel ?? this.connectedProfileLabel),
      lampOn: lampOn ?? this.lampOn,
      plugOn: plugOn ?? this.plugOn,
      doorOpen: clearDoorOpen ? null : (doorOpen ?? this.doorOpen),
      temperatureC:
          clearTemperature ? null : (temperatureC ?? this.temperatureC),
      lastTempUpdated:
          clearTemperature ? null : (lastTempUpdated ?? this.lastTempUpdated),
      tempLimitC: tempLimitC ?? this.tempLimitC,
      alarmActive: alarmActive ?? this.alarmActive,
      lampPending: lampPending ?? this.lampPending,
      plugPending: plugPending ?? this.plugPending,
      limitPending: limitPending ?? this.limitPending,
      doorLog: doorLog ?? this.doorLog,
      consoleLog: consoleLog ?? this.consoleLog,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
    );
  }
}
