import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get_it/get_it.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';

import 'package:iwms_private_app/core/ui/app_flash.dart';
import 'package:iwms_private_app/data/repositories/api_error_text.dart';
import 'package:iwms_private_app/data/models/operator_trip_models.dart';
import 'package:iwms_private_app/data/models/trip_weighment_models.dart';
import 'package:iwms_private_app/data/repositories/operator_trip_repository.dart';
import 'package:iwms_private_app/data/repositories/trip_weighment_repository.dart';
import 'package:iwms_private_app/modules/module2_driver/presentation/theme/captain_theme.dart';

/// "Weigh": record a weighbridge reading for a trip's collected secondary
/// bins — the app side of the web's Weighbridge Weighment Entry, on the same
/// endpoints (schedule-operations/trip-weighments/).
///
/// 1. Slip: take a photo or pick one; the server reads it (OCR) and fills the
///    form. Every value stays editable; warnings are shown, never applied.
/// 2. Reading: nearby or plant weighbridge, ticket, time, gross/tare/net.
/// 3. Bins: which unweighed bins this reading covers (a plant weighment
///    takes all of them).
class DriverWeighmentScreen extends StatefulWidget {
  const DriverWeighmentScreen({super.key, this.initialTripId});

  final String? initialTripId;

  static Future<bool?> push(BuildContext context, {String? tripId}) =>
      Navigator.of(context).push<bool>(MaterialPageRoute(
          builder: (_) => DriverWeighmentScreen(initialTripId: tripId)));

  @override
  State<DriverWeighmentScreen> createState() => _DriverWeighmentScreenState();
}

enum _Type { intermediate, plant }

class _DriverWeighmentScreenState extends State<DriverWeighmentScreen> {
  final _tripRepo = GetIt.instance<OperatorTripRepository>();
  final _repo = TripWeighmentRepository();
  final _picker = ImagePicker();

  final _bridgeCtrl = TextEditingController();
  final _ticketCtrl = TextEditingController();
  final _grossCtrl = TextEditingController();
  final _tareCtrl = TextEditingController();
  final _netCtrl = TextEditingController();
  final _remarksCtrl = TextEditingController();

  bool _loadingTrips = true;
  String? _tripsError;
  List<OperatorTripToday> _trips = const [];
  String? _tripId;

  bool _loadingState = false;
  String? _stateError;
  TripWeighingState? _state;

  File? _slip;
  bool _reading = false;
  WeighbridgeSlipReading? _slipReading;
  String? _readError;

  _Type _type = _Type.intermediate;
  DateTime _weighedAt = DateTime.now();
  bool _cumulative = true;
  final Set<String> _selectedBins = {};

  /// Net typed by hand (or read off the slip) rather than gross − tare.
  bool _netManual = false;

  bool _saving = false;
  final Map<String, String> _errors = {};
  String? _saveError;

  @override
  void initState() {
    super.initState();
    _grossCtrl.addListener(_recalcNet);
    _tareCtrl.addListener(_recalcNet);
    _loadTrips();
  }

