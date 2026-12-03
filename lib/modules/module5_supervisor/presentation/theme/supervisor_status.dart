import 'package:flutter/material.dart';

import 'package:iwms_private_app/modules/module5_supervisor/presentation/theme/supervisor_theme.dart';

/// The five state meanings shared with the driver app.
enum SupervisorTone { done, running, waiting, problem, neutral }

extension SupervisorToneColors on SupervisorTone {
  Color get color => switch (this) {
        SupervisorTone.done => SupervisorTheme.success,
        SupervisorTone.running => SupervisorTheme.info,
        SupervisorTone.waiting => SupervisorTheme.warning,
        SupervisorTone.problem => SupervisorTheme.danger,
        SupervisorTone.neutral => SupervisorTheme.neutral,
      };

  Color get soft => switch (this) {
        SupervisorTone.done => SupervisorTheme.successSoft,
        SupervisorTone.running => SupervisorTheme.infoSoft,
        SupervisorTone.waiting => SupervisorTheme.warningSoft,
        SupervisorTone.problem => SupervisorTheme.dangerSoft,
        SupervisorTone.neutral => SupervisorTheme.neutralSoft,
      };

  IconData get icon => switch (this) {
        SupervisorTone.done => Icons.check_circle_rounded,
        SupervisorTone.running => Icons.play_circle_rounded,
        SupervisorTone.waiting => Icons.schedule_rounded,
        SupervisorTone.problem => Icons.error_rounded,
        SupervisorTone.neutral => Icons.radio_button_unchecked_rounded,
      };
}

/// A resolved status: what to call it and how to colour it.
@immutable
class SupervisorStatusStyle {
  const SupervisorStatusStyle(this.label, this.tone);

  final String label;
  final SupervisorTone tone;

  Color get color => tone.color;
  Color get soft => tone.soft;
  IconData get icon => tone.icon;
}

/// One map from any backend status string (trip, stop, re-trip, breakdown,
/// delay, grievance, attendance, vehicle) to a label and a tone, so the same
/// word is the same colour on every screen.
class SupervisorStatuses {
  SupervisorStatuses._();

  static const Map<String, SupervisorTone> _tones = {
    // done
    'completed': SupervisorTone.done,
    'collected': SupervisorTone.done,
    'resolved': SupervisorTone.done,
    'approved': SupervisorTone.done,
    'present': SupervisorTone.done,
    'verified': SupervisorTone.done,
    'active': SupervisorTone.done,
    'repaired': SupervisorTone.done,
    'awaiting closure': SupervisorTone.done,
    'day complete': SupervisorTone.done,
    // running
    'in progress': SupervisorTone.running,
    'running': SupervisorTone.running,
    'on trip': SupervisorTone.running,
    'live': SupervisorTone.running,
    'acknowledged': SupervisorTone.running,
    'submitted': SupervisorTone.running,
    'raised': SupervisorTone.running,
    'checked in': SupervisorTone.running,
    'assigned': SupervisorTone.running,
    'on duty': SupervisorTone.running,
    // waiting
    'pending': SupervisorTone.waiting,
    'reported': SupervisorTone.waiting,
    'collect later': SupervisorTone.waiting,
    'later': SupervisorTone.waiting,
    'skipped': SupervisorTone.waiting,
    'reopened': SupervisorTone.waiting,
    'leave': SupervisorTone.waiting,
    'on leave': SupervisorTone.waiting,
    'idle': SupervisorTone.waiting,
    'needs assignment': SupervisorTone.waiting,
    'needs setup': SupervisorTone.waiting,
    'blocked': SupervisorTone.waiting,
    'awaiting approval': SupervisorTone.waiting,
    'pending review': SupervisorTone.waiting,
    // problem
    'rejected': SupervisorTone.problem,
    'breakdown': SupervisorTone.problem,
    'not available': SupervisorTone.problem,
    'missed': SupervisorTone.problem,
    'not collected': SupervisorTone.problem,
    'escalated': SupervisorTone.problem,
    'overdue': SupervisorTone.problem,
    'absent': SupervisorTone.problem,
    'under breakdown': SupervisorTone.problem,
    // neutral
    'scheduled': SupervisorTone.neutral,
    'cancelled': SupervisorTone.neutral,
    'canceled': SupervisorTone.neutral,
    'expired': SupervisorTone.neutral,
    'inactive': SupervisorTone.neutral,
    'closed': SupervisorTone.neutral,
    'draft': SupervisorTone.neutral,
    'parked': SupervisorTone.neutral,
    'not started': SupervisorTone.neutral,
    'no data': SupervisorTone.neutral,
    'unassigned': SupervisorTone.neutral,
  };

  static String _normalise(String raw) =>
      raw.trim().toLowerCase().replaceAll('_', ' ').replaceAll('-', ' ');

  /// Tone for [raw]; unknown values are neutral.
  static SupervisorTone toneOf(String? raw) =>
      _tones[_normalise(raw ?? '')] ?? SupervisorTone.neutral;

  /// Label and tone for [raw]. [label] overrides the display text.
  static SupervisorStatusStyle of(String? raw, {String? label}) {
    final value = raw ?? '';
    return SupervisorStatusStyle(
      label ?? prettyLabel(value),
      toneOf(value),
    );
  }

  /// "IN_PROGRESS" → "In progress", "collect later" → "Collect later".
  static String prettyLabel(String raw) {
    final text = _normalise(raw);
    if (text.isEmpty) return '—';
    return '${text[0].toUpperCase()}${text.substring(1)}';
  }
}
