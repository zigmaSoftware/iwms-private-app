import 'package:flutter/material.dart';

import 'package:iwms_private_app/data/models/vehicle_breakdown_models.dart';
import 'package:iwms_private_app/data/repositories/vehicle_breakdown_repository.dart';
import 'package:iwms_private_app/modules/module5_supervisor/data/supervisor_repository.dart';
import 'package:iwms_private_app/core/ui/app_flash.dart';
import 'package:iwms_private_app/modules/module5_supervisor/presentation/widgets/kit/kit.dart';

/// "Change vehicle" for a trip that hasn't started — the fix for a trip
/// blocked because its vehicle is under breakdown (helpDoc
/// 11-vehicle-breakdown.md, P4). The crew stays the same.
///
/// Lists the vehicles `available-vehicles` offers for the trip's date:
/// active, not under breakdown and without another trip that day.
class SupervisorChangeVehicleSheet extends StatefulWidget {
  const SupervisorChangeVehicleSheet._({
    required this.assignmentId,
    required this.tripDate,
    required this.currentVehicleNo,
  });

  final String assignmentId;
  final DateTime tripDate;
  final String currentVehicleNo;

  /// Returns true when the vehicle was changed.
  static Future<bool?> show(
    BuildContext context, {
    required String assignmentId,
    DateTime? tripDate,
    String currentVehicleNo = '',
  }) {
    return SSheet.show<bool>(
      context,
      builder: (_) => SupervisorChangeVehicleSheet._(
        assignmentId: assignmentId,
        tripDate: tripDate ?? DateTime.now(),
        currentVehicleNo: currentVehicleNo,
      ),
    );
  }

  @override
  State<SupervisorChangeVehicleSheet> createState() =>
      _SupervisorChangeVehicleSheetState();
}

class _SupervisorChangeVehicleSheetState
    extends State<SupervisorChangeVehicleSheet> {
  final VehicleBreakdownRepository _vehicles = VehicleBreakdownRepository();
  final SupervisorRepository _repo = SupervisorRepository();

  bool _loading = true;
  String? _loadError;
  List<VehicleBreakdownOption> _options = const [];
  String? _selectedId;
  bool _saving = false;
  String? _saveError;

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
      final options = await _vehicles.fetchAvailableVehicles(widget.tripDate);
      if (!mounted) return;
      setState(() {
        _options = options;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loadError =
            friendlyError(e, fallback: 'Could not load free vehicles.');
        _loading = false;
      });
    }
  }

  Future<void> _submit() async {
    final id = _selectedId;
    if (id == null || _saving) return;
    final label = _options.firstWhere((o) => o.uniqueId == id).label;
    final current = widget.currentVehicleNo.isEmpty
        ? 'the current vehicle'
        : widget.currentVehicleNo;
    final ok = await SConfirmDialog.show(
      context,
      title: 'Move this trip to $label?',
      message: 'The trip moves off $current. The crew stays the same.',
      confirmLabel: 'Change vehicle',
    );
    if (!ok || !mounted) return;
    setState(() {
      _saving = true;
      _saveError = null;
    });
    try {
      await _repo.changeTripVehicle(widget.assignmentId, id);
      if (!mounted) return;
      AppFlash.success(context, 'Trip moved to $label.');
      Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saveError =
            friendlyError(e, fallback: 'Could not change the vehicle.');
        _saving = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return SSheet(
      title: 'Change vehicle',
      subtitle:
          '${widget.currentVehicleNo.isEmpty ? 'The vehicle' : widget.currentVehicleNo} '
          'is under breakdown. The trip keeps its crew.',
      actions: SPrimaryButton(
        label: 'Change vehicle',
        icon: Icons.swap_horiz_rounded,
        expand: true,
        busy: _saving,
        onPressed: _selectedId == null || _saving ? null : _submit,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (widget.currentVehicleNo.isNotEmpty) ...[
            Row(children: [
              const Text('Current', style: SupervisorText.caption),
              const SizedBox(width: 8),
              SPlateChip(widget.currentVehicleNo),
              const SizedBox(width: 8),
              const SPill(
                label: 'Breakdown',
                color: SupervisorTheme.danger,
                soft: SupervisorTheme.dangerSoft,
              ),
            ]),
            const SizedBox(height: 14),
          ],
          _body(),
          if (_saveError != null) ...[
            const SizedBox(height: 10),
            SBanner(message: _saveError!, tone: SupervisorTone.problem),
          ],
        ],
      ),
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
    if (_options.isEmpty) {
      return const SBanner(
        tone: SupervisorTone.problem,
        title: 'No vehicle is free that day',
        message:
            'The trip stays blocked until a vehicle frees up or this one is marked repaired.',
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SSectionHeader(title: 'Free vehicles', count: _options.length),
        for (final o in _options)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: SCard(
              onTap: _saving
                  ? null
                  : () => setState(() => _selectedId = o.uniqueId),
              padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
              borderColor:
                  _selectedId == o.uniqueId ? SupervisorTheme.accent : null,
              color: _selectedId == o.uniqueId
                  ? SupervisorTheme.accentSoft
                  : null,
              child: Row(
                children: [
                  Icon(
                    _selectedId == o.uniqueId
                        ? Icons.radio_button_checked_rounded
                        : Icons.radio_button_unchecked_rounded,
                    color: _selectedId == o.uniqueId
                        ? SupervisorTheme.accent
                        : SupervisorTheme.mutedText,
                  ),
                  const SizedBox(width: 12),
                  const Icon(Icons.local_shipping_outlined,
                      color: SupervisorTheme.mutedText),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(o.label,
                        style: SupervisorText.label.copyWith(
                            fontSize: 16, fontWeight: FontWeight.w700)),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}
