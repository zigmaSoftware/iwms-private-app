import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import 'package:iwms_private_app/core/di.dart';
import 'package:iwms_private_app/core/ui/app_flash.dart';
import 'package:iwms_private_app/data/models/operator_trip_models.dart';
import 'package:iwms_private_app/modules/module5_supervisor/data/supervisor_models.dart';
import 'package:iwms_private_app/modules/module5_supervisor/data/supervisor_repository.dart';
import 'package:iwms_private_app/modules/module5_supervisor/logic/supervisor_bloc.dart';
import 'package:iwms_private_app/modules/module5_supervisor/presentation/widgets/kit/kit.dart';
import 'package:iwms_private_app/modules/module5_supervisor/presentation/widgets/supervisor_add_team_form.dart';
import 'package:iwms_private_app/modules/module5_supervisor/presentation/widgets/supervisor_alt_staff_template_form.dart';
import 'package:iwms_private_app/modules/module5_supervisor/presentation/widgets/supervisor_assignment_picker_dialog.dart';
import 'package:iwms_private_app/modules/module5_supervisor/presentation/widgets/supervisor_no_staff_dialog.dart';

/// Teams — the staff templates (driver + operator + extra operators) and
/// their alternates. Segmented Assigned / Unassigned / Alternates; each team
/// card shows its crew with today's attendance and call buttons.
class SupervisorTeamsScreen extends StatefulWidget {
  const SupervisorTeamsScreen({super.key});

  @override
  State<SupervisorTeamsScreen> createState() => _SupervisorTeamsScreenState();
}

enum _TeamsTab { assigned, unassigned, alternates }

enum _NewKind { team, alternate }

class _SupervisorTeamsScreenState extends State<SupervisorTeamsScreen> {
  final SupervisorRepository _repo = getIt<SupervisorRepository>();

  bool _loading = true;
  String? _error;
  List<SupervisorTeam> _teams = [];
  bool _checkingAvailability = false;
  _TeamsTab _tab = _TeamsTab.assigned;

  bool _loadingAlternates = true;
  String? _alternatesError;
  List<SupervisorAltStaffTemplate> _alternates = [];

