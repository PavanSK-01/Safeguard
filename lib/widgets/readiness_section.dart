import 'package:flutter/material.dart';

import '../services/monitoring_controller.dart';
import '../theme/app_theme.dart';
import 'common.dart';

/// Compact, expandable system-readiness section.
///
/// Collapsed it shows how many checks pass and the single most important
/// missing item. Expanded it lists every check with a short explanation and,
/// where the operating system allows it, a shortcut to the relevant setting.
class ReadinessSection extends StatefulWidget {
  const ReadinessSection({
    super.key,
    required this.items,
    required this.onOpenSystemSettings,
  });

  final List<ReadinessItem> items;
  final VoidCallback onOpenSystemSettings;

  /// Checks that expose a system-level shortcut.
  static const Set<String> _openableLabels = <String>{
    'GPS',
    'Location permission',
    'Background location',
    'Notifications',
  };

  @override
  State<ReadinessSection> createState() => _ReadinessSectionState();
}

class _ReadinessSectionState extends State<ReadinessSection> {
  bool _expanded = false;

  ReadinessItem? get _mostImportant {
    for (final item in widget.items) {
      if (item.status == ReadinessStatus.blocked) return item;
    }
    for (final item in widget.items) {
      if (item.status == ReadinessStatus.warning) return item;
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final total = widget.items.length;
    final ready = widget.items
        .where((item) => item.status == ReadinessStatus.ready)
        .length;
    final issue = _mostImportant;

    final String summary;
    final Color summaryColor;
    if (widget.items.isEmpty) {
      summary = 'Checking device status…';
      summaryColor = subtleTextColor(context);
    } else if (ready == total) {
      summary = 'All $total checks passed';
      summaryColor = AppColors.accent;
    } else {
      summary = '${issue?.label ?? 'Some checks'} · $ready of $total checks ready';
      summaryColor = issue?.status == ReadinessStatus.blocked
          ? AppColors.danger
          : AppColors.warning;
    }

    return Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            button: true,
            label: 'System readiness. $summary. Double tap to '
                '${_expanded ? 'collapse' : 'expand'} details.',
            child: InkWell(
              onTap: () => setState(() => _expanded = !_expanded),
              borderRadius: BorderRadius.circular(AppMetrics.cardRadius),
              child: Padding(
                padding: const EdgeInsets.all(AppMetrics.space16),
                child: Row(
                  children: [
                    const Icon(
                      Icons.fact_check_outlined,
                      size: 20,
                      color: AppColors.accent,
                    ),
                    const SizedBox(width: AppMetrics.space12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('System readiness',
                              style: theme.textTheme.titleMedium),
                          const SizedBox(height: 2),
                          Text(
                            summary,
                            style: theme.textTheme.bodySmall
                                ?.copyWith(color: summaryColor),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: AppMetrics.space8),
                    Icon(
                      _expanded
                          ? Icons.expand_less_rounded
                          : Icons.expand_more_rounded,
                      color: subtleTextColor(context),
                    ),
                  ],
                ),
              ),
            ),
          ),
          if (_expanded) ...[
            const Divider(height: 1),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppMetrics.space16,
                AppMetrics.space8,
                AppMetrics.space16,
                AppMetrics.space16,
              ),
              child: Column(
                children: [
                  ...widget.items.map(
                    (item) => _ReadinessDetailRow(
                      item: item,
                      onOpenSettings:
                          ReadinessSection._openableLabels.contains(item.label)
                              ? widget.onOpenSystemSettings
                              : null,
                    ),
                  ),
                  const SizedBox(height: AppMetrics.space4),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      'Rider Guard does not claim protection while a check is '
                      'blocked or a warning remains.',
                      style: theme.textTheme.bodySmall
                          ?.copyWith(color: subtleTextColor(context)),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _ReadinessDetailRow extends StatelessWidget {
  const _ReadinessDetailRow({required this.item, this.onOpenSettings});

  final ReadinessItem item;
  final VoidCallback? onOpenSettings;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final (Color color, IconData icon) = switch (item.status) {
      ReadinessStatus.ready => (AppColors.accent, Icons.check_circle_outline),
      ReadinessStatus.warning => (AppColors.warning, Icons.error_outline),
      ReadinessStatus.blocked => (AppColors.danger, Icons.cancel_outlined),
    };
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppMetrics.space8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 20, color: color),
          const SizedBox(width: AppMetrics.space12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(item.label, style: theme.textTheme.bodyLarge),
                const SizedBox(height: 2),
                Text(
                  item.detail,
                  style: theme.textTheme.bodySmall
                      ?.copyWith(color: subtleTextColor(context)),
                ),
              ],
            ),
          ),
          if (onOpenSettings != null && item.status != ReadinessStatus.ready)
            IconButton(
              onPressed: onOpenSettings,
              icon: const Icon(Icons.open_in_new_rounded, size: 18),
              tooltip: 'Open system settings',
              constraints: const BoxConstraints(
                minWidth: AppMetrics.minTouchTarget,
                minHeight: AppMetrics.minTouchTarget,
              ),
            ),
        ],
      ),
    );
  }
}
