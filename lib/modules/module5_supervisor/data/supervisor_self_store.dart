import 'package:flutter/foundation.dart';

import 'package:iwms_private_app/core/api_config.dart';
import 'package:iwms_private_app/core/env.dart';
import 'package:iwms_private_app/core/network/authorized_dio.dart';

/// The signed-in supervisor's own staff profile (`attendance/staff-profile/`).
@immutable
class SupervisorProfile {
  const SupervisorProfile({
    this.empId,
    this.photoUrl,
    this.hasRegisteredFace = false,
    this.companyName,
    this.projectName,
    this.designation,
    this.department,
    this.mobile,
    this.email,
    this.joinedOn,
  });

  final String? empId;
  final String? photoUrl;
  final bool hasRegisteredFace;
  final String? companyName;
  final String? projectName;
  final String? designation;
  final String? department;
  final String? mobile;
  final String? email;
  final String? joinedOn;

  factory SupervisorProfile.fromJson(Map data) {
    String? s(dynamic v) {
      final t = v?.toString().trim() ?? '';
      return t.isEmpty || t == 'null' ? null : t;
    }

    final personal = data['personal'] is Map ? data['personal'] as Map : null;
    // Private staff-profile's legacy photo is the Employee reference face.
    final registered = s(data['attendance_reg_image']) ?? s(data['photo']);
    final photo = registered ?? s(data['photo']);
    return SupervisorProfile(
      empId: s(data['emp_id']),
      photoUrl: photo == null ? null : _mediaUrl(photo),
      hasRegisteredFace: data['has_registered_face'] is bool
          ? data['has_registered_face'] as bool
          : registered != null,
      companyName: s(data['company_name']),
      projectName: s(data['project_name']),
      designation: s(data['designation']),
      department: s(data['department']),
      mobile: s(personal?['contact_mobile']),
      email: s(personal?['contact_email']),
      joinedOn: s(data['doj']),
    );
  }

  /// The API serialises ImageFields to their `.url` ("/media/..."): join to
  /// the origin; a bare relative path needs /media/ added.
  static String _mediaUrl(String path) {
    final clean = path.replaceAll('\\', '/');
    if (clean.startsWith('http')) return clean;
    if (clean.startsWith('/')) return '$kOperatorProfileBaseUrl$clean';
    return '$kOperatorProfileBaseUrl/media/$clean';
  }
}

/// Today's own punch status (`attendance/daily-attendance/today/`).
@immutable
class SupervisorTodayAttendance {
  const SupervisorTodayAttendance({
    required this.checkInTime,
    required this.checkOutTime,
    required this.checkedIn,
    required this.checkedOut,
    this.checkInAt,
    this.checkOutAt,
    this.workedSeconds = 0,
  });

  final String? checkInTime;
  final String? checkOutTime;
  final bool checkedIn;
  final bool checkedOut;
  final DateTime? checkInAt;
  final DateTime? checkOutAt;
  final int workedSeconds;

  bool get onShift => checkedIn && !checkedOut;

  Duration workedAt(DateTime now) {
    final start = checkInAt;
    if (start == null) return Duration(seconds: workedSeconds);
    final end = checkOutAt ?? now;
    return end.isAfter(start) ? end.difference(start) : Duration.zero;
  }

  factory SupervisorTodayAttendance.fromJson(Map data) {
    DateTime? at(dynamic raw) {
      final text = raw?.toString().trim() ?? '';
      if (text.isEmpty || text == 'null') return null;
      return DateTime.tryParse(text)?.toLocal();
    }

    String? time(dynamic raw) {
      final t = raw?.toString().trim() ?? '';
      return t.isEmpty || t == 'null' || t == '--:--' ? null : t;
    }

    return SupervisorTodayAttendance(
      checkInTime: time(data['check_in_time']),
      checkOutTime: time(data['check_out_time']),
      checkedIn: data['checked_in'] == true,
      checkedOut: data['checked_out'] == true,
      checkInAt: at(data['check_in_at']),
      checkOutAt: at(data['check_out_at']),
      workedSeconds: switch (data['worked_seconds']) {
        num v => v.toInt(),
        _ => 0,
      },
    );
  }
}

