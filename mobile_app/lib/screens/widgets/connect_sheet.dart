import 'package:flutter/material.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';

import '../../controllers/smart_home_controller.dart';
import '../../services/classic_bt_service.dart';

class ConnectSheet extends StatefulWidget {
  final SmartHomeController controller;

  const ConnectSheet({super.key, required this.controller});

  @override
  State<ConnectSheet> createState() => _ConnectSheetState();
}

class _ConnectSheetState extends State<ConnectSheet>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController;

  List<ClassicBtDevice> _pairedDevices = const [];
  bool _loadingPaired = false;
  bool _connecting = false;
  String? _connectingLabel;
  String? _error;

  static const _bleUartHints = [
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
    'ble',
  ];

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
    _tabController.addListener(_onTabChanged);
    _loadPairedDevices();
  }

  @override
  void dispose() {
    _tabController.removeListener(_onTabChanged);
    _tabController.dispose();
    widget.controller.ble.stopScan();
    super.dispose();
  }

  void _onTabChanged() {
    if (_tabController.indexIsChanging) return;
    setState(() => _error = null);
    if (_tabController.index == 0) {
      widget.controller.ble.stopScan();
      _loadPairedDevices();
    } else {
      _startBleScan();
    }
  }

  Future<void> _loadPairedDevices() async {
    setState(() {
      _loadingPaired = true;
      _error = null;
    });
    try {
      final devices = await widget.controller.classicBt.getPairedDevices();
      if (mounted) {
        setState(() {
          _pairedDevices = devices;
          _loadingPaired = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _loadingPaired = false;
          _error = e.toString().replaceFirst('Exception: ', '');
        });
      }
    }
  }

  Future<void> _startBleScan() async {
    setState(() => _error = null);
    try {
      await widget.controller.ble.startScan();
    } catch (e) {
      if (mounted) {
        setState(() => _error = e.toString().replaceFirst('Exception: ', ''));
      }
    }
  }

  Future<void> _connectClassic(ClassicBtDevice device) async {
    setState(() {
      _connecting = true;
      _connectingLabel = 'Connecting to ${device.name} (SPP)...';
      _error = null;
    });
    try {
      await widget.controller.connectClassic(device);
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

  Future<void> _connectBle(ScanResult result) async {
    final name = _bleDisplayName(result);
    setState(() {
      _connecting = true;
      _connectingLabel = 'Connecting to $name (BLE)...';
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

  bool _isLikelyBleUart(ScanResult r) {
    final name = _bleDisplayName(r).toLowerCase();
    for (final hint in _bleUartHints) {
      if (name.contains(hint)) return true;
    }
    for (final uuid in r.advertisementData.serviceUuids) {
      final s = uuid.str.toLowerCase();
      if (s.contains('ffe0') || s.contains('6e400001')) return true;
    }
    return false;
  }

  String _bleDisplayName(ScanResult r) {
    final platform = r.device.platformName.trim();
    if (platform.isNotEmpty) return platform;
    return r.advertisementData.advName.trim();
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
                  'Connect Bluetooth',
                  style: theme.textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            TabBar(
              controller: _tabController,
              tabs: const [
                Tab(text: 'HC-05 (Classic)'),
                Tab(text: 'BLE (HM-10)'),
              ],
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
                padding: const EdgeInsets.symmetric(vertical: 48),
                child: Center(
                  child: Column(
                    children: [
                      const CircularProgressIndicator(),
                      const SizedBox(height: 14),
                      Text(_connectingLabel ?? 'Connecting...'),
                    ],
                  ),
                ),
              )
            else
              SizedBox(
                height: 340,
                child: TabBarView(
                  controller: _tabController,
                  children: [
                    _buildClassicTab(theme, cs),
                    _buildBleTab(theme, cs),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildClassicTab(ThemeData theme, ColorScheme cs) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                'Pair HC-05 once in Android Bluetooth Settings (PIN: 1234 or 0000), then select it below.',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: cs.onSurfaceVariant,
                ),
              ),
            ),
            IconButton(
              tooltip: 'Refresh paired devices',
              onPressed: _loadingPaired ? null : _loadPairedDevices,
              icon: const Icon(Icons.refresh_rounded),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Expanded(
          child: _loadingPaired
              ? const Center(child: CircularProgressIndicator())
              : _pairedDevices.isEmpty
                  ? Center(
                      child: Text(
                        'No paired Bluetooth devices found.\nPair your HC-05 in Android Settings, then tap Refresh.',
                        textAlign: TextAlign.center,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                    )
                  : ListView.separated(
                      itemCount: _pairedDevices.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 8),
                      itemBuilder: (_, idx) {
                        final dev = _pairedDevices[idx];
                        final likely = dev.isLikelyHc05;

                        return ListTile(
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                            side: BorderSide(
                              color: likely
                                  ? cs.primary.withOpacity(0.55)
                                  : cs.outlineVariant.withOpacity(0.5),
                            ),
                          ),
                          tileColor: likely
                              ? cs.primaryContainer.withOpacity(0.28)
                              : cs.surfaceContainerLow,
                          leading: Icon(
                            likely
                                ? Icons.memory_rounded
                                : Icons.bluetooth_rounded,
                            color: likely ? cs.primary : cs.onSurfaceVariant,
                          ),
                          title: Text(
                            dev.name,
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                          subtitle: Text(
                            '${dev.address}${likely ? ' • HC-05 SPP' : ''}',
                          ),
                          trailing: FilledButton.tonal(
                            onPressed: () => _connectClassic(dev),
                            child: const Text('Connect'),
                          ),
                          onTap: () => _connectClassic(dev),
                        );
                      },
                    ),
        ),
      ],
    );
  }

  Widget _buildBleTab(ThemeData theme, ColorScheme cs) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                'Auto-detects HM-10 (FFE0/FFE1), Nordic UART (NUS), or custom BLE UART.',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: cs.onSurfaceVariant,
                ),
              ),
            ),
            StreamBuilder<bool>(
              stream: widget.controller.ble.isScanning,
              initialData: false,
              builder: (_, snap) {
                if (snap.data == true) {
                  return const Padding(
                    padding: EdgeInsets.all(10),
                    child: SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2.2),
                    ),
                  );
                }
                return IconButton(
                  tooltip: 'Scan BLE',
                  onPressed: _startBleScan,
                  icon: const Icon(Icons.refresh_rounded),
                );
              },
            ),
          ],
        ),
        const SizedBox(height: 8),
        Expanded(
          child: StreamBuilder<List<ScanResult>>(
            stream: widget.controller.ble.scanResults,
            initialData: const [],
            builder: (_, snap) {
              // Show only named BLE devices (hide unnamed beacons)
              final raw = (snap.data ?? const <ScanResult>[])
                  .where((r) => _bleDisplayName(r).isNotEmpty)
                  .toList();
              raw.sort((a, b) {
                final aHint = _isLikelyBleUart(a) ? 0 : 1;
                final bHint = _isLikelyBleUart(b) ? 0 : 1;
                if (aHint != bHint) return aHint.compareTo(bHint);
                return b.rssi.compareTo(a.rssi);
              });

              if (raw.isEmpty) {
                return Center(
                  child: Text(
                    'Scanning for named BLE devices...\nIf you use an HC-05, switch to the HC-05 (Classic) tab.',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: cs.onSurfaceVariant,
                    ),
                  ),
                );
              }

              return ListView.separated(
                itemCount: raw.length,
                separatorBuilder: (_, __) => const SizedBox(height: 8),
                itemBuilder: (_, idx) {
                  final r = raw[idx];
                  final name = _bleDisplayName(r);
                  final likely = _isLikelyBleUart(r);

                  return ListTile(
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                      side: BorderSide(
                        color: likely
                            ? cs.primary.withOpacity(0.55)
                            : cs.outlineVariant.withOpacity(0.5),
                      ),
                    ),
                    tileColor: likely
                        ? cs.primaryContainer.withOpacity(0.28)
                        : cs.surfaceContainerLow,
                    leading: Icon(
                      likely ? Icons.memory_rounded : Icons.bluetooth_rounded,
                      color: likely ? cs.primary : cs.onSurfaceVariant,
                    ),
                    title: Text(
                      name,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    subtitle: Text(
                      '${r.device.remoteId.str} • ${r.rssi} dBm${likely ? ' • BLE UART' : ''}',
                    ),
                    trailing: FilledButton.tonal(
                      onPressed: () => _connectBle(r),
                      child: const Text('Connect'),
                    ),
                    onTap: () => _connectBle(r),
                  );
                },
              );
            },
          ),
        ),
      ],
    );
  }
}
