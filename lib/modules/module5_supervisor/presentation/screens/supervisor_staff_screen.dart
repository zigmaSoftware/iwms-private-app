import 'package:flutter/material.dart';

import 'package:iwms_private_app/core/di.dart';
import 'package:iwms_private_app/modules/module5_supervisor/data/supervisor_models.dart';
import 'package:iwms_private_app/modules/module5_supervisor/data/supervisor_repository.dart';
import 'package:iwms_private_app/modules/module5_supervisor/presentation/widgets/kit/kit.dart';

/// Staff directory: search, role filter chips, and one row per person with
/// role · site · ID and a call button.
class SupervisorStaffScreen extends StatefulWidget {
  const SupervisorStaffScreen({super.key});

  @override
  State<SupervisorStaffScreen> createState() => _SupervisorStaffScreenState();
}

class _SupervisorStaffScreenState extends State<SupervisorStaffScreen> {
  static const String _allRoles = '';

  final SupervisorRepository _repo = getIt<SupervisorRepository>();

  bool _loading = true;
  String? _error;
  Map<String, List<SupervisorStaff>> _grouped = {};
  String _role = _allRoles;
  String _query = '';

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
      final staff = await _repo.fetchStaff();
      final grouped = <String, List<SupervisorStaff>>{};
      for (final s in staff) {
        // Group by ROLE ("Company Driver", "Company Supervisor"), not
        // designation. Designation is optional on Staffcreation and is unset
        // for every seeded staff member, so grouping on it collapsed the whole
        // list into a single "Unspecified" bucket.
        grouped.putIfAbsent(s.groupLabel, () => []).add(s);
      }
      if (!mounted) return;
      setState(() {
        _grouped = grouped;
        if (!_grouped.containsKey(_role)) _role = _allRoles;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = friendlyError(e, fallback: 'Could not load staff.');
        _loading = false;
      });
    }
  }

  bool _matches(SupervisorStaff s) {
    final q = _query.trim().toLowerCase();
    if (q.isEmpty) return true;
    return [s.name, s.empId, s.role, s.site, s.mobile]
        .any((v) => v.toLowerCase().contains(q));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: SupervisorTheme.background,
      appBar: SAppBar.adaptive(context, title: 'Staff'),
      body: _body(),
    );
  }

  Widget _body() {
    if (_loading) return const SLoading();
    if (_error != null) {
      return Center(child: SEmpty.error(message: _error!, onAction: _load));
    }
    final roles = _grouped.keys.toList()..sort();
    final searched = {
      for (final r in roles) r: _grouped[r]!.where(_matches).toList(),
    };
    final total = searched.values.fold<int>(0, (n, l) => n + l.length);
    final shownRoles = _role == _allRoles ? roles : [_role];

    return RefreshIndicator(
      color: SupervisorTheme.accent,
      onRefresh: _load,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.fromLTRB(
            16, 12, 16, 24 + MediaQuery.viewPaddingOf(context).bottom),
        children: [
          if (_grouped.isEmpty)
            const SCard(
              child: SEmpty(
                icon: Icons.groups_rounded,
                title: 'No staff found',
              ),
            )
          else ...[
            SSearchField(
              hint: 'Search name, ID, phone or site',
              initialValue: _query,
              onChanged: (v) => setState(() => _query = v),
            ),
            const SizedBox(height: 12),
            SFilterChips<String>(
              selected: _role,
              onChanged: (r) => setState(() => _role = r),
              segments: [
                SSegment(_allRoles, 'All', count: total),
                for (final r in roles)
                  SSegment(r, r, count: searched[r]!.length),
              ],
            ),
            const SizedBox(height: 4),
            if (shownRoles.every((r) => searched[r]!.isEmpty))
              SCard(
                child: SEmpty(
                  icon: Icons.search_off_rounded,
                  title: _query.isEmpty
                      ? 'Nobody in this role'
                      : 'No staff match "$_query"',
                ),
              )
            else
              for (final r in shownRoles)
                if (searched[r]!.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  SSectionHeader(title: r, count: searched[r]!.length),
                  SCard(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: Column(
                      children: [
                        for (final (i, s) in searched[r]!.indexed) ...[
                          if (i > 0)
                            const Divider(
                                height: 1, color: SupervisorTheme.hairline),
                          SPersonRow(
                            name: s.name.isEmpty ? 'Unnamed' : s.name,
                            subtitle: [
                              if (s.role.isNotEmpty) s.role,
                              if (s.site.isNotEmpty) s.site,
                              if (s.empId.isNotEmpty) 'ID ${s.empId}',
                            ].join(' · '),
                            phone: s.mobile.isEmpty ? null : s.mobile,
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
          ],
        ],
      ),
    );
  }
}
