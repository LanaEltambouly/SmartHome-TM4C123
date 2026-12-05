import 'package:flutter/material.dart';
import '../../controllers/smart_home_controller.dart';

class DebugConsoleSheet extends StatelessWidget {
  final SmartHomeController controller;

  const DebugConsoleSheet({super.key, required this.controller});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
        child: ListenableBuilder(
          listenable: controller,
          builder: (_, __) {
            final logs = controller.state.consoleLog;
            return Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(Icons.terminal_rounded, color: cs.primary),
                    const SizedBox(width: 10),
                    Text(
                      'Bluetooth Protocol Monitor',
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const Spacer(),
                    if (controller.state.isConnected)
                      TextButton(
                        onPressed: controller.requestStatus,
                        child: const Text('Send STATUS?'),
                      ),
                  ],
                ),
                const SizedBox(height: 10),
                Container(
                  height: 300,
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: cs.surfaceContainerHighest.withOpacity(0.55),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: logs.isEmpty
                      ? Center(
                          child: Text(
                            'No Bluetooth traffic yet.',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: cs.onSurfaceVariant,
                            ),
                          ),
                        )
                      : ListView.builder(
                          itemCount: logs.length,
                          itemBuilder: (_, i) => Padding(
                            padding: const EdgeInsets.symmetric(vertical: 2),
                            child: Text(
                              logs[i],
                              style: theme.textTheme.bodySmall?.copyWith(
                                fontFamily: 'monospace',
                              ),
                            ),
                          ),
                        ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}
