import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';
import 'package:get_it/get_it.dart';

import 'package:iwms_private_app/core/ui/app_flash.dart';
import 'package:iwms_private_app/data/models/extra_collection_models.dart';
import 'package:iwms_private_app/data/models/operator_trip_models.dart';
import 'package:iwms_private_app/data/repositories/extra_collection_repository.dart';
import 'package:iwms_private_app/data/repositories/operator_trip_repository.dart';
import 'package:iwms_private_app/modules/module2_driver/presentation/theme/captain_theme.dart';
import 'package:iwms_private_app/modules/module2_driver/presentation/widgets/driver_weighment_screen.dart';

/// Extra collection (backend helpDoc 14-extra-collection.md): every stop on
/// the trip is done but the vehicle still has room, so the crew asks the
/// supervisor for nearby stops from other crews' trips. The supervisor
/// assigns some (they appear on this trip) or sends the crew for weighment.

/// Why a trip can't ask yet, or null when it can.
String? extraCollectionBlocker(OperatorTripToday t) {
  if (t.isClosed) return 'Trip already ended';
  if (!t.isStarted) return 'Start the trip first';
  final left = t.progress.total - t.progress.resolved;
  if (left > 0) return '$left ${left == 1 ? 'stop' : 'stops'} still to do';
  return null;
}

String _tripTitle(OperatorTripToday t) {
  final parts = [t.areaName, t.vehicle?.vehicleNo ?? '']
      .where((v) => v.isNotEmpty && v != '—');
  return parts.isEmpty ? t.assignmentUniqueId : parts.join(' · ');
}

String _crewLine(OperatorTripToday t) {
  final crew = t.crew;
  if (crew == null) return '';
  return [
    if (crew.driver != null) crew.driver!.displayName,
    ...crew.operators.map((o) => o.displayName),
  ].where((n) => n.trim().isNotEmpty).join(', ');
}

/// "Extra" tile → this sheet: the trip (pre-selected, with vehicle and crew),
/// optional spare room and note, and Submit request. The phone's position is
/// sent so the supervisor sees the nearest stops first.
class DriverExtraCollectionSheet extends StatefulWidget {
  const DriverExtraCollectionSheet({super.key, this.initialTripId});

  final String? initialTripId;

  static Future<ExtraCollectionRequest?> show(BuildContext context,
      {String? tripId}) {
    return showModalBottomSheet<ExtraCollectionRequest>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => DriverExtraCollectionSheet(initialTripId: tripId),
    );
  }

  @override
  State<DriverExtraCollectionSheet> createState() =>
      _DriverExtraCollectionSheetState();
}

