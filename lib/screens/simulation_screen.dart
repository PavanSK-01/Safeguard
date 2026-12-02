import 'dart:async';

import 'package:flutter/material.dart';

import '../alert/alert_engine.dart';
import '../models/zone.dart';
import '../services/notification_service.dart';
import '../simulation.dart';
import '../widgets/common.dart';

/// Developer-only desk simulation. Runs the production [AlertEngine] over a
/// synthetic route with invented zones so the warning pipeline can be observed
/// without being on a bicycle in Krefeld.
class SimulationScreen extends StatefulWidget {
  const SimulationScreen({super.key, required this.notifications});

  final NotificationService notifications;

  @override
  State<SimulationScreen> createState() => _SimulationScreenState();
}

class _SimulationScreenState extends State<SimulationScreen> {
  final AlertEngine _engine = AlertEngine(demoZones());
  final List<String> _log = <String>[];

  Timer? _timer;
  List<List<double>> _route = buildSimRoute();
  bool _running = false;
  int _step = 0;
  String _timeMode = 'auto';

  DateTime _now() => switch (_timeMode) {
        // 2026-11-30 is winter (CET, UTC+1): 11:00Z is 12:00 and 21:00Z is
        // 22:00 in Krefeld, so these modes stay valid across daylight saving.
        'restricted' => DateTime.utc(2026, 11, 30, 11),
        'permitted' => DateTime.utc(2026, 11, 30, 21),
        _ => DateTime.now(),
      };

  void _start() {
    _timer?.cancel();
    _route = buildSimRoute();
    _engine.reset();
    _step = 0;
    _log.clear();
    setState(() => _running = true);
    _timer = Timer.periodic(const Duration(milliseconds: 350), (timer) async {
      if (!_running || _step >= _route.length) {
        _stop();
        return;
      }
      final point = _route[_step];
      _step++;
      final event = _engine.evaluate(
        AlertFix(latitude: point[0], longitude: point[1], time: _now()),
      );
      if (event != null) {
        _log.insert(
          0,
          '${event.featureName} · ${event.distanceM.round()} m · '
          '${AlertBand.label(event.band)} · ${event.stage.wireName}',
        );
        if (_log.length > 12) _log.removeLast();
        await widget.notifications.showZoneAlert(
          event,
          showBanner: true,
          vibrate: true,
          speak: false,
        );
      }
      if (mounted) setState(() {});
    });
  }

  void _stop() {
    _timer?.cancel();
    _timer = null;
    if (mounted) setState(() => _running = false);
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final now = _now();
    final permitted = ZoneEngine.cyclingPermitted(now);
    final stamp = '${now.year}-${now.month.toString().padLeft(2, '0')}-'
        '${now.day.toString().padLeft(2, '0')} '
        '${now.hour.toString().padLeft(2, '0')}:'
        '${now.minute.toString().padLeft(2, '0')}';

    return Scaffold(
      appBar: AppBar(title: const Text('Simulated test ride')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(Icons.science_outlined),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Simulation only',
                          style: theme.textTheme.titleMedium
                              ?.copyWith(fontWeight: FontWeight.w700),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    simulationDisclaimer,
                    style: theme.textTheme.bodySmall,
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Clocked time: $stamp → '
                    '${permitted ? 'PERMITTED' : 'PROHIBITED'}',
                    style: theme.textTheme.bodyMedium,
                  ),
                  const SizedBox(height: 12),
                  SegmentedButton<String>(
                    segments: const <ButtonSegment<String>>[
                      ButtonSegment<String>(value: 'auto', label: Text('Auto')),
                      ButtonSegment<String>(
                          value: 'restricted', label: Text('Restricted')),
                      ButtonSegment<String>(
                          value: 'permitted', label: Text('Permitted')),
                    ],
                    selected: <String>{_timeMode},
                    onSelectionChanged: (selection) => setState(
                      () => _timeMode = selection.first,
                    ),
                  ),
                  const SizedBox(height: 12),
                  SizedBox(
                    height: 56,
                    width: double.infinity,
                    child: FilledButton.icon(
                      onPressed: _running ? _stop : _start,
                      icon: Icon(_running ? Icons.stop : Icons.play_arrow),
                      label: Text(
                        _running ? 'Stop simulation' : 'Run simulation',
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Progress: ${_step.clamp(0, _route.length)} / '
                    '${_route.length} fixes',
                    style: theme.textTheme.bodySmall
                        ?.copyWith(color: subtleTextColor(context)),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Warning log',
                    style: theme.textTheme.titleMedium
                        ?.copyWith(fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 8),
                  if (_log.isEmpty)
                    Text(
                      'No warnings yet.',
                      style: theme.textTheme.bodySmall
                          ?.copyWith(color: subtleTextColor(context)),
                    )
                  else
                    ..._log.map(
                      (entry) => Padding(
                        padding: const EdgeInsets.only(bottom: 4),
                        child: Text('• $entry', style: theme.textTheme.bodySmall),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