  @override
  void dispose() {
    for (final c in [
      _bridgeCtrl,
      _ticketCtrl,
      _grossCtrl,
      _tareCtrl,
      _netCtrl,
      _remarksCtrl,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  String _failure(Object error, String fallback) {
    if (error is ApiRequestException) return error.message;
    return fallback;
  }

  // ---------------------------------------------------------------- data

  Future<void> _loadTrips() async {
    setState(() {
      _loadingTrips = true;
      _tripsError = null;
    });
    try {
      // Weighing is for bin trips that ran today (running or ended).
      final trips = (await _tripRepo.fetchMyTripsToday())
          .where((t) => t.hasBins && (t.isStarted || t.isClosed))
          .toList();
      if (!mounted) return;
      setState(() {
        _trips = trips;
        _loadingTrips = false;
      });
      final pick = trips
              .where((t) => t.assignmentUniqueId == widget.initialTripId)
              .firstOrNull ??
          trips.where((t) => !t.isClosed).firstOrNull ??
          trips.firstOrNull;
      if (pick != null) _selectTrip(pick.assignmentUniqueId);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _tripsError = _failure(e,
            'Could not load your trips. Check your connection and try again.');
        _loadingTrips = false;
      });
    }
  }

  Future<void> _selectTrip(String id) async {
    setState(() {
      _tripId = id;
      _state = null;
      _stateError = null;
      _loadingState = true;
      _selectedBins.clear();
    });
    try {
      final state = await _repo.fetchTripState(id);
      if (!mounted || _tripId != id) return;
      setState(() {
        _state = state;
        _loadingState = false;
        _selectedBins
            .addAll(state.pendingBins.map((b) => b.tripCollectionPointId));
        _cumulative = true;
        if (_tareCtrl.text.trim().isEmpty && state.tareWeightKg != null) {
          _tareCtrl.text = _fmt(state.tareWeightKg!);
        }
      });
    } catch (e) {
      if (!mounted || _tripId != id) return;
      setState(() {
        _stateError =
            _failure(e, 'Could not load this trip for weighing. Try again.');
        _loadingState = false;
      });
    }
  }

  Future<void> _pickSlip(ImageSource source) async {
    final picked = await _picker.pickImage(
      source: source,
      imageQuality: 85,
      maxWidth: 2200,
      maxHeight: 2200,
    );
    if (picked == null || !mounted) return;
    setState(() {
      _slip = File(picked.path);
      _slipReading = null;
      _readError = null;
    });
    await _readSlip();
  }

  Future<void> _readSlip() async {
    final slip = _slip;
    if (slip == null) return;
    setState(() {
      _reading = true;
      _readError = null;
    });
    try {
      final r = await _repo.readSlip(slip, tripAssignmentId: _tripId);
      if (!mounted) return;
      setState(() {
        _reading = false;
        _slipReading = r;
        if (r.weighbridgeName != null) _bridgeCtrl.text = r.weighbridgeName!;
        if (r.ticketNo != null) _ticketCtrl.text = r.ticketNo!;
        if (r.weighedAt != null) _weighedAt = r.weighedAt!;
        if (r.grossWeightKg != null) _grossCtrl.text = _fmt(r.grossWeightKg!);
        if (r.tareWeightKg != null) _tareCtrl.text = _fmt(r.tareWeightKg!);
        if (r.netWeightKg != null) {
          _netCtrl.text = _fmt(r.netWeightKg!);
          _netManual = r.grossWeightKg == null || r.tareWeightKg == null;
        }
        _errors.clear();
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _reading = false;
        _readError =
            '${_failure(e, 'Could not read the slip.')} You can enter the weights by hand below.';
      });
    }
  }

  // ---------------------------------------------------------------- form

  static String _fmt(double v) =>
      v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(2);

  double? _num(TextEditingController c) {
    final t = c.text.trim();
    return t.isEmpty ? null : double.tryParse(t);
  }

  void _recalcNet() {
    if (_netManual) return;
    final g = _num(_grossCtrl), t = _num(_tareCtrl);
    final text = (g != null && t != null && g > t) ? _fmt(g - t) : '';
    if (_netCtrl.text != text) _netCtrl.text = text;
    setState(() {});
  }

  double get _previousNet => (_state?.hasPrevious ?? false) && _cumulative
      ? _state!.previousNetWeightKg
      : 0;

  /// What this reading adds over the previous weighment (before bins that
  /// already had a weight are subtracted on the server).
  double? get _thisLoad {
    final net = _num(_netCtrl);
    if (net == null) return null;
    return net - _previousNet;
  }

  int get _binCount => _type == _Type.plant
      ? (_state?.pendingBins.length ?? 0)
      : _selectedBins.length;

  bool _validate() {
    _errors.clear();
    final g = _num(_grossCtrl), t = _num(_tareCtrl), n = _num(_netCtrl);
    if (_grossCtrl.text.trim().isNotEmpty && g == null) {
      _errors['gross'] = 'Enter a number';
    }
    if (_tareCtrl.text.trim().isNotEmpty && t == null) {
      _errors['tare'] = 'Enter a number';
    }
    if (g != null && t != null && t >= g) {
      _errors['tare'] = 'Tare must be less than gross';
    }
    if (n == null) {
      _errors['net'] = 'Enter gross and tare, or the net weight';
    } else if (n <= 0) {
      _errors['net'] = 'Net weight must be more than 0';
    } else if ((_thisLoad ?? 0) <= 0) {
      _errors['net'] =
          'Must be more than the previous reading (${_fmt(_previousNet)} kg)';
    }
    final prev = _state?.previousWeighedAt;
    if (prev != null && !_weighedAt.isAfter(prev)) {
      _errors['time'] =
          'Must be after the previous weighment (${DateFormat('d MMM, HH:mm').format(prev)})';
    }
    if (_binCount == 0) _errors['bins'] = 'Select at least one bin';
    setState(() {});
    return _errors.isEmpty;
  }

  Future<void> _save() async {
    final state = _state;
    if (state == null || _saving) return;
    if (!_validate()) {
      AppFlash.error(context, 'Check the highlighted fields.');
      return;
    }
    setState(() {
      _saving = true;
      _saveError = null;
    });
    try {
      final result = await _repo.create(
        tripAssignmentId: state.tripAssignmentId,
        weighmentType: _type == _Type.plant ? 'PLANT' : 'INTERMEDIATE',
        weighbridgeName: _bridgeCtrl.text,
        ticketNo: _ticketCtrl.text,
        weighedAt: _weighedAt,
        grossWeightKg: _num(_grossCtrl),
        tareWeightKg: _num(_tareCtrl),
        netWeightKg: _num(_netCtrl),
        isCumulative: state.hasPrevious ? _cumulative : true,
        tripCollectionPointIds:
            _type == _Type.plant ? const [] : _selectedBins.toList(),
        remarks: _remarksCtrl.text,
        slipImage: _slip,
      );
      if (!mounted) return;
      AppFlash.success(
        context,
        result.binCount > 0
            ? 'Weighment saved · ${_fmt(result.allocatedWeightKg)} kg over '
                '${result.binCount} ${result.binCount == 1 ? 'bin' : 'bins'}'
            : 'Weighment saved.',
      );
      Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _saveError = _failure(e,
            'Could not save the weighment. Check the entries and try again.');
      });
    }
  }

  Future<void> _pickTime() async {
    final date = await showDatePicker(
      context: context,
      initialDate: _weighedAt,
      firstDate: DateTime.now().subtract(const Duration(days: 3)),
      lastDate: DateTime.now().add(const Duration(days: 1)),
    );
    if (date == null || !mounted) return;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(_weighedAt),
    );
    if (time == null) return;
    setState(() => _weighedAt =
        DateTime(date.year, date.month, date.day, time.hour, time.minute));
  }

  // ---------------------------------------------------------------- UI

  @override
  Widget build(BuildContext context) {
    final state = _state;
    final closed = state?.hasPlantWeighment ?? false;
    final nothingToWeigh = state != null && state.pendingBins.isEmpty;
    final canSave = state != null && !closed && !nothingToWeigh && !_reading;
    return Scaffold(
      backgroundColor: CaptainTheme.background,
      appBar: AppBar(
        backgroundColor: CaptainTheme.surface,
        foregroundColor: CaptainTheme.strongText,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        title: const Text('Weighbridge entry',
            style: TextStyle(fontWeight: FontWeight.w800, fontSize: 18)),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(1),
          child: Divider(height: 1, color: CaptainTheme.hairline),
        ),
      ),
      body: _loadingTrips
          ? const Center(child: CircularProgressIndicator())
          : _tripsError != null
              ? _Message(
                  icon: Icons.cloud_off_rounded,
                  text: _tripsError!,
                  action: 'Retry',
                  onAction: _loadTrips)
              : _trips.isEmpty
                  ? const _Message(
                      icon: Icons.scale_outlined,
                      text:
                          'No bin trip is ready for weighing today. Start your assigned trip and collect at least one bin first.')
                  : GestureDetector(
                      onTap: () => FocusScope.of(context).unfocus(),
                      child: ListView(
                        padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
                        children: [
                          _Banner(
                              color: CaptainTheme.info,
                              text:
                                  'Choose your bin trip. Add the weighbridge slip or enter its weights, then review the bins before saving.'),
                          const SizedBox(height: 12),
                          if (_trips.length > 1) ...[
                            _tripPicker(),
                            const SizedBox(height: 12),
                          ],
                          if (_loadingState)
                            const Padding(
                              padding: EdgeInsets.all(32),
                              child: Center(child: CircularProgressIndicator()),
                            )
                          else if (_stateError != null)
                            _Message(
                                icon: Icons.error_outline_rounded,
                                text: _stateError!,
                                action: 'Retry',
                                onAction: () => _selectTrip(_tripId!))
                          else if (state != null) ...[
                            _tripSummary(state),
                            const SizedBox(height: 12),
                            if (closed)
                              _Banner(
                                color: CaptainTheme.success,
                                text: 'This trip was already weighed at the '
                                    'plant. Nothing more to weigh.',
                              )
                            else if (nothingToWeigh)
                              _Banner(
                                color: CaptainTheme.info,
                                text: 'No collected bins without a weight '
                                    'left on this trip.',
                              )
                            else ...[
                              _slipSection(),
                              const SizedBox(height: 12),
                              _readingSection(state),
                              const SizedBox(height: 12),
                              _binsSection(state),
                            ],
                          ],
                        ],
                      ),
                    ),
      bottomNavigationBar: canSave
          ? Container(
              padding: EdgeInsets.fromLTRB(
                  16, 10, 16, 10 + MediaQuery.viewPaddingOf(context).bottom),
              decoration: BoxDecoration(
                color: CaptainTheme.surface,
                border: Border(top: BorderSide(color: CaptainTheme.hairline)),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (_saveError != null) ...[
                    _Banner(color: CaptainTheme.danger, text: _saveError!),
                    const SizedBox(height: 8),
                  ],
                  if (_thisLoad != null && _thisLoad! > 0 && _binCount > 0)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Text(
                        '${_fmt(_thisLoad!)} kg over $_binCount '
                        '${_binCount == 1 ? 'bin' : 'bins'} · '
                        '≈ ${_fmt((_thisLoad! / _binCount * 100).roundToDouble() / 100)} kg each',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                            color: CaptainTheme.strongText),
                      ),
                    ),
                  SizedBox(
                    height: 56,
                    child: ElevatedButton.icon(
                      onPressed: _saving ? null : _save,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: CaptainTheme.success,
                        foregroundColor: Colors.white,
                        elevation: 0,
                        shape: RoundedRectangleBorder(
                            borderRadius: CaptainTheme.controlRadius),
                      ),
                      icon: _saving
                          ? const SizedBox.square(
                              dimension: 20,
                              child: CircularProgressIndicator(
                                  strokeWidth: 2.4, color: Colors.white))
                          : const Icon(Icons.check_rounded),
                      label: const Text('Save weighment',
                          style: TextStyle(
                              fontSize: 16, fontWeight: FontWeight.w800)),
                    ),
                  ),
                ],
              ),
            )
          : null,
    );
  }

  Widget _tripPicker() {
    return SizedBox(
      height: 48,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: _trips.length,
        separatorBuilder: (_, __) => const SizedBox(width: 8),
        itemBuilder: (_, i) {
          final t = _trips[i];
          final selected = t.assignmentUniqueId == _tripId;
          return ChoiceChip(
            selected: selected,
            onSelected:
                _saving ? null : (_) => _selectTrip(t.assignmentUniqueId),
            label: Text(
              [t.areaName, t.scheduledTimeLabel]
                  .where((v) => v.isNotEmpty && v != '—')
                  .join(' · '),
              style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: selected ? Colors.white : CaptainTheme.strongText),
            ),
            selectedColor: CaptainTheme.accent,
            backgroundColor: CaptainTheme.surface,
            showCheckmark: false,
            side: BorderSide(
                color: selected ? CaptainTheme.accent : CaptainTheme.hairline),
          );
        },
      ),
    );
  }

  Widget _tripSummary(TripWeighingState s) {
    return _Section(
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  s.vehicleNo.isEmpty ? s.tripAssignmentId : s.vehicleNo,
                  style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                      color: CaptainTheme.strongText),
                ),
                const SizedBox(height: 2),
                Text(
                  [
                    if (s.wasteTypes.isNotEmpty) s.wasteTypes.join(', '),
                    s.tripStatus,
                  ].join(' · '),
                  style: TextStyle(fontSize: 14, color: CaptainTheme.mutedText),
                ),
              ],
            ),
          ),
          _Stat(
              value: '${s.pendingBins.length}',
              label: 'to weigh',
              color: CaptainTheme.warning),
          const SizedBox(width: 14),
          _Stat(
              value: '${s.weighedBinCount}',
              label: 'weighed',
              color: CaptainTheme.success),
        ],
      ),
    );
  }

  Widget _slipSection() {
    final r = _slipReading;
    return _Section(
      title: 'Weighbridge slip',
      subtitle:
          'Optional: take or upload a clear photo to fill the fields automatically. Check every value before saving.',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_slip != null) ...[
            ClipRRect(
              borderRadius: CaptainTheme.controlRadius,
              child: Stack(
                children: [
                  Image.file(_slip!,
                      height: 180, width: double.infinity, fit: BoxFit.cover),
                  if (_reading)
                    Positioned.fill(
                      child: Container(
                        color: Colors.black.withValues(alpha: 0.45),
                        child: const Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            CircularProgressIndicator(color: Colors.white),
                            SizedBox(height: 10),
                            Text('Reading the slip…',
                                style: TextStyle(
                                    color: Colors.white,
                                    fontSize: 15,
                                    fontWeight: FontWeight.w700)),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 10),
          ],
          if (r != null) ...[
            _Banner(
              color: r.warnings.isEmpty && (r.confidence ?? 0) >= 0.8
                  ? CaptainTheme.success
                  : CaptainTheme.warning,
              text: [
                'Filled from the slip'
                    '${r.confidence == null ? '' : ' · ${(r.confidence! * 100).round()}% sure'}'
                    '. Check the values below.',
                ...r.warnings,
                if (r.notes.isNotEmpty) r.notes,
              ].join('\n'),
            ),
            const SizedBox(height: 10),
          ],
          if (_readError != null) ...[
            _Banner(
              color: CaptainTheme.warning,
              text: '$_readError',
              action: 'Try again',
              onAction: _readSlip,
            ),
            const SizedBox(height: 10),
          ],
          Row(
            children: [
              Expanded(
                child: _PickButton(
                  icon: Icons.photo_camera_rounded,
                  label: _slip == null ? 'Take photo' : 'Retake',
                  primary: _slip == null,
                  onTap: _reading || _saving
                      ? null
                      : () => _pickSlip(ImageSource.camera),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _PickButton(
                  icon: Icons.upload_file_rounded,
                  label: 'Upload',
                  primary: false,
                  onTap: _reading || _saving
                      ? null
                      : () => _pickSlip(ImageSource.gallery),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _readingSection(TripWeighingState s) {
    final tareHint = s.tareWeightKg == null
        ? null
        : s.tareSource == 'vehicle'
            ? 'From the vehicle record'
            : 'From the last weighment';
    return _Section(
      title: 'Weighbridge reading',
      subtitle:
          'Use gross and tare, or enter the net weight shown on your slip.',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SegmentedButton<_Type>(
            segments: const [
              ButtonSegment(
                  value: _Type.intermediate,
                  label: Text('Nearby bridge'),
                  icon: Icon(Icons.place_outlined)),
              ButtonSegment(
                  value: _Type.plant,
                  label: Text('Plant'),
                  icon: Icon(Icons.factory_outlined)),
            ],
            selected: {_type},
            showSelectedIcon: false,
            onSelectionChanged:
                _saving ? null : (v) => setState(() => _type = v.first),
            style: ButtonStyle(
              minimumSize: const WidgetStatePropertyAll(Size(0, 48)),
              textStyle: const WidgetStatePropertyAll(
                  TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
            ),
          ),
          if (_type == _Type.plant) ...[
            const SizedBox(height: 8),
            Text(
              'A plant weighment covers every unweighed bin and closes '
              'weighing for this trip.',
              style: TextStyle(fontSize: 13, color: CaptainTheme.mutedText),
            ),
          ],
          const SizedBox(height: 14),
          Row(children: [
            Expanded(
                child: _Field(label: 'Weighbridge', controller: _bridgeCtrl)),
            const SizedBox(width: 10),
            Expanded(
                child: _Field(label: 'Ticket no.', controller: _ticketCtrl)),
          ]),
          const SizedBox(height: 12),
          InkWell(
            borderRadius: CaptainTheme.controlRadius,
            onTap: _saving ? null : _pickTime,
            child: InputDecorator(
              decoration: _decoration('Weighed at', error: _errors['time']),
              child: Row(children: [
                Expanded(
                  child: Text(
                    DateFormat('d MMM yyyy, HH:mm').format(_weighedAt),
                    style: const TextStyle(fontSize: 16),
                  ),
                ),
                Icon(Icons.edit_calendar_rounded,
                    color: CaptainTheme.mutedText),
              ]),
            ),
          ),
          const SizedBox(height: 12),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: _Field(
                  label: 'Gross (kg)',
                  controller: _grossCtrl,
                  number: true,
                  error: _errors['gross'],
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _Field(
                  label: 'Tare (kg)',
                  controller: _tareCtrl,
                  number: true,
                  error: _errors['tare'],
                  helper: tareHint,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          _Field(
            label: 'Net (kg)',
            controller: _netCtrl,
            number: true,
            error: _errors['net'],
            helper: _netManual
                ? 'Entered by hand'
                : 'Gross − tare. Type here if the slip only shows net.',
            onChanged: (_) {
              final g = _num(_grossCtrl), t = _num(_tareCtrl);
              final auto = (g != null && t != null) ? _fmt(g - t) : '';
              setState(() => _netManual = _netCtrl.text.trim() != auto);
            },
          ),
          if (s.hasPrevious) ...[
            const SizedBox(height: 6),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              value: _cumulative,
              onChanged:
                  _saving ? null : (v) => setState(() => _cumulative = v),
              title: const Text('Vehicle still carries the previous load',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
              subtitle: Text(
                'Previous reading ${_fmt(s.previousNetWeightKg)} kg is '
                'subtracted. Turn off if the vehicle was unloaded since.',
                style: TextStyle(fontSize: 13, color: CaptainTheme.mutedText),
              ),
            ),
          ],
          const SizedBox(height: 6),
          _Field(label: 'Remarks (optional)', controller: _remarksCtrl),
        ],
      ),
    );
  }

  Widget _binsSection(TripWeighingState s) {
    final bins = s.pendingBins;
    final all = _selectedBins.length == bins.length;
    return _Section(
      title: 'Bins in this reading',
      subtitle: _type == _Type.plant
          ? 'All ${bins.length} unweighed bins are included'
          : '${_selectedBins.length} of ${bins.length} selected · the weight is '
              'split equally',
      trailing: _type == _Type.plant || bins.length < 2
          ? null
          : TextButton(
              onPressed: _saving
                  ? null
                  : () => setState(() => all
                      ? _selectedBins.clear()
                      : _selectedBins
                          .addAll(bins.map((b) => b.tripCollectionPointId))),
              child: Text(all ? 'Clear' : 'Select all',
                  style: const TextStyle(fontWeight: FontWeight.w700)),
            ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_errors['bins'] != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Text(_errors['bins']!,
                  style: TextStyle(
                      fontSize: 13,
                      color: CaptainTheme.danger,
                      fontWeight: FontWeight.w700)),
            ),
          for (final b in bins)
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              value: _type == _Type.plant ||
                  _selectedBins.contains(b.tripCollectionPointId),
              onChanged: _type == _Type.plant || _saving
                  ? null
                  : (v) => setState(() => v == true
                      ? _selectedBins.add(b.tripCollectionPointId)
                      : _selectedBins.remove(b.tripCollectionPointId)),
              title: Text(b.label.isEmpty ? 'Bin' : b.label,
                  style: const TextStyle(
                      fontSize: 15, fontWeight: FontWeight.w700)),
              subtitle: Text(
                [
                  if (b.wasteTypeName.isNotEmpty) b.wasteTypeName,
                  if (b.collectedAt != null)
                    'Collected ${DateFormat('HH:mm').format(b.collectedAt!)}',
                ].join(' · '),
                style: TextStyle(fontSize: 13, color: CaptainTheme.mutedText),
              ),
            ),
          if (s.binsWithWeight.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                '${s.binsWithWeight.length} collected '
                '${s.binsWithWeight.length == 1 ? 'bin already has' : 'bins already have'} '
                'a weight; it is subtracted, not split.',
                style: TextStyle(fontSize: 13, color: CaptainTheme.mutedText),
              ),
            ),
        ],
      ),
    );
  }

  InputDecoration _decoration(String label, {String? error, String? helper}) =>
      InputDecoration(
        labelText: label,
        errorText: error,
        helperText: helper,
        helperMaxLines: 2,
        filled: true,
        fillColor: CaptainTheme.surface,
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
        border: OutlineInputBorder(
          borderRadius: CaptainTheme.controlRadius,
          borderSide: BorderSide(color: CaptainTheme.hairline),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: CaptainTheme.controlRadius,
          borderSide: BorderSide(color: CaptainTheme.hairline),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: CaptainTheme.controlRadius,
          borderSide: BorderSide(color: CaptainTheme.accent, width: 1.6),
        ),
      );
}

class _Field extends StatelessWidget {
  const _Field({
    required this.label,
    required this.controller,
    this.number = false,
    this.error,
    this.helper,
    this.onChanged,
  });

  final String label;
  final TextEditingController controller;
  final bool number;
  final String? error;
  final String? helper;
  final ValueChanged<String>? onChanged;

  @override
  Widget build(BuildContext context) {
    final state =
        context.findAncestorStateOfType<_DriverWeighmentScreenState>();
    return TextField(
      controller: controller,
      onChanged: onChanged,
      keyboardType: number
          ? const TextInputType.numberWithOptions(decimal: true)
          : TextInputType.text,
      inputFormatters: number
          ? [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))]
          : null,
      style: const TextStyle(fontSize: 16),
      decoration: state?._decoration(label, error: error, helper: helper) ??
          InputDecoration(labelText: label, errorText: error),
    );
  }
}

class _Section extends StatelessWidget {
  const _Section(
      {required this.child, this.title, this.subtitle, this.trailing});

  final Widget child;
  final String? title;
  final String? subtitle;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: CaptainTheme.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: CaptainTheme.hairline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (title != null) ...[
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title!,
                          style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w800,
                              color: CaptainTheme.strongText)),
                      if (subtitle != null)
                        Text(subtitle!,
                            style: TextStyle(
                                fontSize: 13, color: CaptainTheme.mutedText)),
                    ],
                  ),
                ),
                if (trailing != null) trailing!,
              ],
            ),
            const SizedBox(height: 12),
          ],
          child,
        ],
      ),
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat({required this.value, required this.label, required this.color});
  final String value;
  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) => Column(
        children: [
          Text(value,
              style: TextStyle(
                  fontSize: 22, fontWeight: FontWeight.w800, color: color)),
          Text(label,
              style: TextStyle(fontSize: 13, color: CaptainTheme.mutedText)),
        ],
      );
}

