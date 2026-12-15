import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:geolocator/geolocator.dart';
import 'package:intl/intl.dart';

import 'package:iwms_private_app/core/api_config.dart';
import 'package:iwms_private_app/core/network/authorized_dio.dart';
import 'package:iwms_private_app/core/ui/app_flash.dart';
import 'package:iwms_private_app/modules/module3_operator/presentation/screens/attendance/attendancehistory.dart';
import 'package:iwms_private_app/modules/module3_operator/presentation/screens/attendance/camerapage.dart';
import 'package:iwms_private_app/modules/module5_supervisor/data/supervisor_self_store.dart';
import 'package:iwms_private_app/modules/module5_supervisor/logic/supervisor_bloc.dart';
import 'package:iwms_private_app/modules/module5_supervisor/presentation/screens/attendance/supervisor_face_register.dart';
import 'package:iwms_private_app/modules/module5_supervisor/presentation/widgets/kit/kit.dart';
import 'package:iwms_private_app/modules/module5_supervisor/presentation/widgets/supervisor_animated_nav_bar.dart';

/// "Me" tab — the supervisor's own day and identity in one place:
///   1. profile header (photo, name, designation, ID, area)
///   2. my attendance: status, live worked timer, check-in/out, one 64px
///      Punch button (face recognition via [CameraScreen]), Register face
///   3. this month: Present / Leave / Permission + recent records + history
///   4. profile details and area scope
///   5. log out (confirmed)
///
/// Replaces the separate glass Attendance tab and the Profile tab. Same
/// endpoints: `daily-attendance/today|summary|list`, `staff-profile/`,
/// `recognize/` (punch) and `register/` (face).
class SupervisorMeScreen extends StatefulWidget {
  const SupervisorMeScreen({
    super.key,
    required this.name,
    required this.empId,
    required this.onLogout,
    this.attendanceAllowed = true,
  });

  final String name;
  final String? empId;
  final VoidCallback onLogout;

  /// `supervisor.attendance` grant — hides the punch section when false.
  final bool attendanceAllowed;

  @override
  State<SupervisorMeScreen> createState() => _SupervisorMeScreenState();
}

class _SupervisorMeScreenState extends State<SupervisorMeScreen> {
  final _store = SupervisorSelfStore.instance;

  bool _statusLoading = false;
  String? _statusError;
  int _presentDays = 0;
  int _leaveDays = 0;
  int _permDays = 0;
  bool _recordsLoading = false;
  String? _recordsError;
  List<Map<String, dynamic>> _records = const [];
  String? _location;

  Timer? _tick;
  Timer? _sync;
  DateTime _now = DateTime.now();

  String? get _id {
    final id = widget.empId?.trim() ?? '';
    return id.isEmpty ? null : id;
  }

