import 'package:flutter/material.dart';

class ApplianceCard extends StatelessWidget {
  final String title;
  final String subtitle;
  final IconData iconOn;
  final IconData iconOff;
  final Color activeColor;
  final bool isOn;
  final bool isPending;
  final bool enabled;
  final ValueChanged<bool> onChanged;

  const ApplianceCard({
    super.key,
    required this.title,
    required this.subtitle,
    required this.iconOn,
    required this.iconOff,
    required this.activeColor,
    required this.isOn,
    required this.isPending,
    required this.enabled,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final cardColor = isOn
        ? activeColor.withOpacity(0.14)
        : cs.surfaceContainerLow;
    final borderColor = isOn
        ? activeColor.withOpacity(0.55)
        : cs.outlineVariant.withOpacity(0.6);

    return AnimatedContainer(
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
      decoration: BoxDecoration(
        color: cardColor,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: borderColor, width: 1.2),
      ),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(20),
        child: InkWell(
          borderRadius: BorderRadius.circular(20),
          onTap: (enabled && !isPending) ? () => onChanged(!isOn) : null,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    AnimatedContainer(
                      duration: const Duration(milliseconds: 220),
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: isOn
                            ? activeColor.withOpacity(0.22)
                            : cs.surfaceContainerHighest,
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Icon(
                        isOn ? iconOn : iconOff,
                        size: 26,
                        color: isOn ? activeColor : cs.onSurfaceVariant,
                      ),
                    ),
                    if (isPending)
                      const SizedBox(
                        width: 22,
                        height: 22,
                        child: CircularProgressIndicator(strokeWidth: 2.2),
                      )
                    else
                      Switch(
                        value: isOn,
                        activeColor: activeColor,
                        onChanged: enabled ? onChanged : null,
                      ),
                  ],
                ),
                const SizedBox(height: 16),
                Text(
                  title,
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  !enabled
                      ? 'Disconnected'
                      : (isOn ? 'ON • $subtitle' : 'OFF • $subtitle'),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: isOn ? activeColor : cs.onSurfaceVariant,
                    fontWeight: isOn ? FontWeight.w600 : FontWeight.w400,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
