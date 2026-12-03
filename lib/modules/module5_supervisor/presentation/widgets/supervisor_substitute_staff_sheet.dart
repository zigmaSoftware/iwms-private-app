import 'package:flutter/material.dart';

import 'package:iwms_private_app/modules/module5_supervisor/data/supervisor_models.dart';
import 'package:iwms_private_app/modules/module5_supervisor/data/supervisor_repository.dart';
import 'package:iwms_private_app/core/ui/app_flash.dart';
import 'package:iwms_private_app/modules/module5_supervisor/presentation/widgets/kit/kit.dart';

/// "Substitute staff" — pick an existing staff template under the
/// supervisor's hierarchy and apply it onto [assignmentId]. The repository
/// converts it into the temporary substitution payload the backend expects.
class SupervisorSubstituteStaffSheet extends StatefulWidget {
  const SupervisorSubstituteStaffSheet({super.key, required this.assignmentId});

  final String assignmentId;

  static Future<bool?> show(BuildContext context, {required String assignmentId}) {
    return SSheet.show<bool>(
      context,
      builder: (_) => SupervisorSubstituteStaffSheet(assignmentId: assignmentId),
    );
  }

  @override
  State<SupervisorSubstituteStaffSheet> createState() =>
      _SupervisorSubstituteStaffSheetState();
}

class _SupervisorSubstituteStaffSheetState
    extends State<SupervisorSubstituteStaffSheet> {
  final SupervisorRepository _repo = SupervisorRepository();

  bool _loading = true;
  String? _loadError;
  bool _applying = false;
  String? _applyError;

  List<SupervisorTeam> _templates = const [];
  String? _selectedId;
  String _query = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _loadError = null;
    });
    try {
      final templates = await _repo.fetchTeams();
      if (!mounted) return;
      setState(() {
        _templates = templates;
        if (_selectedId != null &&
            !templates.any((t) => t.uniqueId == _selectedId)) {
          _selectedId = null;
        }
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loadError = friendlyError(e, fallback: 'Could not load teams.');
        _loading = false;
      });
    }
  }

  Future<void> _apply() async {
    if (_selectedId == null) return;
    final selected = _templates
        .where((template) => template.uniqueId == _selectedId)
        .cast<SupervisorTeam?>()
        .firstOrNull;
    if (selected == null) return;
    setState(() {
      _applying = true;
      _applyError = null;
    });
    try {
      await _repo.applyStaffTemplateSubstitution(
        assignmentId: widget.assignmentId,
        team: selected,
      );
      if (!mounted) return;
      AppFlash.success(context, 'Substitute crew applied to this trip.');
      Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _applyError =
            friendlyError(e, fallback: 'Could not apply the substitute crew.');
        _applying = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return SSheet(
      title: 'Substitute staff',
      subtitle: 'Pick a team under your hierarchy for this trip.',
      actions: SPrimaryButton(
        label: 'Apply team',
        icon: Icons.swap_horiz_rounded,
        expand: true,
        busy: _applying,
        onPressed: (_selectedId != null && !_applying) ? _apply : null,
      ),
      child: _body(),
    );
  }

  Widget _body() {
    if (_loading) return const SLoading(padding: EdgeInsets.all(24));
    if (_loadError != null) {
      return SBanner(
        message: _loadError!,
        tone: SupervisorTone.problem,
        actionLabel: 'Retry',
        onAction: _load,
      );
    }
    if (_templates.isEmpty) {
      return const SEmpty(
        icon: Icons.groups_outlined,
        title: 'No teams available',
        message: 'Create a team under Manage → Teams first.',
      );
    }
    final q = _query.trim().toLowerCase();
    final shown = q.isEmpty
        ? _templates
        : _templates
            .where((t) => '${t.label} ${t.driverName} ${t.operatorName}'
                .toLowerCase()
                .contains(q))
            .toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_templates.length > 5) ...[
          SSearchField(
            hint: 'Search team, driver or operator',
            onChanged: (v) => setState(() => _query = v),
          ),
          const SizedBox(height: 10),
        ],
        for (final t in shown)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: _TeamOption(
              team: t,
              selected: _selectedId == t.uniqueId,
              onTap: _applying
                  ? null
                  : () => setState(() => _selectedId = t.uniqueId),
            ),
          ),
        if (shown.isEmpty)
          const SEmpty(
              icon: Icons.search_off_rounded, title: 'No teams match'),
        if (_applyError != null) ...[
          const SizedBox(height: 6),
          SBanner(message: _applyError!, tone: SupervisorTone.problem),
        ],
      ],
    );
  }
}

class _TeamOption extends StatelessWidget {
  const _TeamOption({
    required this.team,
    required this.selected,
    required this.onTap,
  });

  final SupervisorTeam team;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    Widget person(IconData icon, String role, String name) => Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Row(children: [
            Icon(icon, size: 18, color: SupervisorTheme.mutedText),
            const SizedBox(width: 6),
            Text('$role ', style: SupervisorText.caption),
            Expanded(
              child: Text(name.isEmpty ? 'Not set' : name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: SupervisorText.label),
            ),
          ]),
        );
    return SCard(
      onTap: onTap,
      padding: const EdgeInsets.all(12),
      borderColor: selected ? SupervisorTheme.accent : null,
      color: selected ? SupervisorTheme.accentSoft : null,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            selected
                ? Icons.radio_button_checked_rounded
                : Icons.radio_button_unchecked_rounded,
            color: selected ? SupervisorTheme.accent : SupervisorTheme.mutedText,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(children: [
                  Expanded(
                    child: Text(team.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: SupervisorText.label.copyWith(
                            fontSize: 16, fontWeight: FontWeight.w700)),
                  ),
                  if (team.approvalStatus.trim().isNotEmpty)
                    SStatusPill(team.approvalStatus),
                ]),
                person(Icons.drive_eta_rounded, 'Driver', team.driverName),
                person(Icons.engineering_rounded, 'Operator', team.operatorName),
                if (team.extraCount > 0)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text('+${team.extraCount} extra operator'
                        '${team.extraCount == 1 ? '' : 's'}',
                        style: SupervisorText.caption),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