  @override
  void initState() {
    super.initState();
    _store.loadProfile(_id);
    if (widget.attendanceAllowed) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _loadAll());
      _fetchLocation();
    }
  }

  @override
  void dispose() {
    _tick?.cancel();
    _sync?.cancel();
    super.dispose();
  }

  Future<void> _loadAll() async {
    await Future.wait([_loadStatus(), _loadSummary(), _loadRecords()]);
  }

  Future<void> _loadStatus() async {
    if (_id == null) return;
    setState(() {
      _statusLoading = true;
      _statusError = null;
    });
    try {
      await _store.loadToday(_id);
    } catch (e) {
      _statusError =
          friendlyError(e, fallback: 'Could not load today\'s attendance.');
    }
    if (!mounted) return;
    setState(() => _statusLoading = false);
    _configureTimers();
  }

  /// Live second ticker + a 1-minute server re-sync while the shift runs.
  void _configureTimers() {
    _tick?.cancel();
    _sync?.cancel();
    final today = _store.today.value;
    if (today != null && today.onShift) {
      _tick = Timer.periodic(const Duration(seconds: 1), (_) {
        if (mounted) setState(() => _now = DateTime.now());
      });
      _sync = Timer.periodic(const Duration(minutes: 1), (_) => _loadStatus());
    }
  }

  Future<void> _loadSummary() async {
    if (_id == null) return;
    try {
      final now = DateTime.now();
      final dio = await authorizedDio();
      final res = await dio.get(
        '${ApiConfig.attendanceBase}daily-attendance/summary/',
        queryParameters: {'emp_id': _id, 'month': now.month, 'year': now.year},
      );
      final data = res.data;
      if (data is Map && data['status'] == 'success' && mounted) {
        int n(dynamic v) => v is num ? v.toInt() : int.tryParse('$v') ?? 0;
        setState(() {
          _presentDays = n(data['present_days']);
          _leaveDays = n(data['leave_days']);
          _permDays = n(data['permission_days']);
        });
      }
    } catch (_) {
      // Counts stay as they were; the records card carries the error state.
    }
  }

  Future<void> _loadRecords() async {
    if (_id == null) return;
    setState(() {
      _recordsLoading = true;
      _recordsError = null;
    });
    try {
      final now = DateTime.now();
      final dio = await authorizedDio();
      final res = await dio.get(
        '${ApiConfig.attendanceBase}daily-attendance/',
        queryParameters: {'emp_id': _id, 'month': now.month, 'year': now.year},
      );
      final data = res.data;
      if (data is Map &&
          data['status'] == 'success' &&
          data['records'] is List) {
        _records = (data['records'] as List)
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
      }
    } catch (e) {
      _recordsError =
          friendlyError(e, fallback: 'Could not load this month\'s records.');
    }
    if (mounted) setState(() => _recordsLoading = false);
  }

  Future<void> _fetchLocation() async {
    try {
      if (!await Geolocator.isLocationServiceEnabled()) return;
      var perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) {
        perm = await Geolocator.requestPermission();
      }
      if (perm == LocationPermission.denied ||
          perm == LocationPermission.deniedForever) {
        return;
      }
      final pos = await Geolocator.getCurrentPosition(
        desiredAccuracy: LocationAccuracy.high,
      );
      if (mounted) {
        setState(() => _location =
            '${pos.latitude.toStringAsFixed(5)}, ${pos.longitude.toStringAsFixed(5)}');
      }
    } catch (_) {}
  }

  Future<void> _punch() async {
    final id = _id;
    if (id == null) {
      AppFlash.info(context, 'Employee ID is missing.');
      return;
    }
    final today = _store.today.value;
    if (today != null && today.onShift) {
      final ok = await SConfirmDialog.show(
        context,
        title: 'Punch out now?',
        message: 'This ends your shift for today.',
        confirmLabel: 'Punch out',
      );
      if (!ok || !mounted) return;
    }
    try {
      await Navigator.of(context).push<bool>(
        MaterialPageRoute(
          builder: (_) => CameraScreen(
            employeeName: widget.name,
            employeeId: id,
            isTripAttendance: false,
          ),
        ),
      );
      await _loadAll();
    } catch (e) {
      if (mounted) AppFlash.error(context, 'Unable to open the camera.');
    }
  }

  Future<void> _registerFace() async {
    final id = _id;
    if (id == null) {
      AppFlash.info(context, 'Employee ID is missing.');
      return;
    }
    final updating = _store.profile.value?.hasRegisteredFace == true;
    if (updating) {
      final confirmed = await SConfirmDialog.show(
        context,
        title: 'Update attendance face?',
        message:
            'Your new photo will replace the face used for future punches. Attendance history is kept.',
        confirmLabel: 'Continue',
      );
      if (!confirmed || !mounted) return;
    }
    final registered = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => SupervisorFaceRegisterScreen(
          employeeName: widget.name,
          employeeId: id,
          replaceExisting: updating,
        ),
      ),
    );
    if (registered == true && mounted) {
      await _store.loadProfile(id, refresh: true);
      if (mounted) {
        if (_store.profile.value?.hasRegisteredFace == true) {
          AppFlash.success(
              context,
              updating
                  ? 'Attendance face updated.'
                  : 'Face registered — you can now punch in.');
        } else {
          AppFlash.info(context,
              'Photo saved. Pull down to refresh your registration status.');
        }
      }
    }
  }

  void _openHistory() {
    final id = _id;
    if (id == null) {
      AppFlash.info(context, 'Employee ID is missing.');
      return;
    }
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => AttendanceHistory(empId: id)),
    );
  }

  Future<void> _confirmLogout() async {
    final ok = await SConfirmDialog.show(
      context,
      title: 'Log out?',
      message:
          'You will need to sign in again to see your trips and decisions.',
      confirmLabel: 'Log out',
      destructive: true,
    );
    if (ok && mounted) {
      _store.clear();
      widget.onLogout();
    }
  }

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: SupervisorTheme.background,
      child: RefreshIndicator(
        color: SupervisorTheme.accent,
        onRefresh: () async {
          await _store.loadProfile(_id, refresh: true);
          if (widget.attendanceAllowed) await _loadAll();
        },
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: EdgeInsets.fromLTRB(
              16, 12, 16, supervisorScrollBottomInset(context)),
          children: [
            ValueListenableBuilder<SupervisorProfile?>(
              valueListenable: _store.profile,
              builder: (context, profile, _) =>
                  _ProfileHeader(name: widget.name, profile: profile),
            ),
            const SizedBox(height: 20),
            if (widget.attendanceAllowed) ...[
              SSectionHeader(
                title: 'My attendance',
                subtitle: DateFormat('EEEE, d MMMM').format(DateTime.now()),
              ),
              ValueListenableBuilder<SupervisorTodayAttendance?>(
                valueListenable: _store.today,
                builder: (context, today, _) =>
                    ValueListenableBuilder<SupervisorProfile?>(
                  valueListenable: _store.profile,
                  builder: (context, profile, _) => _AttendanceCard(
                    today: today,
                    now: _now,
                    loading: _statusLoading,
                    error: _statusError,
                    needsFace: profile != null && !profile.hasRegisteredFace,
                    location: _location,
                    onPunch: _punch,
                    onRegister: _registerFace,
                    onRetry: _loadStatus,
                  ),
                ),
              ),
              const SizedBox(height: 20),
              SSectionHeader(
                title: 'This month',
                actionLabel: 'Full history',
                onAction: _openHistory,
              ),
              SStatRow(children: [
                SStatTile(
                  value: '$_presentDays',
                  label: 'Present',
                  color: SupervisorTheme.success,
                ),
                SStatTile(
                  value: '$_leaveDays',
                  label: 'Leave',
                  color: SupervisorTheme.warning,
                ),
                SStatTile(
                  value: '$_permDays',
                  label: 'Permission',
                  color: SupervisorTheme.info,
                ),
              ]),
              const SizedBox(height: 10),
              _RecordsCard(
                records: _records,
                loading: _recordsLoading,
                error: _recordsError,
                onRetry: _loadRecords,
              ),
              const SizedBox(height: 20),
            ],
            const SSectionHeader(title: 'Profile'),
            ValueListenableBuilder<SupervisorProfile?>(
              valueListenable: _store.profile,
              builder: (context, p, _) => SCard(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                child: Column(
                  children: [
                    SKeyValueRow(
                        icon: Icons.badge_outlined,
                        label: 'Employee ID',
                        value: p?.empId ?? _id ?? ''),
                    SKeyValueRow(
                        icon: Icons.apartment_rounded,
                        label: 'Company',
                        value: p?.companyName ?? ''),
                    SKeyValueRow(
                        icon: Icons.work_outline_rounded,
                        label: 'Project',
                        value: p?.projectName ?? ''),
                    SKeyValueRow(
                        icon: Icons.verified_user_outlined,
                        label: 'Designation',
                        value: p?.designation ?? 'Supervisor'),
                    SKeyValueRow(
                        icon: Icons.account_tree_outlined,
                        label: 'Department',
                        value: p?.department ?? ''),
                    SKeyValueRow(
                        icon: Icons.phone_outlined,
                        label: 'Mobile',
                        value: p?.mobile ?? ''),
                    SKeyValueRow(
                        icon: Icons.mail_outline_rounded,
                        label: 'Email',
                        value: p?.email ?? ''),
                    SKeyValueRow(
                        icon: Icons.event_outlined,
                        label: 'Joined on',
                        value: _formatDate(p?.joinedOn)),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 20),
            const SSectionHeader(title: 'Area'),
            BlocBuilder<SupervisorBloc, SupervisorState>(
              builder: (context, state) => SCard(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                child: Column(
                  children: [
                    SKeyValueRow(
                      icon: Icons.map_outlined,
                      label: 'Area scope',
                      value: state.scopeLabel.isNotEmpty
                          ? state.scopeLabel
                          : 'Not assigned',
                    ),
                    if (state.scope.zoneIds.isNotEmpty)
                      SKeyValueRow(
                        icon: Icons.layers_outlined,
                        label: 'Zone IDs',
                        value: state.scope.zoneIds.join(', '),
                      ),
                    SKeyValueRow(
                      icon: Icons.route_rounded,
                      label: 'Trips today',
                      value: '${state.kpis.total}',
                    ),
                    SKeyValueRow(
                      icon: Icons.local_shipping_outlined,
                      label: 'In progress',
                      value: '${state.kpis.inProgress}',
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 24),
            SSecondaryButton(
              label: 'Log out',
              icon: Icons.logout_rounded,
              color: SupervisorTheme.danger,
              expand: true,
              onPressed: _confirmLogout,
            ),
          ],
        ),
      ),
    );
  }

  static String _formatDate(String? raw) {
    final d = DateTime.tryParse(raw ?? '');
    if (d == null) return raw ?? '';
    return DateFormat('d MMM yyyy').format(d);
  }
}

class _ProfileHeader extends StatelessWidget {
  const _ProfileHeader({required this.name, required this.profile});

  final String name;
  final SupervisorProfile? profile;

  @override
  Widget build(BuildContext context) {
    final designation = profile?.designation ?? 'Supervisor';
    final id = profile?.empId;
    return SCard(
      child: Row(
        children: [
          SAvatar(name: name, photoUrl: profile?.photoUrl, size: 64),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(name, style: SupervisorText.title),
                const SizedBox(height: 4),
                Text(
                  id == null ? designation : '$designation · $id',
                  style: SupervisorText.caption.copyWith(fontSize: 14),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _AttendanceCard extends StatelessWidget {
  const _AttendanceCard({
    required this.today,
    required this.now,
    required this.loading,
    required this.error,
    required this.needsFace,
    required this.location,
    required this.onPunch,
    required this.onRegister,
    required this.onRetry,
  });

  final SupervisorTodayAttendance? today;
  final DateTime now;
  final bool loading;
  final String? error;
  final bool needsFace;
  final String? location;
  final VoidCallback onPunch;
  final VoidCallback onRegister;
  final VoidCallback onRetry;

  static String _fmt(Duration d) => '${d.inHours.toString().padLeft(2, '0')}:'
      '${(d.inMinutes % 60).toString().padLeft(2, '0')}:'
      '${(d.inSeconds % 60).toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    final t = today;
    final done = t?.checkedOut ?? false;
    final onShift = t?.onShift ?? false;
    final (statusLabel, tone) = loading && t == null
        ? ('Syncing…', SupervisorTone.neutral)
        : done
            ? ('Day complete', SupervisorTone.done)
            : onShift
                ? ('On shift', SupervisorTone.running)
                : ('Not checked in', SupervisorTone.waiting);
    final worked = t?.workedAt(now) ?? Duration.zero;

    return SCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              SPill(
                  label: statusLabel,
                  color: tone.color,
                  soft: tone.soft,
                  dot: true),
              const Spacer(),
              if (loading)
                const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(
                      strokeWidth: 2, color: SupervisorTheme.accent),
                ),
            ],
          ),
          const SizedBox(height: 14),
          Text(_fmt(worked), style: SupervisorText.display),
          const SizedBox(height: 2),
          const Text('Worked today', style: SupervisorText.caption),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: _TimeCell(
                  label: 'Check in',
                  value: t?.checkInTime ?? '--:--',
                  color: SupervisorTheme.success,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _TimeCell(
                  label: 'Check out',
                  value: t?.checkOutTime ?? '--:--',
                  color: SupervisorTheme.warning,
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          if (needsFace) ...[
            SBanner(
              title: 'Register your face first',
              message:
                  'Punching uses face recognition. It takes a few seconds.',
              tone: SupervisorTone.running,
              icon: Icons.face_retouching_natural_rounded,
              actionLabel: 'Register',
              onAction: onRegister,
            ),
            const SizedBox(height: 12),
          ],
          SPrimaryButton(
            label: done
                ? 'Day complete'
                : onShift
                    ? 'Punch out'
                    : 'Punch in',
            icon: done ? Icons.check_circle_rounded : Icons.fingerprint_rounded,
            color: onShift ? SupervisorTheme.warning : SupervisorTheme.accent,
            height: 64,
            expand: true,
            onPressed: done ? null : (needsFace ? onRegister : onPunch),
          ),
          if (!needsFace)
            TextButton.icon(
              onPressed: onRegister,
              icon: const Icon(Icons.face_retouching_natural_rounded),
              label: const Text('Update face'),
            ),
          if (location != null) ...[
            const SizedBox(height: 10),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Icon(Icons.my_location_rounded,
                    size: 15, color: SupervisorTheme.faintText),
                const SizedBox(width: 6),
                Text(location!, style: SupervisorText.caption),
              ],
            ),
          ],
          if (error != null) ...[
            const SizedBox(height: 12),
            SBanner(
              message: error!,
              tone: SupervisorTone.problem,
              actionLabel: 'Retry',
              onAction: onRetry,
            ),
          ],
        ],
      ),
    );
  }
}

class _TimeCell extends StatelessWidget {
  const _TimeCell({
    required this.label,
    required this.value,
    required this.color,
  });

  final String label;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: const BoxDecoration(
        color: SupervisorTheme.surfaceMuted,
        borderRadius: SupervisorTheme.controlRadius,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: SupervisorText.caption),
          const SizedBox(height: 2),
          Text(
            value,
            style: SupervisorText.heading.copyWith(
                color: value == '--:--' ? SupervisorTheme.faintText : color),
          ),
        ],
      ),
    );
  }
}

