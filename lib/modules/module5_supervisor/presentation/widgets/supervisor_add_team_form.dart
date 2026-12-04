import 'package:flutter/material.dart';

import 'package:iwms_private_app/core/di.dart';
import 'package:iwms_private_app/data/models/user_model.dart';
import 'package:iwms_private_app/data/repositories/auth_repository.dart';
import 'package:iwms_private_app/modules/module5_supervisor/data/supervisor_models.dart';
import 'package:iwms_private_app/modules/module5_supervisor/data/supervisor_repository.dart';
import 'package:iwms_private_app/modules/module5_supervisor/presentation/widgets/kit/kit.dart';
import 'package:iwms_private_app/modules/module5_supervisor/presentation/widgets/supervisor_multiselect_sheet.dart';

/// Teams "+Add" — creates a new `StaffTemplate` (driver + operator + extra
/// operators) under the supervisor's own geo hierarchy, read from their login
/// profile (`UserModel.geoScope`) since a brand-new template has no parent
/// record to inherit geo from. Pops `true` on success.
///
/// Also doubles as the "Edit team" form when [existingTeam] is passed: the
/// driver/operator prefill from it, the available-staff lookups exclude only
/// its OWN busy slots (so its current driver/operator still show up), and
/// saving calls `updateStaffTemplate` instead of `createStaffTemplate`.
class SupervisorAddTeamForm extends StatefulWidget {
  const SupervisorAddTeamForm({super.key, this.existingTeam});

  final SupervisorTeam? existingTeam;

  static Future<bool?> show(BuildContext context,
      {SupervisorTeam? existingTeam}) {
    return SSheet.show<bool>(
      context,
      builder: (_) => SupervisorAddTeamForm(existingTeam: existingTeam),
    );
  }

  @override
  State<SupervisorAddTeamForm> createState() => _SupervisorAddTeamFormState();
}

class _SupervisorAddTeamFormState extends State<SupervisorAddTeamForm> {
  final SupervisorRepository _repo = SupervisorRepository();

  bool _loadingOptions = true;
  String? _loadError;
  bool _saving = false;
  String? _saveError;

  List<SupervisorCrewOption> _drivers = const [];
  List<SupervisorCrewOption> _operators = const [];
  GeoScope? _geoScope;

  String? _driverId;
  String? _operatorId;
  List<SupervisorCrewOption> _extraOperators = const [];

  bool get _isEdit => widget.existingTeam != null;

