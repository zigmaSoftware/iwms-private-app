import 'package:flutter/material.dart';

import 'package:iwms_private_app/modules/module5_supervisor/data/supervisor_models.dart';
import 'package:iwms_private_app/modules/module5_supervisor/presentation/widgets/kit/kit.dart';

/// A checkbox-list bottom sheet for picking zero or more [SupervisorCrewOption]s
/// (e.g. "extra operators"). Returns the selected list, or null if dismissed
/// without confirming.
class SupervisorMultiSelectSheet extends StatefulWidget {
  const SupervisorMultiSelectSheet({
    super.key,
    required this.title,
    required this.options,
    required this.initiallySelected,
  });

  final String title;
  final List<SupervisorCrewOption> options;
  final List<SupervisorCrewOption> initiallySelected;

  static Future<List<SupervisorCrewOption>?> show(
    BuildContext context, {
    required String title,
    required List<SupervisorCrewOption> options,
    required List<SupervisorCrewOption> initiallySelected,
  }) {
    return SSheet.show<List<SupervisorCrewOption>>(
      context,
      builder: (_) => SupervisorMultiSelectSheet(
        title: title,
        options: options,
        initiallySelected: initiallySelected,
      ),
    );
  }

  @override
  State<SupervisorMultiSelectSheet> createState() =>
      _SupervisorMultiSelectSheetState();
}

class _SupervisorMultiSelectSheetState
    extends State<SupervisorMultiSelectSheet> {
  late final Set<String> _selectedIds = widget.initiallySelected
      .map((o) => o.uniqueId)
      .toSet();

  String _query = '';

  @override
  Widget build(BuildContext context) {
    final q = _query.trim().toLowerCase();
    final shown = q.isEmpty
        ? widget.options
        : widget.options
            .where((o) => o.name.toLowerCase().contains(q))
            .toList();
    final count = _selectedIds.length;
    return SSheet(
      title: widget.title,
      subtitle: widget.options.isEmpty
          ? null
          : '$count of ${widget.options.length} selected',
      headerTrailing: count == 0
          ? null
          : STextButton(
              label: 'Clear',
              onPressed: () => setState(_selectedIds.clear),
            ),
      actions: Row(
        children: [
          Expanded(
            child: SSecondaryButton(
              label: 'Cancel',
              expand: true,
              onPressed: () => Navigator.of(context).pop(),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            flex: 2,
            child: SPrimaryButton(
              label: count == 0 ? 'Done' : 'Done ($count)',
              icon: Icons.check_rounded,
              expand: true,
              onPressed: () {
                final selected = widget.options
                    .where((o) => _selectedIds.contains(o.uniqueId))
                    .toList();
                Navigator.of(context).pop(selected);
              },
            ),
          ),
        ],
      ),
      child: widget.options.isEmpty
          ? const SEmpty(
              icon: Icons.person_off_outlined,
              title: 'No candidates available',
              message: 'Nobody else is free to add right now.',
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (widget.options.length > 6) ...[
                  SSearchField(
                    hint: 'Search by name',
                    onChanged: (v) => setState(() => _query = v),
                  ),
                  const SizedBox(height: 8),
                ],
                if (shown.isEmpty)
                  SEmpty(
                    icon: Icons.search_off_rounded,
                    title: 'No one matches "$_query"',
                  )
                else
                  for (final o in shown)
                    _row(o, _selectedIds.contains(o.uniqueId)),
              ],
            ),
    );
  }

  Widget _row(SupervisorCrewOption o, bool checked) {
    return InkWell(
      borderRadius: SupervisorTheme.controlRadius,
      onTap: () => setState(() =>
          checked ? _selectedIds.remove(o.uniqueId) : _selectedIds.add(o.uniqueId)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 52),
        child: Row(
          children: [
            Checkbox(
              value: checked,
              activeColor: SupervisorTheme.accent,
              onChanged: (v) => setState(() => v == true
                  ? _selectedIds.add(o.uniqueId)
                  : _selectedIds.remove(o.uniqueId)),
            ),
            const SizedBox(width: 4),
            SAvatar(name: o.name, size: 32),
            const SizedBox(width: 12),
            Expanded(
              child: Text(o.name,
                  style: SupervisorText.label.copyWith(
                      fontSize: 15,
                      fontWeight: checked ? FontWeight.w700 : FontWeight.w500)),
            ),
          ],
        ),
      ),
    );
  }
}