  @override
  void initState() {
    super.initState();
    _load();
    _loadAlternates();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final teams = await _repo.fetchTeams();
      if (!mounted) return;
      setState(() {
        _teams = teams;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = friendlyError(e, fallback: 'Could not load teams.');
        _loading = false;
      });
    }
  }

  Future<void> _loadAlternates() async {
    setState(() {
      _loadingAlternates = true;
      _alternatesError = null;
    });
    try {
      final alternates = await _repo.fetchAlternativeStaffTemplates();
      if (!mounted) return;
      setState(() {
        _alternates = alternates;
        _loadingAlternates = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _alternatesError =
            friendlyError(e, fallback: 'Could not load alternates.');
        _loadingAlternates = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: SupervisorTheme.background,
      appBar: const SAppBar(
        title: 'Teams',
        subtitle: 'Crews and their substitutes',
      ),
      body: _body(),
      floatingActionButton: FloatingActionButton.extended(
        backgroundColor: SupervisorTheme.accent,
        foregroundColor: Colors.white,
        onPressed: _checkingAvailability ? null : _onNewTap,
        icon: _checkingAvailability
            ? const SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(
                    strokeWidth: 2, color: Colors.white),
              )
            : const Icon(Icons.add_rounded),
        label: const Text('New',
            style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
      ),
    );
  }

  Future<void> _onNewTap() async {
    final kind = await SSheet.show<_NewKind>(
      context,
      builder: (sheetContext) => SSheet(
        title: 'Create new',
        child: Column(
          children: [
            _NewChoice(
              icon: Icons.groups_2_outlined,
              title: 'Team',
              help: 'A driver, an operator and any extra operators',
              onTap: () => Navigator.of(sheetContext).pop(_NewKind.team),
            ),
            const SizedBox(height: 8),
            _NewChoice(
              icon: Icons.swap_horiz_rounded,
              title: 'Alternate',
              help: 'Substitute crew for a team over a date range',
              onTap: () => Navigator.of(sheetContext).pop(_NewKind.alternate),
            ),
          ],
        ),
      ),
    );
    if (!mounted || kind == null) return;
    if (kind == _NewKind.team) {
      await _onAddTeamTap();
    } else {
      await _onAddAlternateTap();
    }
  }

  Future<void> _onAddAlternateTap() async {
    final created = await SupervisorAltStaffTemplateForm.show(context);
    if (created == true) {
      await _loadAlternates();
      if (mounted) {
        AppFlash.success(context, 'Alternate created.');
        setState(() => _tab = _TeamsTab.alternates);
      }
    }
  }

  Future<void> _onAddTeamTap() async {
    setState(() => _checkingAvailability = true);
    bool hasAvailableStaff;
    try {
      final results = await Future.wait([
        _repo.fetchAvailableDrivers(),
        _repo.fetchAvailableOperators(),
      ]);
      hasAvailableStaff = results[0].isNotEmpty && results[1].isNotEmpty;
    } catch (_) {
      // If the availability check fails, fall back to letting the form's
      // own load/error handling surface the problem.
      hasAvailableStaff = true;
    }
    if (!mounted) return;
    setState(() => _checkingAvailability = false);

    if (!hasAvailableStaff) {
      final wantsAlternate = await SupervisorNoStaffDialog.show(context);
      if (!mounted || !wantsAlternate) return;
      final created = await SupervisorAltStaffTemplateForm.show(context);
      if (created == true) {
        await _loadAlternates();
        if (mounted) {
          AppFlash.success(context, 'Alternate created.');
          setState(() => _tab = _TeamsTab.alternates);
        }
      }
      return;
    }

    final created = await SupervisorAddTeamForm.show(context);
    if (created == true) {
      await _load();
      if (mounted) AppFlash.success(context, 'Team created.');
    }
  }

  Widget _body() {
    if (_loading) return const SLoading();
    if (_error != null) {
      return Center(child: SEmpty.error(message: _error!, onAction: _load));
    }

    // Today's assignments (shared SupervisorBloc), so each team card can show
    // whether it's on a trip right now, its attendance, and a "View trips"
    // action — without a second network round trip.
    return BlocBuilder<SupervisorBloc, SupervisorState>(
      builder: (context, state) {
        final assigned = _teams
            .where((t) => _assignmentsFor(t, state.assignments).isNotEmpty)
            .toList();
        final unassigned = _teams
            .where((t) => _assignmentsFor(t, state.assignments).isEmpty)
            .toList();

        Future<void> refresh() async {
          if (_tab == _TeamsTab.alternates) return _loadAlternates();
          context
              .read<SupervisorBloc>()
              .add(const SupervisorRefreshRequested());
          await _load();
        }

        return RefreshIndicator(
          color: SupervisorTheme.accent,
          onRefresh: refresh,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: EdgeInsets.fromLTRB(
                16, 12, 16, 96 + MediaQuery.viewPaddingOf(context).bottom),
            children: [
              SSegmented<_TeamsTab>(
                selected: _tab,
                onChanged: (t) => setState(() => _tab = t),
                segments: [
                  SSegment(_TeamsTab.assigned, 'On trips',
                      count: assigned.length),
                  SSegment(_TeamsTab.unassigned, 'Unassigned',
                      count: unassigned.length),
                  SSegment(_TeamsTab.alternates, 'Alternates',
                      count: _loadingAlternates ? null : _alternates.length),
                ],
              ),
              const SizedBox(height: 14),
              ...switch (_tab) {
                _TeamsTab.assigned => _teamList(assigned, state.assignments,
                    'No team is on a trip today.'),
                _TeamsTab.unassigned => _teamList(unassigned,
                    state.assignments, 'Every team has a trip today.',
                    done: true),
                _TeamsTab.alternates => _alternateList(),
              },
            ],
          ),
        );
      },
    );
  }

  List<Widget> _teamList(
    List<SupervisorTeam> teams,
    List<SupervisorAssignment> assignments,
    String emptyMessage, {
    bool done = false,
  }) {
    if (teams.isEmpty) {
      return [
        SCard(
          child: SEmpty(
            icon: Icons.groups_2_outlined,
            tone: done && _teams.isNotEmpty ? SupervisorTone.done : null,
            title: _teams.isEmpty ? 'No teams yet' : emptyMessage,
            message: _teams.isEmpty ? 'Tap "New" to create the first team.' : null,
          ),
        ),
      ];
    }
    return [
      for (final rawTeam in teams)
        Builder(builder: (context) {
          final teamAssignments = _assignmentsFor(rawTeam, assignments);
          final assignment = _primaryAssignment(teamAssignments);
          final team = rawTeam.withCrewFallback(assignment);
          return Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: _TeamCard(
              team: team,
              assignment: assignment,
              assignments: teamAssignments,
              onEdit: () => _onEditTeam(team),
            ),
          );
        }),
    ];
  }

  List<Widget> _alternateList() {
    if (_loadingAlternates) return const [SLoading()];
    if (_alternatesError != null) {
      return [
        SCard(
          child: SEmpty.error(
              message: _alternatesError!, onAction: _loadAlternates),
        ),
      ];
    }
    if (_alternates.isEmpty) {
      return const [
        SCard(
          child: SEmpty(
            icon: Icons.swap_horiz_rounded,
            title: 'No alternates',
            message: 'Create one when a team needs substitute crew.',
          ),
        ),
      ];
    }
    return [
      for (final alt in _alternates)
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: _AlternateCard(alt: alt),
        ),
    ];
  }

  List<SupervisorAssignment> _assignmentsFor(
    SupervisorTeam team,
    List<SupervisorAssignment> assignments,
  ) {
    final matches =
        assignments.where((a) => a.staffTemplateId == team.uniqueId).toList()
          ..sort((a, b) {
            final rankA = _assignmentSortRank(a);
            final rankB = _assignmentSortRank(b);
            if (rankA != rankB) return rankA.compareTo(rankB);
            final dateA = a.tripDate;
            final dateB = b.tripDate;
            if (dateA == null && dateB == null) return 0;
            if (dateA == null) return 1;
            if (dateB == null) return -1;
            return dateA.compareTo(dateB);
          });
    return matches;
  }

  SupervisorAssignment? _primaryAssignment(List<SupervisorAssignment> matches) {
    if (matches.isEmpty) return null;
    for (final a in matches) {
      if (a.isInProgress) return a;
    }
    return matches.first;
  }

  int _assignmentSortRank(SupervisorAssignment assignment) {
    if (assignment.isInProgress) return 0;
    if (assignment.isScheduled) return 1;
    if (assignment.isCompleted) return 2;
    if (assignment.isCancelled) return 3;
    return 4;
  }

  Future<void> _onEditTeam(SupervisorTeam team) async {
    final onTrip =
        _assignmentsFor(team, context.read<SupervisorBloc>().state.assignments)
            .any((a) => a.isInProgress);
    final confirmed = await SConfirmDialog.show(
      context,
      title: 'Edit team?',
      message: onTrip
          ? 'This team is on a trip right now. If you change the driver '
              'or operator, the trip will immediately reflect the new '
              'crew, and both the outgoing and incoming staff will be '
              'notified. Continue?'
          : 'If you change the driver or operator, both the outgoing '
              'and incoming staff will be notified. Continue?',
      confirmLabel: 'Continue',
    );
    if (!confirmed || !mounted) return;

    final saved = await SupervisorAddTeamForm.show(context, existingTeam: team);
    if (saved == true) {
      await _load();
      if (!mounted) return;
      AppFlash.success(context, 'Team updated.');
      context.read<SupervisorBloc>().add(const SupervisorRefreshRequested());
    }
  }
}

