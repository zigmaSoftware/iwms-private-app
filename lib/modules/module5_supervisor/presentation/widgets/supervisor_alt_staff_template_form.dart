import 'package:flutter/material.dart';

import 'package:iwms_private_app/modules/module5_supervisor/data/supervisor_models.dart';
import 'package:iwms_private_app/modules/module5_supervisor/data/supervisor_repository.dart';
import 'package:iwms_private_app/modules/module5_supervisor/presentation/widgets/kit/kit.dart';
import 'package:iwms_private_app/modules/module5_supervisor/presentation/widgets/supervisor_multiselect_sheet.dart';

/// "Form ALT" — creates a new `AlternativeStaffTemplate` (staff substitution)
/// under the supervisor's own hierarchy. Pops `true` on success so the caller
/// can refresh its alt-template dropdown.
class SupervisorAltStaffTemplateForm extends StatefulWidget {
  const SupervisorAltStaffTemplateForm({super.key});

  static Future<bool?> show(BuildContext context) {
    return SSheet.show<bool>(
      context,
      builder: (_) => const SupervisorAltStaffTemplateForm(),
    );
  }

  @override
  State<SupervisorAltStaffTemplateForm> createState() =>
      _SupervisorAltStaffTemplateFormState();
}

class _SupervisorAltStaffTemplateFormState
    extends State<SupervisorAltStaffTemplateForm> {
  final SupervisorRepository _repo = SupervisorRepository();
  final _reasonController = TextEditingController();

  bool _loadingOptions = true;
  String? _loadError;
  bool _saving = false;
  String? _saveError;

  List<SupervisorTeam> _templates = const [];
  List<SupervisorCrewOption> _drivers = const [];
  List<SupervisorCrewOption> _operators = const [];

  String? _staffTemplateId;
  String? _driverId;
  String? _operatorId;
  List<SupervisorCrewOption> _extraOperators = const [];
  DateTime _fromDate = DateTime.now();
  DateTime? _toDate;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _reasonController.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loadingOptions = true;
      _loadError = null;
    });
    try {
      final results = await Future.wait([
        _repo.fetchTeams(),
        _repo.fetchDrivers(),
        _repo.fetchOperators(),
      ]);
      if (!mounted) return;
      setState(() {
        _templates = results[0] as List<SupervisorTeam>;
        _drivers = results[1] as List<SupervisorCrewOption>;
        _operators = results[2] as List<SupervisorCrewOption>;
        _loadingOptions = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loadError =
            friendlyError(e, fallback: 'Could not load teams and staff.');
        _loadingOptions = false;
      });
    }
  }

  /// Prefills driver/operator from the picked team so the supervisor doesn't
  /// have to re-select staff that's already obvious from the chosen team —
  /// only when the team's own driver/operator are present in the (unfiltered)
  /// _drivers/_operators lists, so the dropdown value is never invalid.
  void _onStaffTemplateChanged(String? templateId) {
    SupervisorTeam? team;
    for (final t in _templates) {
      if (t.uniqueId == templateId) {
        team = t;
        break;
      }
    }
    setState(() {
      _staffTemplateId = templateId;
      if (team != null) {
        if (_drivers.any((d) => d.uniqueId == team!.driverId)) {
          _driverId = team.driverId;
        }
        if (_operators.any((o) => o.uniqueId == team!.operatorId)) {
          _operatorId = team.operatorId;
        }
      }
    });
  }

  Future<void> _pickDate({required bool isFrom}) async {
    final initial = isFrom ? _fromDate : (_toDate ?? _fromDate);
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime.now().subtract(const Duration(days: 1)),
      lastDate: DateTime.now().add(const Duration(days: 365)),
    );
    if (picked == null) return;
    setState(() {
      if (isFrom) {
        _fromDate = picked;
        if (_toDate != null && _toDate!.isBefore(_fromDate)) _toDate = null;
      } else {
        _toDate = picked;
      }
    });
  }

  Future<void> _pickExtraOperators() async {
    final candidates =
        _operators.where((o) => o.uniqueId != _operatorId).toList();
    final result = await SupervisorMultiSelectSheet.show(
      context,
      title: 'Extra operators',
      options: candidates,
      initiallySelected: _extraOperators,
    );
    if (result != null) setState(() => _extraOperators = result);
  }

  String _fmt(DateTime d) => '${d.year.toString().padLeft(4, '0')}-'
      '${d.month.toString().padLeft(2, '0')}-'
      '${d.day.toString().padLeft(2, '0')}';

  /// To-date must not be before the from-date.
  bool get _datesValid => _toDate == null || !_toDate!.isBefore(_fromDate);

  bool get _canSave =>
      _staffTemplateId != null &&
      _driverId != null &&
      _operatorId != null &&
      _reasonController.text.trim().isNotEmpty &&
      _datesValid &&
      !_saving;

  /// Set on the first Save tap so missing fields show their error inline.
  bool _submitted = false;

  Future<void> _save() async {
    if (_saving) return;
    if (!_canSave) {
      setState(() => _submitted = true);
      return;
    }
    setState(() {
      _saving = true;
      _saveError = null;
    });
    try {
      await _repo.createAlternativeStaffTemplate(
        staffTemplateId: _staffTemplateId!,
        driverId: _driverId!,
        operatorId: _operatorId!,
        extraOperatorIds: _extraOperators.map((o) => o.uniqueId).toList(),
        fromDate: _fmt(_fromDate),
        toDate: _fmt(_toDate ?? _fromDate),
        changeReason: _reasonController.text.trim(),
      );
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saveError = friendlyError(e,
            fallback: 'Could not create the alternate template.');
        _saving = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final ready = !_loadingOptions && _loadError == null;
    return SSheet(
      title: 'New alternate',
      subtitle: 'Substitute crew for a team over a date range',
      actions: !ready
          ? null
          : Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (_saveError != null) ...[
                  SBanner(tone: SupervisorTone.problem, message: _saveError!),
                  const SizedBox(height: 10),
                ],
                Row(
                  children: [
                    Expanded(
                      child: SSecondaryButton(
                        label: 'Cancel',
                        expand: true,
                        onPressed: _saving
                            ? null
                            : () => Navigator.of(context).pop(false),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      flex: 2,
                      child: SPrimaryButton(
                        label: 'Create alternate',
                        icon: Icons.check_rounded,
                        expand: true,
                        busy: _saving,
                        onPressed: _saving ? null : _save,
                      ),
                    ),
                  ],
                ),
              ],
            ),
      child: _body(),
    );
  }

  String? _required(bool missing, String message) =>
      _submitted && missing ? message : null;

  Widget _body() {
    if (_loadingOptions) return const SLoading();
    if (_loadError != null) {
      return SEmpty.error(message: _loadError!, onAction: _load);
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _dropdown<String>(
          label: 'Team to substitute',
          icon: Icons.groups_2_outlined,
          value: _staffTemplateId,
          errorText: _required(_staffTemplateId == null, 'Choose a team'),
          items: _templates
              .map((t) => DropdownMenuItem(
                    value: t.uniqueId,
                    child: Text(
                      '${t.driverName} / ${t.operatorName}',
                      overflow: TextOverflow.ellipsis,
                    ),
                  ))
              .toList(),
          onChanged: _onStaffTemplateChanged,
        ),
        const SizedBox(height: 14),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: _dateField('From', _fromDate, true, null)),
            const SizedBox(width: 12),
            Expanded(
              child: _dateField(
                'To',
                _toDate ?? _fromDate,
                false,
                _datesValid ? null : 'Must be on or after From',
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),
        _dropdown<String>(
          label: 'Driver',
          icon: Icons.local_shipping_outlined,
          value: _driverId,
          errorText: _required(_driverId == null, 'Choose a driver'),
          items: _drivers
              .map((d) => DropdownMenuItem(
                    value: d.uniqueId,
                    child: Text(d.name, overflow: TextOverflow.ellipsis),
                  ))
              .toList(),
          onChanged: (v) => setState(() => _driverId = v),
        ),
        const SizedBox(height: 14),
        _dropdown<String>(
          label: 'Operator',
          icon: Icons.engineering_outlined,
          value: _operatorId,
          errorText: _required(_operatorId == null, 'Choose an operator'),
          items: _operators
              .map((o) => DropdownMenuItem(
                    value: o.uniqueId,
                    child: Text(o.name, overflow: TextOverflow.ellipsis),
                  ))
              .toList(),
          onChanged: (v) => setState(() => _operatorId = v),
        ),
        const SizedBox(height: 14),
        InkWell(
          borderRadius: SupervisorTheme.controlRadius,
          onTap: _saving ? null : _pickExtraOperators,
          child: InputDecorator(
            decoration:
                SupervisorTheme.inputDecoration('Extra operators').copyWith(
              prefixIcon: const Icon(Icons.group_add_outlined),
              suffixIcon: const Icon(Icons.chevron_right_rounded),
            ),
            child: Text(
              _extraOperators.isEmpty
                  ? 'None — tap to add'
                  : _extraOperators.map((o) => o.name).join(', '),
              overflow: TextOverflow.ellipsis,
              style: SupervisorTheme.inputTextStyle.copyWith(
                  color: _extraOperators.isEmpty
                      ? SupervisorTheme.faintText
                      : null),
            ),
          ),
        ),
        const SizedBox(height: 14),
        TextField(
          controller: _reasonController,
          enabled: !_saving,
          minLines: 1,
          maxLines: 3,
          style: SupervisorTheme.inputTextStyle,
          decoration: SupervisorTheme.inputDecoration('Reason for change')
              .copyWith(
            hintText: 'e.g. Driver on leave',
            errorText: _required(_reasonController.text.trim().isEmpty,
                'Enter a reason'),
          ),
          onChanged: (_) => setState(() {}),
        ),
      ],
    );
  }

  Widget _dateField(
      String label, DateTime value, bool isFrom, String? errorText) {
    return InkWell(
      borderRadius: SupervisorTheme.controlRadius,
      onTap: _saving ? null : () => _pickDate(isFrom: isFrom),
      child: InputDecorator(
        decoration: SupervisorTheme.inputDecoration(label).copyWith(
          prefixIcon: const Icon(Icons.event_outlined),
          errorText: errorText,
          errorMaxLines: 2,
        ),
        child: Text(_fmt(value), style: SupervisorTheme.inputTextStyle),
      ),
    );
  }

  Widget _dropdown<T>({
    required String label,
    required IconData icon,
    required T? value,
    required List<DropdownMenuItem<T>> items,
    required ValueChanged<T?> onChanged,
    String? errorText,
  }) {
    return DropdownButtonFormField<T>(
      value: value,
      isExpanded: true,
      style: SupervisorTheme.inputTextStyle,
      dropdownColor: SupervisorTheme.surface,
      decoration: SupervisorTheme.inputDecoration(label).copyWith(
        prefixIcon: Icon(icon),
        errorText: errorText,
      ),
      items: items,
      onChanged: _saving ? null : onChanged,
    );
  }
}