class _PickButton extends StatelessWidget {
  const _PickButton({
    required this.icon,
    required this.label,
    required this.primary,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool primary;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final shape =
        RoundedRectangleBorder(borderRadius: CaptainTheme.controlRadius);
    return SizedBox(
      height: 52,
      child: primary
          ? ElevatedButton.icon(
              onPressed: onTap,
              style: ElevatedButton.styleFrom(
                backgroundColor: CaptainTheme.accent,
                foregroundColor: Colors.white,
                elevation: 0,
                shape: shape,
              ),
              icon: Icon(icon),
              label: Text(label,
                  style: const TextStyle(
                      fontSize: 15, fontWeight: FontWeight.w800)),
            )
          : OutlinedButton.icon(
              onPressed: onTap,
              style: OutlinedButton.styleFrom(
                foregroundColor: CaptainTheme.strongText,
                side: BorderSide(color: CaptainTheme.hairline),
                shape: shape,
              ),
              icon: Icon(icon),
              label: Text(label,
                  style: const TextStyle(
                      fontSize: 15, fontWeight: FontWeight.w800)),
            ),
    );
  }
}

class _Banner extends StatelessWidget {
  const _Banner({
    required this.color,
    required this.text,
    this.action,
    this.onAction,
  });

  final Color color;
  final String text;
  final String? action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.fromLTRB(12, 10, 6, 10),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.10),
          borderRadius: CaptainTheme.controlRadius,
          border: Border.all(color: color.withValues(alpha: 0.35)),
        ),
        child: Row(
          children: [
            Expanded(
              child: Text(text,
                  style: TextStyle(
                      fontSize: 14,
                      height: 1.35,
                      fontWeight: FontWeight.w600,
                      color: CaptainTheme.strongText)),
            ),
            if (action != null)
              TextButton(onPressed: onAction, child: Text(action!)),
          ],
        ),
      );
}

class _Message extends StatelessWidget {
  const _Message({
    required this.icon,
    required this.text,
    this.action,
    this.onAction,
  });

  final IconData icon;
  final String text;
  final String? action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 44, color: CaptainTheme.mutedText),
            const SizedBox(height: 12),
            Text(text,
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 15, color: CaptainTheme.strongText)),
            if (action != null) ...[
              const SizedBox(height: 12),
              OutlinedButton(onPressed: onAction, child: Text(action!)),
            ],
          ],
        ),
      );
}