class _NewChoice extends StatelessWidget {
  const _NewChoice({
    required this.icon,
    required this.title,
    required this.help,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String help;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return SCard(
      onTap: onTap,
      padding: const EdgeInsets.fromLTRB(12, 12, 8, 12),
      child: Row(
        children: [
          SIconSquare(
              icon: icon,
              color: SupervisorTheme.accent,
              soft: SupervisorTheme.accentSoft),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title,
                    style: SupervisorText.label
                        .copyWith(fontSize: 16, fontWeight: FontWeight.w700)),
                const SizedBox(height: 2),
                Text(help, style: SupervisorText.caption),
              ],
            ),
          ),
          const Icon(Icons.chevron_right_rounded,
              color: SupervisorTheme.faintText),
        ],
      ),
    );
  }
}

SupervisorTone _approvalTone(String status) => switch (status.toUpperCase()) {
      'APPROVED' => SupervisorTone.done,
      'REJECTED' => SupervisorTone.problem,
      _ => SupervisorTone.waiting,
    };

String _pretty(String s) => s.isEmpty
    ? s
    : s
        .toLowerCase()
        .split(RegExp(r'[_\s]+'))
        .where((w) => w.isNotEmpty)
        .map((w) => '${w[0].toUpperCase()}${w.substring(1)}')
        .join(' ');

class _TeamCard extends StatelessWidget {
  const _TeamCard({
    required this.team,
    required this.assignment,
    required this.assignments,
    this.onEdit,
  });

  final SupervisorTeam team;
  final SupervisorAssignment? assignment;
  final List<SupervisorAssignment> assignments;
  final VoidCallback? onEdit;

  bool get _onTrip => assignment?.isInProgress ?? false;

  String get _title {
    final code = assignment?.crew?.templateCode ?? '';
    return code.trim().isNotEmpty ? code : team.uniqueId;
  }