class _RecordsCard extends StatelessWidget {
  const _RecordsCard({
    required this.records,
    required this.loading,
    required this.error,
    required this.onRetry,
  });

  final List<Map<String, dynamic>> records;
  final bool loading;
  final String? error;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    if (loading && records.isEmpty) {
      return const SCard(child: SLoading(padding: EdgeInsets.all(12)));
    }
    if (error != null && records.isEmpty) {
      return SBanner(
        message: error!,
        tone: SupervisorTone.problem,
        actionLabel: 'Retry',
        onAction: onRetry,
      );
    }
    if (records.isEmpty) {
      return const SCard(
        child: Text('No attendance records yet this month.',
            style: SupervisorText.caption),
      );
    }
    final shown = records.take(12).toList();
    return SCard(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      child: Column(
        children: [
          for (var i = 0; i < shown.length; i++) ...[
            if (i > 0)
              const Divider(height: 1, color: SupervisorTheme.hairline),
            _RecordRow(record: shown[i]),
          ],
        ],
      ),
    );
  }
}

class _RecordRow extends StatelessWidget {
  const _RecordRow({required this.record});

  final Map<String, dynamic> record;

  @override
  Widget build(BuildContext context) {
    final rawDate = (record['date'] ?? '').toString();
    final d = DateTime.tryParse(rawDate);
    final date = d == null ? rawDate : DateFormat('EEE, d MMM').format(d);
    final inTime = (record['in_time'] ?? '--').toString();
    final outTime = (record['out_time'] ?? '--').toString();
    final status = (record['day_status'] ?? '').toString();
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 56),
      child: Row(
        children: [
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(date, style: SupervisorText.label),
                const SizedBox(height: 2),
                Text('In $inTime  ·  Out $outTime',
                    style: SupervisorText.caption),
              ],
            ),
          ),
          if (status.trim().isNotEmpty) SStatusPill(status),
        ],
      ),
    );
  }
}
