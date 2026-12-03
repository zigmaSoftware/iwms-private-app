import 'package:flutter/material.dart';
import 'package:iwms_private_app/core/di.dart';
import 'package:iwms_private_app/core/permissions/feature_access.dart';
import 'package:iwms_private_app/core/ui/app_flash.dart';
import '../../data/supervisor_models.dart';
import '../../data/supervisor_repository.dart';
import '../screens/supervisor_breakdowns_screen.dart';
import 'kit/kit.dart';
import 'supervisor_substitute_staff_sheet.dart';

enum _TripAction { staff, breakdown, approve, reject, cancel }

/// "Trip actions": one icon tile per permitted action, each with a one-line
/// explanation. Reject / Cancel are destructive and ask for a reason;
/// Approve asks for confirmation. Same permission rules as before.
class SupervisorTripActionsSheet {
  static Future<bool?> show(
    BuildContext context, {
    required String assignmentId,
    SupervisorAssignment? assignment,
  }) async {
    if (assignment != null && !assignment.isRemaining) return false;
    final canEdit =
        context.canDo('schedule-operations', 'daily-trip-assignments');
    final canStaff = context
        .canDo('schedule-setup', 'alternative-staff-templates', action: 'add');
    final canBreakdown =
        context.canDo('schedule-operations', 'vehicle-breakdowns');
    final actions = <_TripAction, _Spec>{
      if (canStaff)
        _TripAction.staff: const _Spec(
            Icons.swap_horiz_rounded,
            'Substitute staff',
            'Swap in an alternate team for this trip',
            SupervisorTone.running),
      if (canBreakdown && assignment?.hasPendingBreakdown == true)
        _TripAction.breakdown: const _Spec(
            Icons.car_crash_outlined,
            'Review vehicle breakdown',
            'Approve a replacement so the route continues',
            SupervisorTone.problem),
      if (canEdit &&
          assignment?.isScheduled == true &&
          assignment?.isPendingApproval == true) ...{
        _TripAction.approve: const _Spec(
            Icons.check_circle_outline_rounded,
            'Approve assignment',
            'Confirm the crew and vehicle for this trip',
            SupervisorTone.done),
        _TripAction.reject: const _Spec(
            Icons.block_rounded,
            'Reject assignment',
            'Send it back with a reason',
            SupervisorTone.problem),
      },
      if (canEdit && assignment?.isScheduled == true)
        _TripAction.cancel: const _Spec(
            Icons.cancel_outlined,
            'Cancel unstarted trip',
            'The trip will not run today',
            SupervisorTone.problem),
    };
    final selected = await SSheet.show<_TripAction>(
      context,
      builder: (sheetContext) => SSheet(
        title: 'Trip actions',
        subtitle: assignment == null
            ? null
            : [assignment.areaName, assignment.vehicleNo]
                .where((v) => v.trim().isNotEmpty)
                .join(' · '),
        child: actions.isEmpty
            ? const SEmpty(
                icon: Icons.lock_outline_rounded,
                title: 'No actions available',
                message:
                    'No changes are available for this trip with your current permissions.',
              )
            : Column(
                children: [
                  for (final e in actions.entries)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: SCard(
                        onTap: () => Navigator.of(sheetContext).pop(e.key),
                        padding: const EdgeInsets.fromLTRB(12, 12, 8, 12),
                        child: Row(
                          children: [
                            SIconSquare(
                                icon: e.value.icon,
                                color: e.value.tone.color,
                                soft: e.value.tone.soft),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(e.value.title,
                                      style: SupervisorText.label.copyWith(
                                          fontSize: 16,
                                          fontWeight: FontWeight.w700,
                                          color: e.value.tone ==
                                                  SupervisorTone.problem
                                              ? SupervisorTheme.danger
                                              : SupervisorTheme.strongText)),
                                  const SizedBox(height: 2),
                                  Text(e.value.help,
                                      style: SupervisorText.caption),
                                ],
                              ),
                            ),
                            const Icon(Icons.chevron_right_rounded,
                                color: SupervisorTheme.faintText),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
      ),
    );
    if (selected == null || !context.mounted) return false;
    if (selected == _TripAction.staff) {
      return SupervisorSubstituteStaffSheet.show(context,
          assignmentId: assignmentId);
    }
    if (selected == _TripAction.breakdown) {
      final id = assignment?.breakdownInfo['unique_id']?.toString();
      await Navigator.of(context).push(MaterialPageRoute(
          builder: (_) => SupervisorBreakdownsScreen(
              breakdownId: (id == null || id.isEmpty) ? null : id)));
      return true;
    }

    String? reason;
    if (selected == _TripAction.approve) {
      final ok = await SConfirmDialog.show(
        context,
        title: 'Approve this trip?',
        message: 'The crew and vehicle will be confirmed for this trip.',
        confirmLabel: 'Approve',
      );
      reason = ok ? '' : null;
    } else {
      final isCancel = selected == _TripAction.cancel;
      reason = await SReasonDialog.show(
        context,
        title: isCancel ? 'Cancel this trip?' : 'Reject this assignment?',
        message: isCancel
            ? 'The trip will not run today. The crew will be informed.'
            : 'The assignment goes back for changes.',
        label: 'Reason',
        hint: isCancel ? 'e.g. Vehicle unavailable' : 'What needs to change?',
        confirmLabel: isCancel ? 'Cancel trip' : 'Reject',
        required: true,
        destructive: true,
      );
    }
    if (reason == null || !context.mounted) return false;
    try {
      final repo = getIt<SupervisorRepository>();
      if (selected == _TripAction.cancel) {
        await repo.cancelScheduledTrip(assignmentId, reason);
      } else {
        await repo.reviewTripAssignment(assignmentId,
            approve: selected == _TripAction.approve, reason: reason);
      }
      if (context.mounted) {
        AppFlash.success(
            context,
            switch (selected) {
              _TripAction.approve => 'Trip approved.',
              _TripAction.reject => 'Assignment rejected.',
              _TripAction.cancel => 'Trip cancelled.',
              _ => 'Trip updated.',
            });
      }
      return true;
    } catch (e) {
      if (context.mounted) {
        AppFlash.error(
            context,
            friendlyError(e,
                fallback: 'Could not update the trip. Please refresh and retry.'));
      }
      return false;
    }
  }
}

class _Spec {
  const _Spec(this.icon, this.title, this.help, this.tone);
  final IconData icon;
  final String title;
  final String help;
  final SupervisorTone tone;
}
