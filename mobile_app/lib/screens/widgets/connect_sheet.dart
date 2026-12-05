import 'package:flutter/material.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';

import '../../controllers/smart_home_controller.dart';

/// Simple single-list BLE scanner: shows ONLY named devices,
/// pins HC-05 / HM-10 / BLE UART modules right at the top.
class ConnectSheet extends StatefulWidget {
  final SmartHomeController controller;

  const ConnectSheet({super.key, required this.controller});

  @override
  State<ConnectSheet> createState() => _ConnectSheetState();
}

class _ConnectSheetState extends State<ConnectSheet> {
  bool _connecting = false;
  String? _connectingName;
  String? _error;

  static const _uartHints = [
    'hc-05',
    'hc05',
    'hm-10',
    'hm10',
    'hmsoft',
    'mlt-bt05',
    'bt05',
    'at-09',
    'hc-08',
    'jdy',
    'smarthome',
    'uart',
  ];

  @override
  void initState() {
    super.initState();
    _startScan();
  }

  @override
  void dispose() {
    widget.controller.ble.stopScan();
    super.dispose();
  }

  Future<void> _startScan() async {
    setState(() => _error = null);
    try {
      await widget.controller.ble.startScan();
    } catch (e) {
      if (mounted) {
        setState(() => _error = e.toString().replaceFirst('Exception: ', ''));
      }
    }
  }

  String _deviceName(ScanResult r) {
    final p = r.device.platformName.trim();
    if (p.isNotEmpty) return p;
    return r.advertisementData.advName.trim();
  }

  bool _isTargetModule(ScanResult r) {
    final name = _deviceName(r).toLowerCase();
    for (final hint in _uartHints) {
      if (name.contains(hint)) return true;
    }
    for (final uuid in r.advertisementData.serviceUuids) {
      final s = uuid.str.toLowerCase();
      if (s.contains('ffe0') || s.contains('fff0') || s.contains('6e400001')) {
        return true;
      }
    }
    return false;
  }

  Future<void> _connect(ScanResult result) async {
    final name = _deviceName(result);
    setState(() {
      _connecting = true;
      _connectingName = name;
      _error = null;
    });
    try {
      await widget.controller.connectBle(result.device);
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted) {
        setState(() {
          _connecting = false;
          _error = e.toString().replaceFirst('Exception: ', '');
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.bluetooth_searching_rounded, color: cs.primary),
                const SizedBox(width: 10),
                Text(
                  'Select HC-05 (BLE)',
                  style: theme.textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const Spacer(),
                StreamBuilder<bool>(
                  stream: widget.controller.ble.isScanning,
                  initialData: false,
                  builder: (_, snap) {
                    if (snap.data == true) {
                      return const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(strokeWidth: 2.2),
                      );
                    }
                    return TextButton.icon(
                      onPressed: _connecting ? null : _startScan,
                      icon: const Icon(Icons.refresh_rounded, size: 18),
                      label: const Text('Scan'),
                    );
                  },
                ),
              ],
            ),
            Text(
              'Showing named BLE devices only. Make sure Serial Bluetooth Terminal is closed.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: cs.onSurfaceVariant,
              ),
            ),
            if (_error != null) ...[
              const SizedBox(height: 12),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: cs.errorContainer,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  _error!,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: cs.onErrorContainer,
                  ),
                ),
              ),
            ],
            const SizedBox(height: 12),
            if (_connecting)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 44),
                child: Center(
                  child: Column(
                    children: [
                      const CircularProgressIndicator(),
                      const SizedBox(height: 14),
                      Text('Connecting to ${_connectingName ?? 'device'}...'),
                    ],
                  ),
                ),
              )
            else
              SizedBox(
                height: 320,
                child: StreamBuilder<List<ScanResult>>(
                  stream: widget.controller.ble.scanResults,
                  initialData: const [],
                  builder: (_, snap) {
                    // Only show named devices (no unnamed beacons)
                    final devices = (snap.data ?? const <ScanResult>[])
                        .where((r) => _deviceName(r).isNotEmpty)
                        .toList();

                    devices.sort((a, b) {
                      final aTarget = _isTargetModule(a) ? 0 : 1;
                      final bTarget = _isTargetModule(b) ? 0 : 1;
                      if (aTarget != bTarget) return aTarget.compareTo(bTarget);
                      return b.rssi.compareTo(a.rssi);
                    });

                    if (devices.isEmpty) {
                      return Center(
                        child: Text(
                          'Scanning for HC-05...\nMake sure Bluetooth is ON and the module is powered.',
                          textAlign: TextAlign.center,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: cs.onSurfaceVariant,
                          ),
                        ),
                      );
                    }

                    return ListView.separated(
                      itemCount: devices.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 8),
                      itemBuilder: (_, idx) {
                        final r = devices[idx];
                        final name = _deviceName(r);
                        final isTarget = _isTargetModule(r);

                        return ListTile(
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                            side: BorderSide(
                              color: isTarget
                                  ? cs.primary.withOpacity(0.6)
                                  : cs.outlineVariant.withOpacity(0.5),
                            ),
                          ),
                          tileColor: isTarget
                              ? cs.primaryContainer.withOpacity(0.32)
                              : cs.surfaceContainerLow,
                          leading: Icon(
                            isTarget
                                ? Icons.memory_rounded
                                : Icons.bluetooth_rounded,
                            color: isTarget ? cs.primary : cs.onSurfaceVariant,
                          ),
                          title: Text(
                            name,
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                          subtitle: Text('${r.device.remoteId.str} • ${r.rssi} dBm'),
                          trailing: FilledButton.tonal(
                            onPressed: () => _connect(r),
                            child: const Text('Connect'),
                          ),
                          onTap: () => _connect(r),
                        );
                      },
                    );
                  },
                ),
              ),
          ],
        ),
      ),
    );
  }
}
