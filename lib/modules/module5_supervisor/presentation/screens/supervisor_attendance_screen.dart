import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import 'package:iwms_private_app/modules/module5_supervisor/data/supervisor_models.dart';
import 'package:iwms_private_app/modules/module5_supervisor/logic/supervisor_bloc.dart';
import 'package:iwms_private_app/modules/module5_supervisor/presentation/widgets/kit/kit.dart';

/// A staff member on duty in the supervisor's zones today, derived from the
/// day's trip assignments.
class _StaffRow {
  _StaffRow({
    required this.name,
    required this.role,
    required this.area,
    required this.onDuty,
    this.phone,
    this.photoUrl,
    this.attendance,
  });

  final String name;
  final String role;
  final String area;
  final bool onDuty;
  final String? phone;
  final String? photoUrl;
  final String? attendance;
}

/// Crew on duty — read-only roster of drivers and operators on today's trips
/// in the supervisor's zones, split into "On a trip now" (trip in progress)
/// and "Assigned today". Each row has the attendance chip and a call button.
/// The host route supplies the app bar.
class SupervisorAttendanceScreen extends StatelessWidget {
  const SupervisorAttendanceScreen({super.key});

  List<_StaffRow> _roster(List<SupervisorAssignment> assignments) {
    final seen = <String>{};
    final rows = <_StaffRow>[];
    for (final a in assignments) {
      void add(String name, String role,
          {String? phone, String? photoUrl, String? attendance}) {
        if (name.trim().isEmpty || name.trim() == '—') return;
        final key = '$role:$name';
        if (!seen.add(key)) return;
        rows.add(_StaffRow(
          name: name,
          role: role,
          area: a.areaName,
          onDuty: a.isInProgress,
          phone: phone,
          photoUrl: photoUrl,
          attendance: attendance,
        ));
      }

      final crew = a.crew;
      final driver = crew?.driver;
      if (driver != null) {
        add(driver.displayName, 'Driver',
            phone: driver.phone,
            photoUrl: driver.photoUrl,
            attendance: driver.attendanceStatus);
      }
      add(a.driverName, 'Driver');
      for (final op in crew?.operators ?? const []) {
        add(op.displayName, 'Operator',
            phone: op.phone,
            photoUrl: op.photoUrl,
            attendance: op.attendanceStatus);
      }
      add(a.operatorName, 'Operator');
    }
    rows.sort((x, y) {
      if (x.onDuty == y.onDuty) return x.name.compareTo(y.name);
      return x.onDuty ? -1 : 1;
    });
    return rows;
  }

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<SupervisorBloc, SupervisorState>(
      builder: (context, state) => _buildBody(context, state),
    );
  }

  Widget _buildBody(BuildContext context, SupervisorState state) {
    if (state.status == SupervisorStatus.loading ||
        state.status == SupervisorStatus.initial) {
      return const SLoading();
    }
    if (state.status == SupervisorStatus.failure) {
      return Center(
        child: SEmpty.error(
          message: friendlyError(state.errorMessage ?? '',
              fallback: 'Could not load today\'s crew.'),
          onAction: () => context
              .read<SupervisorBloc>()
              .add(const SupervisorLoadRequested()),
        ),
      );
    }

    final roster = _roster(state.assignments);
    final onTrip = roster.where((r) => r.onDuty).toList();
    final assigned = roster.where((r) => !r.onDuty).toList();

    return RefreshIndicator(
      color: SupervisorTheme.accent,
      onRefresh: () async {
        context.read<SupervisorBloc>().add(const SupervisorRefreshRequested());
      },
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.fromLTRB(
            16, 12, 16, 24 + MediaQuery.viewPaddingOf(context).bottom),
        children: [
          if (roster.isEmpty)
            const SCard(
              child: SEmpty(
                icon: Icons.groups_rounded,
                title: 'No crew on trips today',
                message: 'No staff are assigned to trips in your zones today.',
              ),
            )
          else ...[
            SStatRow(children: [
              SStatTile(
                value: '${onTrip.length}',
                label: 'On a trip now',
                color: SupervisorTheme.info,
                icon: Icons.local_shipping_outlined,
              ),
              SStatTile(
                value: '${assigned.length}',
                label: 'Assigned today',
                icon: Icons.event_available_outlined,
              ),
            ]),
            if (onTrip.isNotEmpty) ..._section('On a trip now', onTrip),
            if (assigned.isNotEmpty) ..._section('Assigned today', assigned),
          ],
        ],
      ),
    );
  }

  List<Widget> _section(String title, List<_StaffRow> rows) => [
        const SizedBox(height: 16),
        SSectionHeader(title: title, count: rows.length),
        SCard(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Column(
            children: [
              for (final (i, r) in rows.indexed) ...[
                if (i > 0)
                  const Divider(height: 1, color: SupervisorTheme.hairline),
                SPersonRow(
                  name: r.name,
                  subtitle: [r.role, r.area]
                      .where((v) => v.trim().isNotEmpty)
                      .join(' · '),
                  photoUrl: r.photoUrl,
                  phone: (r.phone ?? '').trim().isEmpty ? null : r.phone,
                  trailing: (r.attendance ?? '').trim().isEmpty
                      ? null
                      : SAttendanceChip(r.attendance),
                ),
              ],
            ],
          ),
        ),
      ];
}
