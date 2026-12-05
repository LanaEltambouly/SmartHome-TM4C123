import 'package:flutter/material.dart';

import '../controllers/smart_home_controller.dart';
import 'widgets/appliance_card.dart';
import 'widgets/connect_sheet.dart';
import 'widgets/debug_console_sheet.dart';
import 'widgets/door_log_card.dart';
import 'widgets/temp_card.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  late final SmartHomeController _controller;

  @override
  void initState() {
    super.initState();
    _controller = SmartHomeController();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _openScanSheet() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => ConnectSheet(controller: _controller),
    );
  }

  void _openConsoleSheet() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => DebugConsoleSheet(controller: _controller),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;

    return ListenableBuilder(
      listenable: _controller,
      builder: (context, _) {
        final s = _controller.state;

        return Scaffold(
          appBar: AppBar(
            title: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'SmartHome',
                  style: TextStyle(fontWeight: FontWeight.w800),
                ),
                Text(
                  s.isConnected
                      ? '${s.connectedDeviceName} • ${s.connectedProfileLabel ?? 'Connected'}'
                      : 'TM4C123 Controller',
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: s.isConnected ? cs.primary : cs.onSurfaceVariant,
                  ),
                ),
              ],
            ),
            actions: [
              IconButton(
                tooltip: 'Protocol Monitor',
                onPressed: _openConsoleSheet,
                icon: const Icon(Icons.terminal_rounded),
              ),
              if (s.isConnected)
                IconButton(
                  tooltip: 'Sync STATUS?',
                  onPressed: _controller.requestStatus,
                  icon: const Icon(Icons.sync_rounded),
                ),
              Padding(
                padding: const EdgeInsets.only(right: 12),
                child: FilledButton.tonalIcon(
                  onPressed: s.isConnected
                      ? _controller.disconnect
                      : _openScanSheet,
                  icon: Icon(
                    s.isConnected
                        ? Icons.bluetooth_connected_rounded
                        : Icons.bluetooth_rounded,
                    size: 18,
                  ),
                  label: Text(
                    s.isConnected
                        ? 'Disconnect'
                        : (s.isConnecting ? 'Connecting...' : 'Connect'),
                  ),
                ),
              ),
            ],
          ),
          body: ListView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
            children: [
              // High-visibility temperature alarm banner (ALARM:1)
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 250),
                child: s.alarmActive
                    ? Container(
                        key: const ValueKey('alarm_banner'),
                        margin: const EdgeInsets.only(bottom: 14),
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: cs.error,
                          borderRadius: BorderRadius.circular(18),
                        ),
                        child: Row(
                          children: [
                            Icon(
                              Icons.warning_amber_rounded,
                              color: cs.onError,
                              size: 26,
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'Temperature Alert!',
                                    style: theme.textTheme.titleSmall?.copyWith(
                                      color: cs.onError,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                  Text(
                                    'Room is ${s.temperatureC?.toStringAsFixed(1) ?? '--'} °C — above your ${s.tempLimitC} °C limit.',
                                    style: theme.textTheme.bodySmall?.copyWith(
                                      color: cs.onError.withOpacity(0.92),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      )
                    : const SizedBox.shrink(),
              ),

              // Connection hint when disconnected
              if (!s.isConnected)
                Container(
                  margin: const EdgeInsets.only(bottom: 14),
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: cs.primaryContainer.withOpacity(0.45),
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.bluetooth_searching_rounded, color: cs.primary),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          'Tap Connect to pair with your HC-05 or Bluetooth LE module.',
                          style: theme.textTheme.bodySmall?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),

              // Error banner if any BLE issue occurred
              if (s.errorMessage != null)
                Container(
                  margin: const EdgeInsets.only(bottom: 14),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: cs.errorContainer,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          s.errorMessage!,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: cs.onErrorContainer,
                          ),
                        ),
                      ),
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        onPressed: _controller.clearError,
                        icon: Icon(
                          Icons.close_rounded,
                          size: 18,
                          color: cs.onErrorContainer,
                        ),
                      ),
                    ],
                  ),
                ),

              // Live Room Temperature & Limit Card
              TempCard(
                temperatureC: s.temperatureC,
                activeLimitC: s.tempLimitC,
                alarmActive: s.alarmActive,
                limitPending: s.limitPending,
                enabled: s.isConnected,
                onSetLimit: _controller.setTempLimit,
              ),
              const SizedBox(height: 14),

              // 220V Lamp & Power Plug Controls
              Row(
                children: [
                  Expanded(
                    child: ApplianceCard(
                      title: '220V Lamp',
                      subtitle: 'Relay PA2',
                      iconOn: Icons.lightbulb_rounded,
                      iconOff: Icons.lightbulb_outline_rounded,
                      activeColor: Colors.amber.shade700,
                      isOn: s.lampOn,
                      isPending: s.lampPending,
                      enabled: s.isConnected,
                      onChanged: _controller.setLamp,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: ApplianceCard(
                      title: 'Power Plug',
                      subtitle: 'Relay PA3',
                      iconOn: Icons.power_rounded,
                      iconOff: Icons.power_off_rounded,
                      activeColor: Colors.teal.shade600,
                      isOn: s.plugOn,
                      isPending: s.plugPending,
                      enabled: s.isConnected,
                      onChanged: _controller.setPlug,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),

              // Door Status & Persistent Timestamped Log
              DoorLogCard(
                doorOpen: s.doorOpen,
                entries: s.doorLog,
                onClearLog: _controller.clearDoorLog,
              ),
            ],
          ),
        );
      },
    );
  }
}
