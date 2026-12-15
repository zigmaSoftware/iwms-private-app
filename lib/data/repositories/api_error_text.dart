import 'package:dio/dio.dart';
import 'package:iwms_private_app/core/network/permission_error.dart';

/// A request failure with the server's own words: `detail`, `message`, or the
/// first DRF field error ("net_weight_kg: Net weight must be more than 0.").
class ApiRequestException implements Exception {
  ApiRequestException(this.message, {this.code, this.statusCode, this.data});

  final String message;
  final String? code;
  final int? statusCode;

  /// The raw response body, for callers that need extra fields (e.g. the
  /// existing request on a 409).
  final Object? data;

  @override
  String toString() => message;

  static ApiRequestException fromDio(DioException e,
      {String fallback = 'Something went wrong. Please try again.'}) {
    final resp = e.response;
    final data = resp?.data;
    if (resp == null) {
      return ApiRequestException(
        'Cannot reach the server. Check your connection and try again.',
        code: 'NETWORK',
      );
    }
    final denied = asPermissionDenied(e);
    if (denied != null) {
      return ApiRequestException(denied.message, statusCode: 403, data: data);
    }
    String? text;
    String? code;
    if (data is Map) {
      code = data['code']?.toString();
      final detail = data['detail'] ?? data['message'] ?? data['error'];
      if (detail is String && detail.trim().isNotEmpty) {
        text = detail.trim();
      } else if (detail is List && detail.isNotEmpty) {
        text = detail.first.toString();
      } else {
        for (final entry in data.entries) {
          final v = entry.value;
          final first = v is List && v.isNotEmpty ? v.first : v;
          if (first is String && first.trim().isNotEmpty) {
            text = first;
            break;
          }
          if (first is Map && first.isNotEmpty) {
            text = first.values.first.toString();
            break;
          }
        }
      }
    } else if (data is List && data.isNotEmpty) {
      text = data.first.toString();
    }
    if (resp.statusCode == 403 && text == null) {
      text = 'You do not have permission for this. Ask your admin.';
    }
    return ApiRequestException(
      text ?? fallback,
      code: code,
      statusCode: resp.statusCode,
      data: data,
    );
  }
}

double? apiDouble(Object? v) {
  if (v == null) return null;
  if (v is num) return v.toDouble();
  return double.tryParse(v.toString());
}

String apiString(Object? v) => v == null ? '' : v.toString().trim();

DateTime? apiDate(Object? v) {
  final s = apiString(v);
  return s.isEmpty ? null : DateTime.tryParse(s)?.toLocal();
}
