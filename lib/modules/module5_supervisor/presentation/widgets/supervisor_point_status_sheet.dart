import 'package:flutter/material.dart';

import 'package:iwms_private_app/modules/module5_supervisor/data/supervisor_models.dart';
import 'package:iwms_private_app/modules/module5_supervisor/presentation/widgets/kit/kit.dart';

/// One trip's servicing of a point/household: the stop plus which trip it
/// belongs to.
class SupervisorPointVisit {
  const SupervisorPointVisit({required this.stop, required this.tripCode});

  final SupervisorStop stop;
  final String tripCode;
}

/// A clean bottom sheet showing the collection status of a single collection
/// point or household across today's trip(s). Replaces the older
/// _ActionDialog + _WasteDialog center-popups: one drawer, correct copy
/// (pluralization, "Pending" vs "0.00 kg"), labelled trip codes, real status
/// tone/icon (not a checkbox-looking hollow circle), an honest empty state for
/// unassigned points, and an optional "View on map" that is simply absent
/// (never a dead greyed button) when there is nothing to map.
class SupervisorPointStatusSheet extends StatelessWidget {
  const SupervisorPointStatusSheet({
    super.key,
    required this.title,
    required this.subtitle,
    required this.visits,
    this.onViewMap,
  });

  final String title;
  final String subtitle;
  final List<SupervisorPointVisit> visits;

  /// Provided only when a mappable trip exists for this point. When null, the
  /// map button is not rendered at all.
  final VoidCallback? onViewMap;

  static Future<void> show(
    BuildContext context, {
    required String title,
    required String subtitle,
    required List<SupervisorPointVisit> visits,
    VoidCallback? onViewMap,
  }) {
    return SSheet.show<void>(
      context,
      builder: (_) => SupervisorPointStatusSheet(
        title: title,
        subtitle: subtitle,
        visits: visits,
        onViewMap: onViewMap,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final collectedTotal = visits
        .where((v) => v.stop.isCollected)
        .fold<double>(0, (sum, v) => sum + (v.stop.collectedWeightKg ?? 0));
    final servicedCount = visits.where((v) => v.stop.isCollected).length;

    return SSheet(
      title: title,
      subtitle: subtitle.trim().isEmpty ? null : subtitle,
      actions: onViewMap == null
          ? null
          : SSecondaryButton(
              label: 'View on map',
              icon: Icons.map_outlined,
              expand: true,
              onPressed: onViewMap,
            ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (visits.isEmpty)
            const SEmpty(
              icon: Icons.event_busy_outlined,
              title: 'Not on any trip today',
              message: 'This stop is not assigned to a trip today.',
            )
          else ...[
            SBanner(
              tone: servicedCount == 0
                  ? SupervisorTone.neutral
                  : SupervisorTone.done,
              message:
                  _summaryLine(servicedCount, visits.length, collectedTotal),
            ),
            const SizedBox(height: 12),
            for (final v in visits)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: _VisitRow(visit: v),
              ),
          ],
        ],
      ),
    );
  }

  String _summaryLine(int serviced, int total, double kg) {
    final trips = total == 1 ? '1 trip' : '$total trips';
    if (serviced == 0) {
      return 'On $trips today · not yet collected';
    }
    return 'Collected on $serviced of $trips · ${kg.toStringAsFixed(2)} kg';
  }
}

class _VisitRow extends StatelessWidget {
  const _VisitRow({required this.visit});

  final SupervisorPointVisit visit;

  @override
  Widget build(BuildContext context) {
    final stop = visit.stop;
    final (label, tone) = _toneOf(stop);

    return SCard(
      edgeColor: tone.color,
      padding: const EdgeInsets.all(12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SIconSquare(icon: tone.icon, color: tone.color, soft: tone.soft),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        label,
                        style: SupervisorText.label.copyWith(
                            fontSize: 15,
                            fontWeight: FontWeight.w800,
                            color: tone.color),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      stop.isCollected
                          ? '${(stop.collectedWeightKg ?? 0).toStringAsFixed(2)} kg'
                          : '—',
                      style: SupervisorText.label.copyWith(
                        fontWeight: FontWeight.w800,
                        fontFeatures: const [FontFeature.tabularFigures()],
                        color: stop.isCollected
                            ? SupervisorTheme.strongText
                            : SupervisorTheme.mutedText,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  'Trip ${visit.tripCode}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: SupervisorText.caption,
                ),
                if (stop.isCollected && stop.collectedAt != null)
                  Text(
                    'Collected at ${_formatTime(stop.collectedAt!)}',
                    style: SupervisorText.caption,
                  ),
                if ((stop.statusReason ?? '').trim().isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(
                    '"${stop.statusReason!.trim()}"',
                    style: SupervisorText.caption.copyWith(
                        fontStyle: FontStyle.italic,
                        color: SupervisorTheme.strongText),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  String _formatTime(DateTime dt) {
    final h = dt.hour.toString().padLeft(2, '0');
    final m = dt.minute.toString().padLeft(2, '0');
    return '$h:$m';
  }

  static (String, SupervisorTone) _toneOf(SupervisorStop stop) {
    if (stop.isCollected) return ('Collected', SupervisorTone.done);
    final s = stop.status.trim().toLowerCase();
    if (s == 'collect later') return ('Collect later', SupervisorTone.waiting);
    if (s == 'not available' ||
        s == 'skipped' ||
        s == 'missed' ||
        s == 'not collected') {
      return ('Not available', SupervisorTone.problem);
    }
    return ('Pending', SupervisorTone.neutral);
  }
}
