import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:http/http.dart' as http;
import 'package:iwms_private_app/core/di.dart';
import 'package:iwms_private_app/data/repositories/auth_repository.dart';

import 'pending_record.dart';
import 'pending_record_dao.dart';
import 'pending_finalize_record.dart';
import 'pending_finalize_dao.dart';

class OfflineSyncService {
  static bool _syncInProgress = false;
  final PendingRecordDao recordDao;
  final PendingFinalizeDao finalizeDao;
  final String baseUrl;

  StreamSubscription<dynamic>? _connSub;

  OfflineSyncService({
    required this.recordDao,
    required this.finalizeDao,
    required this.baseUrl,
  });

  void start() {
    _connSub = Connectivity().onConnectivityChanged.listen((_) async {
      if (await hasInternet()) {
        await syncAll();
      }
    });
  }

  Future<void> dispose() async {
    await _connSub?.cancel();
  }

  Future<bool> hasInternet() async {
    try {
      final socket = await Socket.connect("8.8.8.8", 53,
          timeout: const Duration(seconds: 2));
      socket.destroy();
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<Map<String, String>> _authHeaders() async {
    try {
      final user = await getIt<AuthRepository>().getAuthenticatedUser();
      final token = user?.authToken?.trim();
      if (token != null && token.isNotEmpty) {
        return {'Authorization': 'Bearer $token'};
      }
    } catch (_) {}
    return const {};
  }

  // -------------------------------------------------------------
  // MASTER SYNC HANDLER
  // -------------------------------------------------------------
  Future<void> syncAll({bool onlyScoped = false, String? ownerId}) async {
    if (_syncInProgress) return;
    _syncInProgress = true;
    try {
      final currentOwnerId = ownerId ??
          (await getIt<AuthRepository>().getAuthenticatedUser())?.emp_id;
      // ---- Step 1: Sync ALL sub-records first ----
      final subs = await recordDao.getAll();
      for (final r in subs) {
        if (r.ownerId != null && r.ownerId != currentOwnerId) continue;
        if (onlyScoped && (r.ownerId == null || r.ownerId != currentOwnerId)) {
          continue;
        }
        if (onlyScoped && (r.assignmentId == null || r.assignmentId!.isEmpty)) {
          continue;
        }
        bool ok;
        try {
          ok = await _syncSubRecord(r);
        } catch (_) {
          ok = false;
        }

        if (ok && r.id != null) {
          await recordDao.deleteById(r.id!);
          if (r.imagePath.contains('/pending_household_photos/')) {
            try {
              await File(r.imagePath).delete();
            } on FileSystemException {
              // The server receipt is authoritative if local cleanup fails.
            }
          }
        }
      }

      // ---- Step 2: After subs are synced, sync finalize ----
      final finals = await finalizeDao.getAll();
      for (final f in finals) {
        if (f.ownerId != null && f.ownerId != currentOwnerId) continue;
        if (onlyScoped && (f.ownerId == null || f.ownerId != currentOwnerId)) {
          continue;
        }
        if (onlyScoped && (f.assignmentId == null || f.assignmentId!.isEmpty)) {
          continue;
        }
        // A finalize receipt must include every waste type for this visit.
        // Keep it pending if any sub-record still needs to reach the server.
        final remainingSubs = await recordDao.getAll();
        if (remainingSubs.any((r) => r.screenId == f.screenId)) continue;
        bool ok;
        try {
          ok = await _syncFinalize(f);
        } catch (_) {
          ok = false;
        }

        if (ok && f.id != null) {
          await finalizeDao.deleteById(f.id!);
        }
      }
    } finally {
      _syncInProgress = false;
    }
  }

  // -------------------------------------------------------------
  // SYNC SUB-RECORD (INSERT / UPDATE)
  // -------------------------------------------------------------
  Future<bool> _syncSubRecord(PendingRecord r) async {
    final isUpdate = r.isUpdate == true;
    final hasBackendUID = r.uniqueId.startsWith("wcs");

    // If backend UID exists → always UPDATE
    final endpoint =
        isUpdate && hasBackendUID ? "/update-waste-sub/" : "/insert-waste-sub/";

    final url = Uri.parse("$baseUrl$endpoint");

    final req = http.MultipartRequest("POST", url)
      ..headers.addAll(await _authHeaders())
      ..fields["screen_unique_id"] = r.screenId
      ..fields["customer_id"] = r.customerId
      ..fields["assignment_id"] = r.assignmentId ?? ''
      ..fields["waste_type"] = r.wasteTypeId
      ..fields["weight"] = r.weight;

    if (r.latitude != null) req.fields["latitude"] = r.latitude.toString();
    if (r.longitude != null) req.fields["longitude"] = r.longitude.toString();

    // *********** For UPDATE ONLY ***********
    if (hasBackendUID) {
      req.fields["unique_id"] = r.uniqueId;
    }

    req.files.add(
      await http.MultipartFile.fromPath("image", r.imagePath),
    );

    http.StreamedResponse resp;
    try {
      resp = await req.send();
    } on SocketException catch (_) {
      return false;
    } on HttpException catch (_) {
      return false;
    } on http.ClientException catch (_) {
      return false;
    }

    final body = await http.Response.fromStream(resp);

    try {
      final data = json.decode(body.body);

      if (data["status"] != "success") return false;

      // ****************************
      // BACKEND RETURNED NEW UNIQUE_ID
      // ****************************
      final backendUID = data["unique_id"]?.toString();

      if (backendUID != null) {
        final updated = r.copyWith(
          uniqueId: backendUID,
          isUpdate: true,
        );

        // overwrite offline record so future sync uses backend UID
        await recordDao.update(updated);
      }

      return true;
    } catch (_) {
      return false;
    }
  }

  // -------------------------------------------------------------
  // SYNC FINALIZE
  // -------------------------------------------------------------
  Future<bool> _syncFinalize(PendingFinalizeRecord r) async {
    final url = Uri.parse("$baseUrl/finalize-waste/");

    final req = http.MultipartRequest("POST", url)
      ..headers.addAll(await _authHeaders())
      ..fields["screen_unique_id"] = r.screenId
      ..fields["customer_id"] = r.customerId
      ..fields["assignment_id"] = r.assignmentId ?? ''
      ..fields["entry_type"] = r.entryType
      ..fields["total_waste_collected"] = r.totalWeight.toString();

    http.StreamedResponse resp;
    try {
      resp = await req.send();
    } on SocketException catch (_) {
      return false;
    } on HttpException catch (_) {
      return false;
    } on http.ClientException catch (_) {
      return false;
    }

    final body = await http.Response.fromStream(resp);

    try {
      final data = json.decode(body.body);
      return data["status"] == "success";
    } catch (_) {
      return false;
    }
  }
}