  @override
  void initState() {
    super.initState();
    _driverId = widget.existingTeam?.driverId;
    _operatorId = widget.existingTeam?.operatorId;
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loadingOptions = true;
      _loadError = null;
    });
    try {
      // Excludes staff already driver/operator on another active team, so a
      // team member can't be double-booked into a second team. When editing,
      // this team's OWN current driver/operator are excluded from the
      // exclusion (still shown), since they're only "busy" on this template.
      final excludeId = widget.existingTeam?.uniqueId;
      final results = await Future.wait([
        _repo.fetchAvailableDrivers(excludeTemplateId: excludeId),
        _repo.fetchAvailableOperators(excludeTemplateId: excludeId),
      ]);
      final user = await getIt<AuthRepository>().getAuthenticatedUser();
      final team = widget.existingTeam;
      final drivers = _withExistingOption(
        results[0],
        team == null
            ? null
            : SupervisorCrewOption(
                uniqueId: team.driverId,
                name: team.driverName.isNotEmpty
                    ? team.driverName
                    : team.driverId,
              ),
      );
      var operators = _withExistingOption(
        results[1],
        team == null
            ? null
            : SupervisorCrewOption(
                uniqueId: team.operatorId,
                name: team.operatorName.isNotEmpty
                    ? team.operatorName
                    : team.operatorId,
              ),
      );
      if (team != null) {
        for (final id in team.extraOperatorIds) {
          operators = _withExistingOption(
            operators,
            SupervisorCrewOption(uniqueId: id, name: id),
          );
        }
      }
      final extras = team == null
          ? const <SupervisorCrewOption>[]
          : [
              for (final id in team.extraOperatorIds)
                _optionForId(operators, id) ??
                    SupervisorCrewOption(uniqueId: id, name: id),
            ];
      if (!mounted) return;
      setState(() {
        _drivers = drivers;
        _operators = operators;
        _driverId = _validId(_driverId, drivers);
        _operatorId = _validId(_operatorId, operators);
        _extraOperators = extras;
        _geoScope = user?.geoScope;
        _loadingOptions = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loadError =
            friendlyError(e, fallback: 'Could not load available staff.');
        _loadingOptions = false;
      });
    }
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

  List<SupervisorCrewOption> _withExistingOption(
    List<SupervisorCrewOption> options,
    SupervisorCrewOption? existing,
  ) {
    if (existing == null || existing.uniqueId.isEmpty) return options;
    if (options.any((option) => option.uniqueId == existing.uniqueId)) {
      return options;
    }
    return [existing, ...options];
  }

  SupervisorCrewOption? _optionForId(
    List<SupervisorCrewOption> options,
    String id,
  ) {
    for (final option in options) {
      if (option.uniqueId == id) return option;
    }
    return null;
  }

  String? _validId(String? id, List<SupervisorCrewOption> options) {
    if (id == null || id.isEmpty) return null;
    return options.any((option) => option.uniqueId == id) ? id : null;
  }

  bool get _canSave => _driverId != null && _operatorId != null && !_saving;

  /// Set on the first Save tap so missing fields show their error inline
  /// instead of the button silently doing nothing.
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
      final extraIds = _extraOperators.map((o) => o.uniqueId).toList();
      if (_isEdit) {
        await _repo.updateStaffTemplate(
          uniqueId: widget.existingTeam!.uniqueId,
          driverId: _driverId!,
          operatorId: _operatorId!,
          extraOperatorIds: extraIds,
        );
      } else {
        await _repo.createStaffTemplate(
          driverId: _driverId!,
          operatorId: _operatorId!,
          extraOperatorIds: extraIds,
          geo: _geoScope,
        );
      }
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saveError = friendlyError(e,
            fallback: _isEdit
                ? 'Could not save the team.'
                : 'Could not create the team.');
        _saving = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final ready = !_loadingOptions && _loadError == null;
    return SSheet(
      title: _isEdit ? 'Edit team' : 'New team',
      subtitle: _isEdit
          ? 'Change the driver, operator or extra operators'
          : 'A driver, an operator and any extra operators',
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
                        label: _isEdit ? 'Save changes' : 'Create team',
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

  Widget _body() {
    if (_loadingOptions) return const SLoading();
    if (_loadError != null) {
      return SEmpty.error(message: _loadError!, onAction: _load);
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!_isEdit && (_geoScope == null || _geoScope!.isEmpty)) ...[
          const SBanner(
            tone: SupervisorTone.waiting,
            message: 'Your account has no geo hierarchy on file — the new '
                'team will be created without a geo scope.',
          ),
          const SizedBox(height: 14),
        ],
        DropdownButtonFormField<String>(
          value: _dropdownValue(_driverId, _drivers),
          isExpanded: true,
          style: SupervisorTheme.inputTextStyle,
          dropdownColor: SupervisorTheme.surface,
          decoration: SupervisorTheme.inputDecoration('Driver').copyWith(
            prefixIcon: const Icon(Icons.local_shipping_outlined),
            errorText: _submitted && _driverId == null
                ? 'Choose a driver'
                : (_drivers.isEmpty ? 'No driver is free' : null),
          ),
          items: _drivers
              .map((d) => DropdownMenuItem(
                    value: d.uniqueId,
                    child: Text(d.name, overflow: TextOverflow.ellipsis),
                  ))
              .toList(),
          onChanged: _saving ? null : (v) => setState(() => _driverId = v),
        ),
        const SizedBox(height: 14),
        DropdownButtonFormField<String>(
          value: _dropdownValue(_operatorId, _operators),
          isExpanded: true,
          style: SupervisorTheme.inputTextStyle,
          dropdownColor: SupervisorTheme.surface,
          decoration: SupervisorTheme.inputDecoration('Operator').copyWith(
            prefixIcon: const Icon(Icons.engineering_outlined),
            errorText: _submitted && _operatorId == null
                ? 'Choose an operator'
                : (_operators.isEmpty ? 'No operator is free' : null),
          ),
          items: _operators
              .map((o) => DropdownMenuItem(
                    value: o.uniqueId,
                    child: Text(o.name, overflow: TextOverflow.ellipsis),
                  ))
              .toList(),
          onChanged: _saving ? null : (v) => setState(() => _operatorId = v),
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
        if (_extraOperators.isNotEmpty) ...[
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final o in _extraOperators)
                SPill(
                  label: o.name,
                  icon: Icons.person_outline_rounded,
                  color: SupervisorTheme.accent,
                  soft: SupervisorTheme.accentSoft,
                ),
            ],
          ),
        ],
      ],
    );
  }

  String? _dropdownValue(String? id, List<SupervisorCrewOption> options) {
    if (id == null || id.isEmpty) return null;
    return options.any((option) => option.uniqueId == id) ? id : null;
  }
}