  @override
  Widget build(BuildContext context) {
    final crew = assignment?.crew;
    final statusTone = _onTrip
        ? SupervisorTone.running
        : switch (team.status.toUpperCase()) {
            'ACTIVE' => SupervisorTone.done,
            _ => SupervisorTone.neutral,
          };
    final approval = team.approvalStatus.trim();
    return SCard(
      edgeColor: _onTrip ? SupervisorTheme.info : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(_title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: SupervisorText.heading.copyWith(fontSize: 17)),
              ),
              if (approval.isNotEmpty &&
                  approval.toUpperCase() != 'APPROVED') ...[
                SPill(
                  label: _pretty(approval),
                  color: _approvalTone(approval).color,
                  soft: _approvalTone(approval).soft,
                ),
                const SizedBox(width: 6),
              ],
              SPill(
                label: _onTrip ? 'On trip' : _pretty(team.status),
                color: statusTone.color,
                soft: statusTone.soft,
                dot: true,
              ),
            ],
          ),
          if (assignments.isNotEmpty) ...[
            const SizedBox(height: 2),
            Text(
              '${assignments.length} trip${assignments.length == 1 ? '' : 's'} today',
              style: SupervisorText.caption,
            ),
          ],
          const SizedBox(height: 6),
          _member(
            role: 'Driver',
            name: team.driverName,
            member: crew?.driver,
            showAttendance: crew != null,
          ),
          const Divider(height: 1, color: SupervisorTheme.hairline),
          _member(
            role: 'Operator',
            name: team.operatorName,
            member: crew?.operator,
            showAttendance: crew != null,
          ),
          if (crew != null && crew.extraOperators.isNotEmpty)
            for (final m in crew.extraOperators) ...[
              const Divider(height: 1, color: SupervisorTheme.hairline),
              _member(
                role: 'Extra operator',
                name: m.displayName,
                member: m,
                showAttendance: true,
              ),
            ]
          else if (team.extraCount > 0) ...[
            const SizedBox(height: 6),
            SInfoChip(
              icon: Icons.group_add_outlined,
              label:
                  '+${team.extraCount} extra operator${team.extraCount == 1 ? '' : 's'}',
            ),
          ],
          const SizedBox(height: 12),
          Row(
            children: [
              if (assignment != null)
                Expanded(
                  child: SSecondaryButton(
                    label: 'View trips',
                    icon: Icons.route_outlined,
                    expand: true,
                    onPressed: () => SupervisorAssignmentPickerDialog.show(
                      context,
                      title: _title,
                      assignments: assignments,
                    ),
                  ),
                ),
              if (assignment != null && onEdit != null)
                const SizedBox(width: 10),
              if (onEdit != null)
                Expanded(
                  child: SSecondaryButton(
                    label: 'Edit',
                    icon: Icons.edit_outlined,
                    color: SupervisorTheme.mutedText,
                    expand: true,
                    onPressed: onEdit,
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _member({
    required String role,
    required String name,
    required OperatorTripCrewMember? member,
    required bool showAttendance,
  }) {
    final displayName = name.trim().isNotEmpty
        ? name
        : (member?.displayName ?? '');
    return SPersonRow(
      name: displayName,
      subtitle: [
        role,
        if ((member?.empId ?? '').trim().isNotEmpty) member!.empId!,
      ].join(' · '),
      photoUrl: member?.photoUrl,
      phone: member?.phone,
      dense: true,
      trailing: showAttendance && displayName.trim().isNotEmpty
          ? SAttendanceChip(member?.attendanceStatus)
          : null,
    );
  }
}

class _AlternateCard extends StatelessWidget {
  const _AlternateCard({required this.alt});

  final SupervisorAltStaffTemplate alt;

  @override
  Widget build(BuildContext context) {
    final tone = _approvalTone(alt.approvalStatus);
    final dates =
        [alt.fromDate, alt.toDate].where((v) => v.isNotEmpty).join(' → ');
    return SCard(
      edgeColor: tone.color,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  alt.displayCode.isNotEmpty ? alt.displayCode : alt.uniqueId,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: SupervisorText.heading.copyWith(fontSize: 17),
                ),
              ),
              SPill(
                label: alt.approvalStatus.isEmpty
                    ? 'Pending'
                    : _pretty(alt.approvalStatus),
                color: tone.color,
                soft: tone.soft,
                dot: true,
              ),
            ],
          ),
          if (dates.isNotEmpty) ...[
            const SizedBox(height: 6),
            Align(
              alignment: Alignment.centerLeft,
              child: SInfoChip(icon: Icons.date_range_rounded, label: dates),
            ),
          ],
          const SizedBox(height: 6),
          SPersonRow(
              name: alt.driverName, subtitle: 'Driver', dense: true),
          const Divider(height: 1, color: SupervisorTheme.hairline),
          SPersonRow(
              name: alt.operatorName, subtitle: 'Operator', dense: true),
          if (alt.changeReason.isNotEmpty) ...[
            const SizedBox(height: 8),
            SBanner(
              tone: SupervisorTone.neutral,
              icon: Icons.notes_rounded,
              message: alt.changeReason,
            ),
          ],
        ],
      ),
    );
  }
}
