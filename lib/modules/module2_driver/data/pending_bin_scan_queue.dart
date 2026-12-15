import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:iwms_private_app/data/repositories/operator_trip_repository.dart';

/// Durable, account-scoped bin submissions. Photos are copied out of the
/// camera cache before a visit is queued, then deleted only after a receipt.
class PendingBinScanQueue {
  PendingBinScanQueue({Future<Directory> Function()? storageDirectory})
      : _storageDirectory =
            storageDirectory ?? getApplicationDocumentsDirectory;
  static final instance = PendingBinScanQueue();
  static const _key = 'pending_bin_scans_v1';
  final Future<Directory> Function() _storageDirectory;
  bool _syncing = false;
  Future<void> _storageTail = Future<void>.value();

  Future<void> _mutate(void Function(List<Map<String, dynamic>>) update) async {
    final previous = _storageTail;
    final released = Completer<void>();
    _storageTail = released.future;
    await previous;
    try {
      final rows = await _read();
      update(rows);
      await _write(rows);
    } finally {
      released.complete();
    }
  }

  Future<void> _removeFile(String? path) async {
    if (path == null) return;
    try {
      await File(path).delete();
    } on FileSystemException {
      // The server receipt is authoritative even if cleanup fails.
    }
  }

  Future<List<Map<String, dynamic>>> _read() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_key);
    if (raw == null) return [];
    try {
      return (jsonDecode(raw) as List)
          .whereType<Map>()
          .map((row) => Map<String, dynamic>.from(row))
          .toList();
    } catch (error) {
      throw FormatException(
          'Pending bin submissions could not be read: $error');
    }
  }

  Future<void> _write(List<Map<String, dynamic>> rows) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_key, jsonEncode(rows));
  }

  Future<int> countFor(String ownerId) async =>
      (await _read()).where((row) => row['owner_id'] == ownerId).length;

  Future<void> save({
    required String ownerId,
    required String submissionId,
    required String binQr,
    required String action,
    double? weightKg,
    double? latitude,
    double? longitude,
    String? notes,
    String? statusReason,
    File? beforePhoto,
    File? afterPhoto,
  }) async {
    final rows = await _read();
    if (rows.any((row) => row['submission_id'] == submissionId)) return;
    final directory =
        Directory('${(await _storageDirectory()).path}/pending_bin_scans');
    await directory.create(recursive: true);
    String? beforePath;
    String? afterPath;
    try {
      if (beforePhoto != null) {
        beforePath = '${directory.path}/$submissionId-before.jpg';
        await beforePhoto.copy(beforePath);
      }
      if (afterPhoto != null) {
        afterPath = '${directory.path}/$submissionId-after.jpg';
        await afterPhoto.copy(afterPath);
      }
      final entry = {
        'owner_id': ownerId,
        'submission_id': submissionId,
        'bin_qr': binQr,
        'action': action,
        'weight_kg': weightKg,
        'latitude': latitude,
        'longitude': longitude,
        'notes': notes,
        'status_reason': statusReason,
        'before_path': beforePath,
        'after_path': afterPath,
      };
      await _mutate((current) {
        if (!current.any((row) => row['submission_id'] == submissionId)) {
          current.add(entry);
        }
      });
    } catch (_) {
      await _removeFile(beforePath);
      await _removeFile(afterPath);
      rethrow;
    }
  }

  /// A receipt from the server (including an idempotent retry receipt) is
  /// the only reason to remove a submission from the device.
  Future<int> syncFor(String ownerId, OperatorTripRepository repository) async {
    if (_syncing) return 0;
    _syncing = true;
    var confirmed = 0;
    try {
      final rows = await _read();
      for (final row in rows) {
        if (row['owner_id'] != ownerId) continue;
        final beforePath = row['before_path']?.toString();
        final afterPath = row['after_path']?.toString();
        try {
          await repository.scanBin(
            binQr: row['bin_qr'].toString(),
            clientSubmissionId: row['submission_id'].toString(),
            proofVersion: row['action'] == 'collect' ? '2' : null,
            action: row['action'].toString(),
            weightKg: (row['weight_kg'] as num?)?.toDouble(),
            latitude: (row['latitude'] as num?)?.toDouble(),
            longitude: (row['longitude'] as num?)?.toDouble(),
            notes: row['notes']?.toString(),
            statusReason: row['status_reason']?.toString(),
            evidenceImage: beforePath == null ? null : File(beforePath),
            afterImage: afterPath == null ? null : File(afterPath),
          );
          await _mutate((current) => current.removeWhere(
              (item) => item['submission_id'] == row['submission_id']));
          confirmed++;
          await _removeFile(beforePath);
          await _removeFile(afterPath);
        } catch (_) {
          // Keep evidence and the original submission ID for the next retry.
        }
      }
    } finally {
      _syncing = false;
    }
    return confirmed;
  }
}
