import 'dart:async';

import 'package:flutter/material.dart';

import '../services/monitoring_controller.dart';
import '../theme/app_theme.dart';
import '../widgets/common.dart';

/// Debug-only diagnostics panel used by the background-location feasibility
/// spike (PRD §12.5, docs/qa/BACKGROUND_LOCATION_SPIKE.md).
///
/// It makes the monitoring lifecycle observable: an "active" screen is not
/// evidence that background fixes are arriving, so this panel reports the raw
/// counters the spike needs — fixes received, time since the last fix and the
/// current limitation reason.
///
/// Never shipped in release builds; the launch point is behind `kDebugMode`.
class DiagnosticsScreen extends StatefulWidget {
  const DiagnosticsScreen({super.key, required this.controller});

  final MonitoringController controller;

  @override
  State<DiagnosticsScreen> createState() => _DiagnosticsScreenState();
}

class _DiagnosticsScreenState extends State<DiagnosticsScreen> {
  Timer? _ticker;

  @override
  void initState() {
    super.initState();
    // Rebuild once a second so "time since last fix" advances even when no new
    // fix arrives — that gap is exactly what the spike is measuring.
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) {
        final controller = widget.controller;
        final lastFix = controller.lastFixAt;
        final ageSeconds = lastFix == null
            ? null
            : DateTime.now().difference(lastFix).inSeconds;

        return Scaffold(
          appBar: AppBar(title: const Text('Diagnostics')),
          body: ListView(
            padding: const EdgeInsets.fromLTRB(
              AppMetrics.screenPadding,
              AppMetrics.space12,
              AppMetrics.screenPadding,
              AppMetrics.space32,
            ),
            children: [
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(AppMetrics.space16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Background-location spike',
                          style: Theme.of(context).textTheme.titleMedium),
                      const SizedBox(height: AppMetrics.space8),
                      Text(
                        'Debug-only. Use these counters to confirm fixes keep '
                        'arriving while the screen is locked or another app is '
                        'in the foreground.',
                        style: Theme.of(context)
                            .textTheme
                            .bodySmall
                            ?.copyWith(color: subtleTextColor(context)),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: AppMetrics.space12),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(AppMetrics.space16),
                  child: Column(
                    children: [
                      _Row(label: 'Monitoring', value: controller.monitoring ? 'Running' : 'Off'),
                      _Row(
                        label: 'State',
                        value: controller.monitoringState.name,
                      ),
                      _Row(
                        label: 'Limitation',
                        value: controller.limitationReason ?? '—',
                      ),
                      _Row(label: 'Fixes received', value: '${controller.fixCount}'),
                      _Row(
                        label: 'Time since last fix',
                        value: ageSeconds == null ? 'never' : '${ageSeconds}s',
                      ),
                      _Row(
                        label: 'Last accuracy',
                        value: controller.accuracyMeters == null
                            ? '—'
                            : '±${controller.accuracyMeters!.round()} m',
                      ),
                      _Row(
                        label: 'Last position',
                        value: controller.latitude == null
                            ? '—'
                            : '${controller.latitude!.toStringAsFixed(4)}, '
                                '${controller.longitude!.toStringAsFixed(4)}',
                      ),
                      _Row(label: 'GPS service', value: controller.gpsServiceEnabled ? 'on' : 'off'),
                      _Row(label: 'Location provider', value: controller.locationProviderName),
                      _Row(
                        label: 'Precision',
                        value: controller.approximateOnly ? 'approximate only' : 'precise',
                      ),
                      _Row(
                        label: 'Background session',
                        value: controller.backgroundSuspended
                            ? 'suspended by system'
                            : (controller.monitoring ? 'active' : 'inactive'),
                      ),
                      _Row(
                        label: 'Cadence',
                        value: controller.moving ? 'moving' : 'stationary',
                      ),
                      _Row(label: 'Location permission', value: controller.permissionGranted ? 'granted' : 'missing'),
                      _Row(label: 'Background permission', value: controller.backgroundPermission ? 'always' : 'foreground only'),
                      _Row(label: 'Notifications', value: controller.notificationsEnabled ? 'enabled' : 'disabled'),
                      _Row(
                        label: 'Verified geometry',
                        value: controller.alertsEnabled ? 'loaded' : 'not loaded',
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _Row extends StatelessWidget {
  const _Row({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppMetrics.space4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            flex: 4,
            child: Text(label,
                style: theme.textTheme.bodyMedium
                    ?.copyWith(color: subtleTextColor(context))),
          ),
          const SizedBox(width: AppMetrics.space12),
          Expanded(
            flex: 5,
            child: Text(
              value,
              textAlign: TextAlign.right,
              style: theme.textTheme.bodyMedium,
            ),
          ),
        ],
      ),
    );
  }
}
