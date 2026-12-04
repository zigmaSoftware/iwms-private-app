import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import 'package:iwms_private_app/modules/module5_supervisor/data/supervisor_models.dart';
import 'package:iwms_private_app/modules/module5_supervisor/presentation/screens/supervisor_trip_map_screen.dart';
import 'package:iwms_private_app/modules/module5_supervisor/presentation/widgets/kit/kit.dart';
import 'package:iwms_private_app/modules/module5_supervisor/presentation/widgets/supervisor_assignment_detail_sheet.dart';

/// A vehicle's (or team's) trips as a bottom sheet: one card per trip with
/// its real status colour, progress, crew and a Map action. Tapping a card
/// opens the trip detail.
class SupervisorAssignmentPickerDialog {
  static Future<void> show(
    BuildContext context, {
    required String title,
    required List<SupervisorAssignment> assignments,
    String? subtitle,
  }) {
    final helperText = subtitle?.trim().isNotEmpty == true
        ? subtitle!
        : '${assignments.length} trip${assignments.length == 1 ? '' : 's'} assigned';
    // Opened routes use the caller's context — the sheet's own context is
    // gone once it pops.
    final host = context;
    return SSheet.show<void>(
      context,
      builder: (sheetContext) => SSheet(
        title: title,
        subtitle: helperText,
        child: assignments.isEmpty
            ? const SEmpty(
                icon: Icons.route_outlined,
                title: 'No trips today',
                message: 'Nothing is scheduled for this vehicle today.',
              )
            : Column(
                children: [
                  for (final a in assignments)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: _AssignmentPickerCard(
                        assignment: a,
                        onTap: () {
                          Navigator.of(sheetContext).pop();
                          if (host.mounted) {
                            SupervisorAssignmentDetailSheet.show(host, a);
                          }
                        },
                        onMap: () {
                          Navigator.of(sheetContext).pop();
                          if (!host.mounted) return;
                          Navigator.of(host).push(MaterialPageRoute(
                            builder: (_) => SupervisorTripMapScreen(
                              assignmentId: a.uniqueId,
                              title: a.areaName,
                              driverName: a.driverName,
                              vehicleNo: a.vehicleNo,
                              tripDate: a.tripDate,
                            ),
                          ));
                        },
                      ),
                    ),
                ],
              ),
      ),
    );
  }
}

class _AssignmentPickerCard extends StatelessWidget {
  const _AssignmentPickerCard({
    required this.assignment,
    required this.onTap,
    required this.onMap,
  });

  final SupervisorAssignment assignment;
  final VoidCallback onTap;
  final VoidCallback onMap;

  @override
  Widget build(BuildContext context) {
    final a = assignment;
    final tone = SupervisorStatuses.toneOf(a.status);
    final totalStops = a.stops.length;
    final collectedStops = a.stops.where((s) => s.isCollected).length;
    final dateText =
        a.tripDate == null ? '' : DateFormat('EEE, d MMM').format(a.tripDate!);
    final crew = a.driverName.isNotEmpty ? a.driverName : a.operatorName;
    return SCard(
      onTap: onTap,
      edgeColor: tone.color,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    SStatusPill(a.status, label: a.statusLabel),
                    if (a.collectionTypeLabel.isNotEmpty)
                      SPill(
                        label: a.collectionTypeLabel,
                        icon: a.hasHousehold
                            ? Icons.home_work_outlined
                            : Icons.delete_outline_rounded,
                        color: SupervisorTheme.mutedText,
                        soft: SupervisorTheme.surfaceMuted,
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  a.areaName.isEmpty ? a.tripCode : a.areaName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: SupervisorText.heading.copyWith(fontSize: 17),
                ),
                Text(
                  [a.tripCode, dateText, a.scheduledTime, a.wasteTypeName]
                      .where((v) => v.trim().isNotEmpty)
                      .join(' · '),
                  style: SupervisorText.caption,
                ),
                if (crew.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      const Icon(Icons.person_outline_rounded,
                          size: 18, color: SupervisorTheme.mutedText),
                      const SizedBox(width: 4),
                      Expanded(
                        child: Text(crew,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: SupervisorText.label),
                      ),
                    ],
                  ),
                ],
                const SizedBox(height: 8),
                STextButton(
                  label: 'View on map',
                  icon: Icons.map_outlined,
                  onPressed: onMap,
                ),
              ],
            ),
          ),
          if (totalStops > 0) ...[
            const SizedBox(width: 12),
            SProgressRing(
              value: collectedStops / totalStops,
              label: '$collectedStops/$totalStops',
              caption: 'stops',
              size: 68,
              color: collectedStops >= totalStops
                  ? SupervisorTheme.success
                  : tone.color,
            ),
          ],
        ],
      ),
    );
  }
}
