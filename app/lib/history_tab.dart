// The History tab: every stored walk (expandable), export as JSON or CSV.
import 'package:flutter/material.dart';

import 'format.dart';
import 'walkpad_api.dart';

class HistoryTab extends StatelessWidget {
  const HistoryTab({
    super.key,
    required this.sessions,
    required this.onExportJson,
    required this.onExportCsv,
  });

  final List<WalkSession> sessions; // newest first
  final VoidCallback onExportJson, onExportCsv;

  Widget _kv(BuildContext c, String k, String v) => SizedBox(
    width: 150,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(k.toUpperCase(), style: Theme.of(c).textTheme.labelSmall),
        Text(v),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        Row(
          children: [
            Expanded(
              child: OutlinedButton(
                onPressed: sessions.isEmpty ? null : onExportJson,
                child: const Text('Export JSON'),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: OutlinedButton(
                onPressed: sessions.isEmpty ? null : onExportCsv,
                child: const Text('Export CSV'),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        if (sessions.isEmpty)
          const Padding(
            padding: EdgeInsets.all(16),
            child: Text('No walks stored yet.'),
          ),
        for (final s in sessions)
          Card(
            child: ExpansionTile(
              shape: const Border(),
              title: Text(
                s.timeOk
                    ? fmtWhen(s.startTime)
                    : 'Walk #${s.id} (time unknown)',
              ),
              subtitle: Text(
                '${s.steps} steps - ${fmtKm(s.distanceM)} km - ${fmtDuration(s.runS)}',
              ),
              trailing: s.synced
                  ? const Icon(Icons.check_circle, size: 20)
                  : const Icon(Icons.cloud_upload_outlined, size: 20),
              childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
              expandedCrossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 12,
                  runSpacing: 10,
                  children: [
                    _kv(
                      context,
                      'Started',
                      s.timeOk
                          ? s.startTime.toString().substring(0, 19)
                          : 'unknown',
                    ),
                    _kv(
                      context,
                      'Ended',
                      s.timeOk
                          ? s.endTime.toString().substring(0, 19)
                          : 'unknown',
                    ),
                    _kv(context, 'Belt running', fmtDuration(s.runS)),
                    _kv(
                      context,
                      'Avg speed',
                      '${s.avgKmh.toStringAsFixed(1)} km/h',
                    ),
                    _kv(
                      context,
                      'Max speed',
                      '${s.maxKmh.toStringAsFixed(1)} km/h',
                    ),
                    _kv(context, 'Distance', '${s.distanceM.round()} m'),
                    _kv(
                      context,
                      'Cadence',
                      s.runS > 0
                          ? '${(s.steps / s.runS * 60).round()} spm'
                          : '-',
                    ),
                    _kv(context, 'Session id', '#${s.id}'),
                    _kv(
                      context,
                      'In Health Connect',
                      s.synced ? 'yes' : 'not yet',
                    ),
                  ],
                ),
              ],
            ),
          ),
        const SizedBox(height: 24),
      ],
    );
  }
}
