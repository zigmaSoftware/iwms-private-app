import 'package:flutter/material.dart';

import 'package:iwms_private_app/data/models/operator_trip_models.dart';
import 'package:iwms_private_app/modules/module5_supervisor/presentation/widgets/kit/kit.dart';

/// The trip's crew: one row per person — photo, name, role · emp id,
/// today's attendance and a call button. Opened from the trip card's crew
/// line / avatar stack and from the trip detail.
class SupervisorCrewDetailSheet extends StatelessWidget {
  const SupervisorCrewDetailSheet({super.key, required this.crew});

  final OperatorTripCrew crew;

  static Future<void> show(BuildContext context, OperatorTripCrew crew) {
    return SSheet.show<void>(
      context,
      builder: (_) => SupervisorCrewDetailSheet(crew: crew),
    );
  }

  @override
  Widget build(BuildContext context) {
    final members = <OperatorTripCrewMember>[
      if (crew.driver != null) crew.driver!,
      ...crew.operators,
    ];
    final team = crew.isAltActive
        ? (crew.altTemplateCode ?? crew.templateCode)
        : crew.templateCode;
    return SSheet(
      title: 'Crew',
      subtitle: [
        if ((team ?? '').trim().isNotEmpty) 'Team $team',
        if (crew.isAltActive) 'Substitute crew',
        '${members.length} ${members.length == 1 ? 'person' : 'people'}',
      ].join(' · '),
      child: members.isEmpty
          ? const SEmpty(
              icon: Icons.group_off_outlined,
              title: 'No crew assigned',
            )
          : Column(
              children: [
                for (final (i, m) in members.indexed) ...[
                  if (i > 0)
                    const Divider(height: 1, color: SupervisorTheme.hairline),
                  CrewMemberRow(member: m),
                ],
              ],
            ),
    );
  }
}

/// One crew member as a [SPersonRow]; reused by the trip detail.
class CrewMemberRow extends StatelessWidget {
  const CrewMemberRow({super.key, required this.member, this.dense = false});

  final OperatorTripCrewMember member;
  final bool dense;

  @override
  Widget build(BuildContext context) {
    final m = member;
    final status = (m.attendanceStatus ?? '').trim().isNotEmpty
        ? m.attendanceStatus!
        : (m.isPresent ? 'Present' : 'Not marked');
    return SPersonRow(
      name: _titleCase(m.displayName),
      subtitle: [
        if (m.roleLabel.trim().isNotEmpty) m.roleLabel,
        if ((m.empId ?? '').trim().isNotEmpty) m.empId!,
      ].join(' · '),
      photoUrl: m.photoUrl,
      phone: m.phone,
      status: status,
      dense: dense,
    );
  }

  static String _titleCase(String s) => s
      .split(RegExp(r'\s+'))
      .where((w) => w.isNotEmpty)
      .map((w) => w == '—'
          ? w
          : '${w[0].toUpperCase()}${w.substring(1).toLowerCase()}')
      .join(' ');
}
