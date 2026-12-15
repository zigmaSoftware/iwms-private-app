import 'package:flutter/material.dart';

import 'package:iwms_private_app/data/models/staff_notification_models.dart';
import 'package:iwms_private_app/data/repositories/trip_retrip_repository.dart';
import 'package:iwms_private_app/modules/module5_supervisor/data/supervisor_models.dart';
import 'package:iwms_private_app/modules/module5_supervisor/presentation/screens/supervisor_breakdowns_screen.dart';
import 'package:iwms_private_app/modules/module5_supervisor/presentation/screens/supervisor_delay_review_screen.dart';
import 'package:iwms_private_app/modules/module5_supervisor/presentation/screens/supervisor_extra_collection_review_screen.dart';
import 'package:iwms_private_app/modules/module5_supervisor/presentation/screens/supervisor_grievance_screen.dart';
import 'package:iwms_private_app/modules/module5_supervisor/presentation/screens/supervisor_retrip_requests_screen.dart';
import 'package:iwms_private_app/modules/module5_supervisor/presentation/screens/supervisor_retrip_review_screen.dart';
import 'package:iwms_private_app/modules/module5_supervisor/presentation/screens/supervisor_teams_screen.dart';
import 'package:iwms_private_app/modules/module5_supervisor/presentation/widgets/supervisor_assignment_detail_sheet.dart';

/// Opens what a staff notification is about, using the ids the backend puts
/// in its `data` (retrip_request_id, vehicle_breakdown_id, delay_report_id,
/// ticket_id, assignment_id / trip_assignment_id).
///
/// [assignments] are the trips the supervisor already has loaded — a trip
/// notification opens that trip's detail when it is among them.
/// [onChanged] runs after a decision screen reports a change.
Future<void> openSupervisorNotification(
  BuildContext context,
  StaffNotification n, {
  List<SupervisorAssignment> assignments = const [],
  VoidCallback? onChanged,
}) async {
  String? id(String key) {
    final v = n.data[key]?.toString().trim();
    return (v == null || v.isEmpty) ? null : v;
  }

  final navigator = Navigator.of(context);
  Future<T?> push<T>(Widget screen) =>
      navigator.push<T>(MaterialPageRoute(builder: (_) => screen));

  switch (n.notificationType) {
    case 'RETRIP_REQUESTED':
    case 'RETRIP_APPROVED':
    case 'RETRIP_REJECTED':
      final requestId = id('retrip_request_id');
      if (n.notificationType == 'RETRIP_REQUESTED' && requestId != null) {
        try {
          final request = await TripRetripRepository().fetchRequest(requestId);
          final host = navigator.context;
          if (!host.mounted) return;
          if (request.isPending) {
            final decided =
                await SupervisorRetripReviewScreen.push(host, request);
            if (decided == true) onChanged?.call();
            return;
          }
        } catch (_) {
          // Fall through to the full list.
        }
      }
      await push<void>(const SupervisorRetripRequestsScreen());
      return;
    case 'EXTRA_COLLECTION_REQUESTED':
    case 'EXTRA_COLLECTION_EXPIRED':
      final extraId = id('extra_collection_request_id');
      if (extraId != null) {
        final decided = await SupervisorExtraCollectionReviewScreen.push(
            navigator.context, extraId);
        if (decided == true) onChanged?.call();
        return;
      }
    case 'VEHICLE_BREAKDOWN_REPORTED':
    case 'VEHICLE_REPLACEMENT_APPROVED':
    case 'VEHICLE_REPLACEMENT_REJECTED':
    case 'TRIP_NOT_SCHEDULED':
      await push<void>(SupervisorBreakdownsScreen(
          breakdownId: id('vehicle_breakdown_id') ?? id('breakdown_id')));
      onChanged?.call();
      return;
    case 'TRIP_DELAY_REPORTED':
      final reportId = id('delay_report_id');
      if (reportId != null) {
        final changed =
            await SupervisorDelayReviewScreen.push(navigator.context, reportId);
        if (changed == true) onChanged?.call();
        return;
      }
    case 'TICKET_ESCALATED_TO':
    case 'TICKET_ESCALATED':
      await push<void>(const SupervisorGrievanceScreen());
      return;
    case 'TEAM_CHANGED':
    case 'TEAM_SUBSTITUTED':
      await push<void>(const SupervisorTeamsScreen());
      return;
  }

  // Anything else that names a trip opens that trip, when it is loaded.
  final tripId = (n.notificationType == 'STOP_REASSIGNED'
          ? id('source_assignment_id')
          : null) ??
      id('assignment_id') ??
      id('trip_assignment_id') ??
      id('new_assignment_id');
  if (tripId != null) {
    final trip = assignments.where((a) => a.uniqueId == tripId).firstOrNull;
    final host = navigator.context;
    if (trip != null && host.mounted) {
      await SupervisorAssignmentDetailSheet.show(host, trip,
          onChanged: onChanged);
      return;
    }
  }
  // Nothing more specific to open: marking it read was the action.
}