class _DriverExtraCollectionSheetState
    extends State<DriverExtraCollectionSheet> {
  final _tripRepo = GetIt.instance<OperatorTripRepository>();
  final _repo = ExtraCollectionRepository();
  final _spareCtrl = TextEditingController();
  final _noteCtrl = TextEditingController();

  bool _loading = true;
  String? _loadError;
  List<OperatorTripToday> _trips = const [];
  String? _tripId;
  ExtraCollectionRequest? _existing;
  bool _checkingExisting = false;
  bool _sending = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _spareCtrl.dispose();
    _noteCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _loadError = null;
    });
    try {
      final trips = (await _tripRepo.fetchMyTripsToday())
          .where((t) => t.isLive || t.isStarted)
          .where((t) => !t.isClosed)
          .toList();
      if (!mounted) return;
      final preferred = trips
              .where((t) => t.assignmentUniqueId == widget.initialTripId)
              .firstOrNull ??
          trips.where((t) => extraCollectionBlocker(t) == null).firstOrNull ??
          trips.firstOrNull;
      setState(() {
        _trips = trips;
        _loading = false;
      });
      if (preferred != null) _select(preferred.assignmentUniqueId);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loadError = 'Could not load your trips. Pull to retry.';
        _loading = false;
      });
    }
  }

  Future<void> _select(String id) async {
    setState(() {
      _tripId = id;
      _existing = null;
      _error = null;
      _checkingExisting = true;
    });
    try {
      final existing = await _repo.fetchForTrip(id);
      if (!mounted || _tripId != id) return;
      setState(() {
        _existing = existing?.isPending == true ? existing : null;
        _checkingExisting = false;
      });
    } catch (_) {
      if (mounted && _tripId == id) setState(() => _checkingExisting = false);
    }
  }

  OperatorTripToday? get _trip =>
      _trips.where((t) => t.assignmentUniqueId == _tripId).firstOrNull;

  Future<void> _submit() async {
    final trip = _trip;
    if (trip == null) return;
    final spareText = _spareCtrl.text.trim();
    int? spare;
    if (spareText.isNotEmpty) {
      spare = int.tryParse(spareText);
      if (spare == null || spare <= 0) {
        setState(
            () => _error = 'Enter the spare room in kg, or leave it empty.');
        return;
      }
    }
    setState(() {
      _sending = true;
      _error = null;
    });
    Position? pos;
    try {
      pos = await Geolocator.getCurrentPosition(
        desiredAccuracy: LocationAccuracy.high,
      ).timeout(const Duration(seconds: 6));
    } catch (_) {
      // Best effort: without a position the supervisor sees stops by the
      // crew's last collected stop instead.
    }
    try {
      final request = await _repo.request(
        trip.assignmentUniqueId,
        spareCapacityKg: spare,
        note: _noteCtrl.text,
        latitude: pos?.latitude,
        longitude: pos?.longitude,
      );
      if (!mounted) return;
      AppFlash.success(context, 'Request sent. Waiting for your supervisor.');
      Navigator.of(context).pop(request);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _sending = false;
        _error = e.toString();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final trip = _trip;
    final blocker = trip == null ? null : extraCollectionBlocker(trip);
    final canSend = trip != null &&
        blocker == null &&
        _existing == null &&
        !_checkingExisting &&
        !_sending;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: Container(
        constraints:
            BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.9),
        decoration: BoxDecoration(
          color: CaptainTheme.surface,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        ),
        child: SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const _Handle(),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 4),
                child: Row(
                  children: [
                    _IconCircle(
                        icon: Icons.add_rounded, color: CaptainTheme.accent),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Extra collection',
                              style: TextStyle(
                                  fontSize: 19,
                                  fontWeight: FontWeight.w800,
                                  color: CaptainTheme.strongText)),
                          Text(
                              'All stops done and room left? Ask for nearby stops.',
                              style: TextStyle(
                                  fontSize: 14, color: CaptainTheme.mutedText)),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              Flexible(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
                  child: _body(trip, blocker),
                ),
              ),
              if (!_loading && _loadError == null && _trips.isNotEmpty)
                Container(
                  padding: const EdgeInsets.fromLTRB(20, 10, 20, 14),
                  decoration: BoxDecoration(
                    border:
                        Border(top: BorderSide(color: CaptainTheme.hairline)),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (_error != null) ...[
                        _Note(text: _error!, color: CaptainTheme.danger),
                        const SizedBox(height: 10),
                      ],
                      SizedBox(
                        height: 56,
                        child: ElevatedButton.icon(
                          onPressed: canSend ? _submit : null,
                          style: ElevatedButton.styleFrom(
                            backgroundColor: CaptainTheme.accent,
                            foregroundColor: Colors.white,
                            disabledBackgroundColor: CaptainTheme.hairline,
                            disabledForegroundColor: CaptainTheme.mutedText,
                            elevation: 0,
                            shape: RoundedRectangleBorder(
                                borderRadius: CaptainTheme.controlRadius),
                          ),
                          icon: _sending
                              ? const SizedBox.square(
                                  dimension: 20,
                                  child: CircularProgressIndicator(
                                      strokeWidth: 2.4, color: Colors.white))
                              : const Icon(Icons.send_rounded),
                          label: Text(
                            _existing != null
                                ? 'Already waiting for a decision'
                                : 'Submit request',
                            style: const TextStyle(
                                fontSize: 16, fontWeight: FontWeight.w800),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _body(OperatorTripToday? trip, String? blocker) {
    if (_loading) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 40),
        child: Center(child: CircularProgressIndicator()),
      );
    }
    if (_loadError != null) {
      return Column(children: [
        _Note(text: _loadError!, color: CaptainTheme.danger),
        TextButton(onPressed: _load, child: const Text('Retry')),
      ]);
    }
    if (_trips.isEmpty) {
      return _Note(
        text: 'You have no running trip today. Extra collection is for a '
            'trip whose stops are all done.',
        color: CaptainTheme.mutedText,
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Label('Trip'),
        for (final t in _trips)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: _TripOption(
              trip: t,
              selected: t.assignmentUniqueId == _tripId,
              blocker: extraCollectionBlocker(t),
              onTap: _sending ? null : () => _select(t.assignmentUniqueId),
            ),
          ),
        if (_checkingExisting)
          const LinearProgressIndicator(minHeight: 2)
        else if (_existing != null)
          _Note(
            text: 'A request for this trip is already waiting for your '
                'supervisor. You will be notified of the answer.',
            color: CaptainTheme.warning,
          )
        else if (blocker != null)
          _Note(
            text: 'Finish every stop on this trip first (collect it, or mark '
                'it Later / Not available).',
            color: CaptainTheme.mutedText,
          )
        else ...[
          const SizedBox(height: 8),
          _Label('Room left in the vehicle (optional)'),
          TextField(
            controller: _spareCtrl,
            enabled: !_sending,
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            style: const TextStyle(fontSize: 16),
            decoration: _input('e.g. 500', suffix: 'kg'),
          ),
          const SizedBox(height: 14),
          _Label('Note for the supervisor (optional)'),
          TextField(
            controller: _noteCtrl,
            enabled: !_sending,
            maxLines: 2,
            maxLength: 300,
            style: const TextStyle(fontSize: 16),
            decoration: _input('e.g. Half load, near Ward 12 market'),
          ),
          Row(children: [
            Icon(Icons.my_location_rounded,
                size: 16, color: CaptainTheme.mutedText),
            const SizedBox(width: 6),
            Expanded(
              child: Text('Your location is sent so nearby stops come first.',
                  style:
                      TextStyle(fontSize: 13, color: CaptainTheme.mutedText)),
            ),
          ]),
        ],
      ],
    );
  }

  InputDecoration _input(String hint, {String? suffix}) => InputDecoration(
        hintText: hint,
        suffixText: suffix,
        filled: true,
        fillColor: CaptainTheme.surfaceMuted,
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

class _TripOption extends StatelessWidget {
  const _TripOption({
    required this.trip,
    required this.selected,
    required this.blocker,
    required this.onTap,
  });

  final OperatorTripToday trip;
  final bool selected;
  final String? blocker;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final crew = _crewLine(trip);
    final p = trip.progress;
    return Material(
      color: selected
          ? CaptainTheme.accent.withValues(alpha: 0.08)
          : CaptainTheme.surfaceMuted,
      shape: RoundedRectangleBorder(
        borderRadius: CaptainTheme.controlRadius,
        side: BorderSide(
          color: selected ? CaptainTheme.accent : CaptainTheme.hairline,
          width: selected ? 2 : 1,
        ),
      ),
      child: InkWell(
        customBorder:
            RoundedRectangleBorder(borderRadius: CaptainTheme.controlRadius),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
          child: Row(
            children: [
              Icon(
                selected
                    ? Icons.radio_button_checked_rounded
                    : Icons.radio_button_off_rounded,
                color: selected ? CaptainTheme.accent : CaptainTheme.mutedText,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(_tripTitle(trip),
                        style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                            color: CaptainTheme.strongText)),
                    if (crew.isNotEmpty)
                      Text(crew,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                              fontSize: 14, color: CaptainTheme.mutedText)),
                    const SizedBox(height: 4),
                    Text(
                      blocker ?? 'All ${p.total} stops done',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: blocker == null
                            ? CaptainTheme.success
                            : CaptainTheme.warning,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Home card under the trip: offers the request when a running trip has
/// every stop done, then follows it — waiting (with countdown), stops
/// assigned, or go for weighment. Polls every 20 s while waiting.
class ExtraCollectionTripCard extends StatefulWidget {
  const ExtraCollectionTripCard({
    super.key,
    required this.trip,
    required this.onChanged,
  });

  final OperatorTripToday trip;
  final Future<void> Function() onChanged;

  @override
  State<ExtraCollectionTripCard> createState() =>
      _ExtraCollectionTripCardState();
}

class _ExtraCollectionTripCardState extends State<ExtraCollectionTripCard> {
  final _repo = ExtraCollectionRepository();
  ExtraCollectionRequest? _request;
  bool _loaded = false;
  Timer? _poll;
  Timer? _tick;

  /// The outcome the driver already dismissed (by request id).
  String? _dismissedId;

  bool get _eligible => extraCollectionBlocker(widget.trip) == null;

  @override
  void initState() {
    super.initState();
    _fetch();
  }

  @override
  void didUpdateWidget(covariant ExtraCollectionTripCard old) {
    super.didUpdateWidget(old);
    if (old.trip.assignmentUniqueId != widget.trip.assignmentUniqueId ||
        old.trip.progress.resolved != widget.trip.progress.resolved ||
        old.trip.progress.total != widget.trip.progress.total) {
      _fetch();
    }
  }

  @override
  void dispose() {
    _poll?.cancel();
    _tick?.cancel();
    super.dispose();
  }

  Future<void> _fetch() async {
    if (!widget.trip.isStarted || widget.trip.isClosed) {
      _setRequest(null);
      return;
    }
    try {
      final r = await _repo.fetchForTrip(widget.trip.assignmentUniqueId);
      if (!mounted) return;
      final wasPending = _request?.isPending == true;
      _setRequest(r);
      // Decided while we watched: the trip (new stops) needs a reload.
      if (wasPending && r != null && !r.isPending) await widget.onChanged();
    } catch (_) {
      if (mounted) setState(() => _loaded = true);
    }
  }

  void _setRequest(ExtraCollectionRequest? r) {
    setState(() {
      _request = r;
      _loaded = true;
    });
    _poll?.cancel();
    _tick?.cancel();
    if (r?.isPending == true) {
      _poll = Timer.periodic(const Duration(seconds: 20), (_) => _fetch());
      _tick = Timer.periodic(const Duration(seconds: 1), (_) {
        if (mounted) setState(() {});
      });
    }
  }

  Future<void> _ask() async {
    final r = await DriverExtraCollectionSheet.show(context,
        tripId: widget.trip.assignmentUniqueId);
    if (r != null && mounted) _setRequest(r);
  }

  @override
  Widget build(BuildContext context) {
    if (!_loaded || widget.trip.isClosed || !widget.trip.isStarted) {
      return const SizedBox.shrink();
    }
    final r = _request;
    if (r != null && r.uniqueId == _dismissedId) return const SizedBox.shrink();

    if (r?.isPending == true) {
      final left = r!.remaining();
      final mm = left?.inMinutes;
      final ss = left == null ? null : left.inSeconds % 60;
      return _Card(
        color: CaptainTheme.warning,
        icon: Icons.hourglass_top_rounded,
        title: 'Waiting for your supervisor',
        message: left == null
            ? 'Extra stops requested. Stay nearby.'
            : 'Extra stops requested · answer within '
                '${mm!}:${ss!.toString().padLeft(2, '0')}',
        trailing: IconButton(
          tooltip: 'Check now',
          onPressed: _fetch,
          icon: Icon(Icons.refresh_rounded, color: CaptainTheme.warning),
        ),
      );
    }
    if (r != null && r.isAssigned) {
      final n = r.assignedStops.length;
      return _Card(
        color: CaptainTheme.success,
        icon: Icons.add_location_alt_rounded,
        title: n == 0
            ? 'Extra stops assigned'
            : '$n extra ${n == 1 ? 'stop' : 'stops'} added',
        message:
            'They are on your stop list now. Collect them, then end the trip.',
        trailing:
            _Dismiss(onTap: () => setState(() => _dismissedId = r.uniqueId)),
      );
    }
    if (r != null && (r.isNotAssigned || r.isExpired)) {
      return _Card(
        color: CaptainTheme.info,
        icon: Icons.scale_rounded,
        title: r.isExpired ? 'No answer in time' : 'No extra stops today',
        message: r.reviewRemarks.isNotEmpty
            ? r.reviewRemarks
            : 'Proceed to the plant for weighment.',
        action: _CardAction(
          label: 'Weigh',
          icon: Icons.scale_rounded,
          onTap: () async {
            final saved = await DriverWeighmentScreen.push(context,
                tripId: widget.trip.assignmentUniqueId);
            if (saved == true && mounted) await widget.onChanged();
          },
        ),
        trailing:
            _Dismiss(onTap: () => setState(() => _dismissedId = r.uniqueId)),
      );
    }
    if (_eligible) {
      return _Card(
        color: CaptainTheme.accent,
        icon: Icons.add_rounded,
        title: 'Room left in the vehicle?',
        message: 'Ask your supervisor for nearby stops before going to weigh.',
        action: _CardAction(
          label: 'Ask for stops',
          icon: Icons.add_rounded,
          onTap: _ask,
        ),
      );
    }
    return const SizedBox.shrink();
  }
}

class _Card extends StatelessWidget {
  const _Card({
    required this.color,
    required this.icon,
    required this.title,
    required this.message,
    this.action,
    this.trailing,
  });

  final Color color;
  final IconData icon;
  final String title;
  final String message;
  final _CardAction? action;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.fromLTRB(14, 12, 8, 12),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: CaptainTheme.controlRadius,
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _IconCircle(icon: icon, color: color),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title,
                        style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                            color: CaptainTheme.strongText)),
                    const SizedBox(height: 2),
                    Text(message,
                        style: TextStyle(
                            fontSize: 14, color: CaptainTheme.mutedText)),
                  ],
                ),
              ),
              if (trailing != null) trailing!,
            ],
          ),
          if (action != null) ...[
            const SizedBox(height: 10),
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: SizedBox(
                height: 48,
                child: OutlinedButton.icon(
                  onPressed: action!.onTap,
                  style: OutlinedButton.styleFrom(
                    foregroundColor: color,
                    backgroundColor: CaptainTheme.surface,
                    side: BorderSide(color: color.withValues(alpha: 0.6)),
                    shape: RoundedRectangleBorder(
                        borderRadius: CaptainTheme.controlRadius),
                  ),
                  icon: Icon(action!.icon, size: 20),
                  label: Text(action!.label,
                      style: const TextStyle(
                          fontSize: 15, fontWeight: FontWeight.w800)),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _CardAction {
  const _CardAction(
      {required this.label, required this.icon, required this.onTap});
  final String label;
  final IconData icon;
  final VoidCallback onTap;
}

class _Dismiss extends StatelessWidget {
  const _Dismiss({required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => IconButton(
        tooltip: 'Dismiss',
        onPressed: onTap,
        icon: Icon(Icons.close_rounded, color: CaptainTheme.mutedText),
      );
}

class _IconCircle extends StatelessWidget {
  const _IconCircle({required this.icon, required this.color});
  final IconData icon;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
        width: 40,
        height: 40,
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.14),
          shape: BoxShape.circle,
        ),
        child: Icon(icon, color: color, size: 22),
      );
}

class _Handle extends StatelessWidget {
  const _Handle();

  @override
  Widget build(BuildContext context) => Center(
        child: Container(
          width: 40,
          height: 4,
          margin: const EdgeInsets.only(top: 12),
          decoration: BoxDecoration(
            color: CaptainTheme.hairline,
            borderRadius: BorderRadius.circular(2),
          ),
        ),
      );
}

class _Label extends StatelessWidget {
  const _Label(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Text(text,
            style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w700,
                color: CaptainTheme.strongText)),
      );
}

class _Note extends StatelessWidget {
  const _Note({required this.text, required this.color});
  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.08),
          borderRadius: CaptainTheme.controlRadius,
        ),
        child: Text(text,
            style: TextStyle(
                fontSize: 14,
                color: color == CaptainTheme.mutedText
                    ? CaptainTheme.strongText
                    : color,
                fontWeight: FontWeight.w600)),
      );
}
