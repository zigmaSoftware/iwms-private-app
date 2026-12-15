import 'package:flutter/material.dart';

import 'package:iwms_private_app/core/di.dart';
import 'package:iwms_private_app/core/ui/app_flash.dart';
import 'package:iwms_private_app/modules/module3_operator/presentation/screens/attendance/attendancehistory.dart';
import 'package:iwms_private_app/modules/module5_supervisor/data/supervisor_models.dart';
import 'package:iwms_private_app/modules/module5_supervisor/data/supervisor_repository.dart';
import 'package:iwms_private_app/modules/module5_supervisor/presentation/widgets/kit/kit.dart';

/// Attendance (oversight) — a staff directory where tapping a staff member
/// opens their punch records (from the `app_recognized` table via the
/// attendance-list endpoint). Read-only; no punching happens here.
class SupervisorStaffAttendanceScreen extends StatefulWidget {
  const SupervisorStaffAttendanceScreen({super.key});

  @override
  State<SupervisorStaffAttendanceScreen> createState() =>
      _SupervisorStaffAttendanceScreenState();
}

class _SupervisorStaffAttendanceScreenState
    extends State<SupervisorStaffAttendanceScreen> {
  final SupervisorRepository _repo = getIt<SupervisorRepository>();

  bool _loading = true;
  String? _error;
  SupervisorStaffAttendanceSummary _summary =
      SupervisorStaffAttendanceSummary.empty;
  String _query = '';
  String _activeFilter = 'present';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final summary = await _repo.fetchStaffAttendanceSummary();
      if (!mounted) return;
      setState(() {
        _summary = summary;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = friendlyError(e, fallback: 'Could not load staff attendance.');
        _loading = false;
      });
    }
  }

  List<SupervisorStaff> get _filtered {
    final source = _summary.listFor(_activeFilter);
    if (_query.trim().isEmpty) return source;
    final q = _query.toLowerCase();
    return source
        .where((s) =>
            s.name.toLowerCase().contains(q) ||
            s.designation.toLowerCase().contains(q) ||
            s.role.toLowerCase().contains(q) ||
            s.empId.toLowerCase().contains(q))
        .toList();
  }

  void _openRecords(SupervisorStaff staff) {
    if (staff.uniqueId.isEmpty) {
      AppFlash.info(context, 'Staff ID unavailable.');
      return;
    }
    Navigator.of(context).push(
      MaterialPageRoute(
          builder: (_) => AttendanceHistory(empId: staff.uniqueId)),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: SupervisorTheme.background,
      appBar: SAppBar.adaptive(
        context,
        title: 'Staff attendance',
        subtitle: 'Today · tap a person for their records',
      ),
      body: _body(),
    );
  }

  static const _statusLabels = {
    'present': 'Present',
    'absent': 'Absent',
    'leave': 'On leave',
  };

  Widget _body() {
    if (_loading) return const SLoading();
    if (_error != null) {
      return Center(child: SEmpty.error(message: _error!, onAction: _load));
    }
    final empty = _summary.presentCount == 0 &&
        _summary.absentCount == 0 &&
        _summary.leaveCount == 0;
    final list = _filtered;

    Widget tile(String key, int n, Color color, IconData icon) => SStatTile(
          value: '$n',
          label: _statusLabels[key]!,
          color: color,
          icon: icon,
          selected: _activeFilter == key,
          onTap: () => setState(() => _activeFilter = key),
        );

    return RefreshIndicator(
      color: SupervisorTheme.accent,
      onRefresh: _load,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.fromLTRB(
            16, 12, 16, 24 + MediaQuery.viewPaddingOf(context).bottom),
        children: [
          if (empty)
            const SCard(
              child:
                  SEmpty(icon: Icons.groups_rounded, title: 'No staff found'),
            )
          else ...[
            SStatRow(children: [
              tile('present', _summary.presentCount, SupervisorTheme.success,
                  Icons.check_circle_outline_rounded),
              tile('absent', _summary.absentCount, SupervisorTheme.danger,
                  Icons.cancel_outlined),
              tile('leave', _summary.leaveCount, SupervisorTheme.warning,
                  Icons.beach_access_outlined),
            ]),
            const SizedBox(height: 12),
            SSearchField(
              hint: 'Search name, role or ID',
              initialValue: _query,
              onChanged: (v) => setState(() => _query = v),
            ),
            const SizedBox(height: 12),
            SSectionHeader(
                title: _statusLabels[_activeFilter] ?? 'Staff',
                count: list.length),
            if (list.isEmpty)
              SCard(
                child: SEmpty(
                  icon: Icons.person_search_outlined,
                  title: _query.trim().isNotEmpty
                      ? 'No staff match "$_query"'
                      : _activeFilter == 'leave'
                          ? 'Nobody on leave'
                          : 'Nobody in this list',
                ),
              )
            else
              SCard(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Column(
                  children: [
                    for (final (i, s) in list.indexed) ...[
                      if (i > 0)
                        const Divider(
                            height: 1, color: SupervisorTheme.hairline),
                      SPersonRow(
                        name: s.name,
                        subtitle: [
                          if (s.designation.isNotEmpty) s.designation,
                          if (s.role.isNotEmpty) s.role,
                          if (s.empId.isNotEmpty) 'ID ${s.empId}',
                        ].join(' · '),
                        trailing: SAttendanceChip(
                            _statusLabels[_activeFilter] ?? s.attendanceStatus),
                        onTap: () => _openRecords(s),
                      ),
                    ],
                  ],
                ),
              ),
          ],
        ],
      ),
    );
  }
}
