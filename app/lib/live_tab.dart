// The Live tab: speed, graph, this walk, today, and the Sync button.
import 'package:flutter/material.dart';

import 'format.dart';
import 'speed_chart.dart';
import 'walkpad_api.dart';

class LiveTab extends StatelessWidget {
  const LiveTab({
    super.key,
    required this.status,
    required this.samples,
    required this.cadence,
    required this.waiting,
    required this.padError,
    required this.message,
    required this.busy,
    required this.onSync,
    required this.onReset,
  });

  final PadStatus? status;
  final List<(DateTime, double)> samples;
  final int cadence; // steps per minute, smoothed
  final int waiting; // walks not in Health Connect yet
  final String? padError, message;
  final bool busy;
  final VoidCallback onSync, onReset;

  Widget _tile(
    BuildContext c,
    String label,
    String value, [
    String unit = '',
  ]) => Expanded(
    child: Card(
      margin: const EdgeInsets.all(4),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label.toUpperCase(), style: Theme.of(c).textTheme.labelSmall),
            const SizedBox(height: 4),
            Text.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text: value,
                    style: Theme.of(c).textTheme.headlineSmall,
                  ),
                  if (unit.isNotEmpty)
                    TextSpan(
                      text: ' $unit',
                      style: Theme.of(c).textTheme.bodySmall,
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final st = status, theme = Theme.of(context);
    final walkSeconds = st?.sessionStart != null && st!.timeOk
        ? DateTime.now()
              .difference(
                DateTime.fromMillisecondsSinceEpoch(
                  st.sessionStart! * 1000,
                  isUtc: true,
                ),
              )
              .inSeconds
        : 0;
    return Column(
      children: [
        Expanded(
          child: ListView(
            padding: const EdgeInsets.all(12),
            children: [
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: st == null
                      ? Text(padError ?? 'Connecting...')
                      : Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              st.running ? 'WALKING' : 'STOPPED',
                              style: theme.textTheme.labelLarge?.copyWith(
                                color: st.running ? Colors.greenAccent : null,
                              ),
                            ),
                            Text.rich(
                              TextSpan(
                                children: [
                                  TextSpan(
                                    text: st.speedKmh.toStringAsFixed(1),
                                    style: theme.textTheme.displayLarge,
                                  ),
                                  TextSpan(
                                    text: ' km/h',
                                    style: theme.textTheme.titleMedium,
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 8),
                            Text(
                              'SPEED - LAST 10 MIN',
                              style: theme.textTheme.labelSmall,
                            ),
                            SpeedChart(samples),
                            if (padError != null)
                              Padding(
                                padding: const EdgeInsets.only(top: 8),
                                child: Text(
                                  padError!,
                                  style: TextStyle(
                                    color: theme.colorScheme.error,
                                  ),
                                ),
                              ),
                          ],
                        ),
                ),
              ),
              Row(
                children: [
                  _tile(context, 'Steps', '${st?.sessionSteps ?? 0}'),
                  _tile(
                    context,
                    'Distance',
                    fmtKm(st?.sessionMeters ?? 0),
                    'km',
                  ),
                ],
              ),
              Row(
                children: [
                  _tile(context, 'Time', fmtDuration(walkSeconds)),
                  _tile(context, 'Cadence', '$cadence', 'spm'),
                ],
              ),
              // Only while a walk is open: drops it and starts counting from zero.
              if (st?.sessionSteps != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(4, 4, 4, 0),
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: TextButton(
                      onPressed: onReset,
                      style: TextButton.styleFrom(
                        foregroundColor: theme.colorScheme.error,
                      ),
                      child: const Text('Reset current walk'),
                    ),
                  ),
                ),
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 12, 8, 0),
                child: Text('Today', style: theme.textTheme.titleMedium),
              ),
              Row(
                children: [
                  _tile(context, 'Steps', '${st?.todaySteps ?? 0}'),
                  _tile(context, 'Distance', fmtKm(st?.todayMeters ?? 0), 'km'),
                ],
              ),
              Row(
                children: [
                  _tile(context, 'Walking', fmtDuration(st?.todaySeconds ?? 0)),
                  _tile(context, 'Sessions', '${st?.todaySessions ?? 0}'),
                ],
              ),
            ],
          ),
        ),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (message != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Text(message!),
                  ),
                FilledButton(
                  style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(60),
                    textStyle: theme.textTheme.titleLarge,
                  ),
                  onPressed: busy || waiting == 0 ? null : onSync,
                  child: Text(
                    busy
                        ? 'Syncing...'
                        : waiting == 0
                        ? 'Nothing to sync'
                        : 'Sync $waiting ${waiting == 1 ? 'walk' : 'walks'}',
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