/// One place that loads and caches the supervisor's own profile and today's
/// punch status, so the top bar (photo + duty chip) and the Me tab share a
/// single request instead of each fetching their own copy.
class SupervisorSelfStore {
  SupervisorSelfStore._();

  static final SupervisorSelfStore instance = SupervisorSelfStore._();

  final ValueNotifier<SupervisorProfile?> profile = ValueNotifier(null);
  final ValueNotifier<SupervisorTodayAttendance?> today = ValueNotifier(null);

  String? _profileFor;
  Future<SupervisorProfile?>? _profileInFlight;
  int _profileVersion = 0;

  /// Cached per [empId]; pass [refresh] after a face registration.
  Future<SupervisorProfile?> loadProfile(String? empId,
      {bool refresh = false}) {
    final id = empId?.trim() ?? '';
    if (id.isEmpty) return Future.value(null);
    if (!refresh && _profileFor == id && profile.value != null) {
      return Future.value(profile.value);
    }
    if (!refresh && _profileFor == id && _profileInFlight != null) {
      return _profileInFlight!;
    }
    if (_profileFor != id) profile.value = null;
    _profileFor = id;
    return _profileInFlight = _fetchProfile(id, ++_profileVersion);
  }

  Future<SupervisorProfile?> _fetchProfile(String id, int version) async {
    try {
      final dio = await authorizedDio();
      final res = await dio.get(
        '${ApiConfig.attendanceBase}staff-profile/',
        queryParameters: {'staff_id_id': id},
      );
      final json = res.data;
      if (json is Map && json['status'] == 'success' && json['data'] is Map) {
        final p = SupervisorProfile.fromJson(json['data'] as Map);
        if (_profileFor == id && version == _profileVersion) profile.value = p;
        return p;
      }
    } catch (_) {
      // Caller shows its own fallback; the top bar just keeps initials.
    } finally {
      if (version == _profileVersion) _profileInFlight = null;
    }
    return profile.value;
  }

  /// Apply the saved server image immediately, even if the follow-up GET fails.
  void acceptRegistration(String empId, String imagePath) {
    if (imagePath.trim().isEmpty) return;
    final previous = _profileFor == empId ? profile.value : null;
    ++_profileVersion;
    _profileInFlight = null;
    _profileFor = empId;
    profile.value = SupervisorProfile(
      empId: previous?.empId,
      photoUrl: SupervisorProfile._mediaUrl(imagePath),
      hasRegisteredFace: true,
      companyName: previous?.companyName,
      projectName: previous?.projectName,
      designation: previous?.designation,
      department: previous?.department,
      mobile: previous?.mobile,
      email: previous?.email,
      joinedOn: previous?.joinedOn,
    );
  }

  /// Throws on network failure so the Me tab can show a retry banner.
  Future<SupervisorTodayAttendance?> loadToday(String? empId) async {
    final id = empId?.trim() ?? '';
    if (id.isEmpty) return null;
    final dio = await authorizedDio();
    final res = await dio.get(
      '${ApiConfig.attendanceBase}daily-attendance/today/',
      queryParameters: {'emp_id': id},
    );
    final data = res.data;
    if (data is Map && data['status'] == 'success') {
      final t = SupervisorTodayAttendance.fromJson(data);
      today.value = t;
      return t;
    }
    return today.value;
  }

  /// Quiet variant for the top bar.
  Future<void> refreshTodayQuietly(String? empId) async {
    try {
      await loadToday(empId);
    } catch (_) {}
  }

  /// Forget everything on logout / user switch.
  void clear() {
    ++_profileVersion;
    _profileInFlight = null;
    _profileFor = null;
    profile.value = null;
    today.value = null;
  }
}
