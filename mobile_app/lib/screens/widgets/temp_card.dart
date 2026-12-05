import 'package:flutter/material.dart';

class TempCard extends StatefulWidget {
  final double? temperatureC;
  final int activeLimitC;
  final bool alarmActive;
  final bool limitPending;
  final bool enabled;
  final ValueChanged<int> onSetLimit;

  const TempCard({
    super.key,
    required this.temperatureC,
    required this.activeLimitC,
    required this.alarmActive,
    required this.limitPending,
    required this.enabled,
    required this.onSetLimit,
  });

  @override
  State<TempCard> createState() => _TempCardState();
}

class _TempCardState extends State<TempCard> {
  late int _draftLimitC;

  @override
  void initState() {
    super.initState();
    _draftLimitC = widget.activeLimitC;
  }

  @override
  void didUpdateWidget(covariant TempCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.activeLimitC != widget.activeLimitC) {
      _draftLimitC = widget.activeLimitC;
    }
  }

  Future<void> _openManualLimitDialog() async {
    final textCtrl = TextEditingController(text: _draftLimitC.toString());
    final result = await showDialog<int>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Set Temperature Limit'),
        content: TextField(
          controller: textCtrl,
          autofocus: true,
          keyboardType: const TextInputType.numberWithOptions(signed: true),
          decoration: const InputDecoration(
            labelText: 'Limit (°C, whole number)',
            suffixText: '°C',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              final parsed = int.tryParse(textCtrl.text.trim());
              if (parsed != null && parsed >= 0 && parsed <= 120) {
                Navigator.pop(ctx, parsed);
              }
            },
            child: const Text('Apply'),
          ),
        ],
      ),
    );

    textCtrl.dispose();
    if (result != null && mounted) {
      setState(() => _draftLimitC = result);
      if (widget.enabled) {
        widget.onSetLimit(result);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final temp = widget.temperatureC;
    final hasChanged = _draftLimitC != widget.activeLimitC;

    final accentColor = widget.alarmActive ? cs.error : cs.primary;
    final progress = (temp == null || widget.activeLimitC <= 0)
        ? 0.0
        : (temp / widget.activeLimitC).clamp(0.0, 1.0);

    return AnimatedContainer(
      duration: const Duration(milliseconds: 250),
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: widget.alarmActive
            ? cs.errorContainer.withOpacity(0.45)
            : cs.surfaceContainerLow,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(
          color: widget.alarmActive
              ? cs.error.withOpacity(0.65)
              : cs.outlineVariant.withOpacity(0.6),
          width: 1.2,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.thermostat_rounded, color: accentColor, size: 22),
              const SizedBox(width: 8),
              Text(
                'Room Temperature',
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              const Spacer(),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: widget.alarmActive
                      ? cs.error
                      : cs.secondaryContainer,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  widget.alarmActive
                      ? 'ALERT > ${widget.activeLimitC}°C'
                      : 'Limit ${widget.activeLimitC}°C',
                  style: theme.textTheme.labelSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: widget.alarmActive
                        ? cs.onError
                        : cs.onSecondaryContainer,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Text(
                temp != null ? temp.toStringAsFixed(1) : '--.-',
                style: theme.textTheme.displayMedium?.copyWith(
                  fontWeight: FontWeight.w800,
                  color: accentColor,
                  letterSpacing: -1.5,
                ),
              ),
              const SizedBox(width: 4),
              Text(
                '°C',
                style: theme.textTheme.headlineSmall?.copyWith(
                  fontWeight: FontWeight.w600,
                  color: cs.onSurfaceVariant,
                ),
              ),
              const Spacer(),
              Text(
                widget.enabled ? 'LM35 • 1s live' : 'Waiting for BT',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: cs.onSurfaceVariant,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: LinearProgressIndicator(
              value: progress,
              minHeight: 7,
              backgroundColor: cs.surfaceContainerHighest,
              valueColor: AlwaysStoppedAnimation<Color>(accentColor),
            ),
          ),
          const SizedBox(height: 18),
          Row(
            children: [
              Text(
                'Alert Limit',
                style: theme.textTheme.bodyMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
              const Spacer(),
              IconButton.filledTonal(
                visualDensity: VisualDensity.compact,
                onPressed: widget.enabled && _draftLimitC > 0
                    ? () => setState(() => _draftLimitC--)
                    : null,
                icon: const Icon(Icons.remove_rounded, size: 18),
              ),
              InkWell(
                borderRadius: BorderRadius.circular(10),
                onTap: widget.enabled ? _openManualLimitDialog : null,
                child: Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                  child: Text(
                    '$_draftLimitC °C',
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
              IconButton.filledTonal(
                visualDensity: VisualDensity.compact,
                onPressed: widget.enabled && _draftLimitC < 120
                    ? () => setState(() => _draftLimitC++)
                    : null,
                icon: const Icon(Icons.add_rounded, size: 18),
              ),
              const SizedBox(width: 8),
              FilledButton(
                onPressed: (widget.enabled && !widget.limitPending)
                    ? () => widget.onSetLimit(_draftLimitC)
                    : null,
                style: FilledButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  visualDensity: VisualDensity.compact,
                ),
                child: widget.limitPending
                    ? const SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : Text(hasChanged ? 'Set' : 'Send'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
