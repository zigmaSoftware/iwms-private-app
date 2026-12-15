import 'package:dio/dio.dart';

import 'package:iwms_private_app/core/api_config.dart';
import 'package:iwms_private_app/core/network/authorized_dio.dart';
import 'package:iwms_private_app/data/models/extra_collection_models.dart';
import 'package:iwms_private_app/data/repositories/api_error_text.dart';

/// Extra collection: a crew with spare room asks for nearby stops from other
/// crews' trips; the supervisor assigns some or sends them for weighment.
class ExtraCollectionRepository {
  // ---------------------------------------------------------------- driver

  /// The trip's latest request, or null when none was ever raised.
  Future<ExtraCollectionRequest?> fetchForTrip(String assignmentId) async {
    final dio = await authorizedDio();
    try {
      final resp =
          await dio.get(ApiConfig.operatorTripExtraCollection(assignmentId));
      final data = resp.data;
      final raw = data is Map ? data['extra_collection_request'] : null;
      return raw is Map
          ? ExtraCollectionRequest.fromJson(Map<String, dynamic>.from(raw))
          : null;
    } on DioException catch (e) {
      throw ApiRequestException.fromDio(e,
          fallback: 'Could not check the extra collection request.');
    }
  }

  /// Raise a request. A 409 EXTRA_COLLECTION_PENDING returns the existing
  /// pending request instead of failing — the driver is already waiting.
  Future<ExtraCollectionRequest> request(
    String assignmentId, {
    int? spareCapacityKg,
    String? note,
    double? latitude,
    double? longitude,
  }) async {
    final dio = await authorizedDio();
    try {
      final resp = await dio.post(
        ApiConfig.operatorTripExtraCollection(assignmentId),
        data: {
          if (spareCapacityKg != null) 'spare_capacity_kg': spareCapacityKg,
          if (note != null && note.trim().isNotEmpty) 'note': note.trim(),
          if (latitude != null) 'latitude': latitude.toStringAsFixed(6),
          if (longitude != null) 'longitude': longitude.toStringAsFixed(6),
        },
      );
      return ExtraCollectionRequest.fromJson(Map<String, dynamic>.from(
          (resp.data as Map)['extra_collection_request'] as Map));
    } on DioException catch (e) {
      final err = ApiRequestException.fromDio(e,
          fallback: 'Could not send the request. Please try again.');
      final existing = err.data is Map
          ? (err.data as Map)['extra_collection_request']
          : null;
      if (err.code == 'EXTRA_COLLECTION_PENDING' && existing is Map) {
        return ExtraCollectionRequest.fromJson(
            Map<String, dynamic>.from(existing));
      }
      throw err;
    }
  }

  // ------------------------------------------------------------ supervisor

  Future<List<ExtraCollectionRequest>> fetchRequests({
    String? status = 'Pending',
    bool mine = true,
  }) async {
    final dio = await authorizedDio();
    try {
      final resp = await dio.get(
        ApiConfig.extraCollectionRequests,
        queryParameters: {
          if (status != null) 'status': status,
          if (mine) 'mine': 'true',
          'limit': 100,
        },
      );
      final data = resp.data;
      final list = data is Map ? (data['results'] ?? data['data']) : data;
      return list is List
          ? list
              .whereType<Map>()
              .map((m) =>
                  ExtraCollectionRequest.fromJson(Map<String, dynamic>.from(m)))
              .toList()
          : const [];
    } on DioException catch (e) {
      throw ApiRequestException.fromDio(e,
          fallback: 'Could not load extra collection requests.');
    }
  }

  Future<ExtraCollectionRequest> fetchRequest(String id) async {
    final dio = await authorizedDio();
    try {
      final resp = await dio.get('${ApiConfig.extraCollectionRequests}$id/');
      return ExtraCollectionRequest.fromJson(
          Map<String, dynamic>.from(resp.data as Map));
    } on DioException catch (e) {
      throw ApiRequestException.fromDio(e,
          fallback: 'Could not load this request.');
    }
  }

  Future<ExtraCollectionNearby> fetchNearbyStops(String id,
      {double? radiusKm}) async {
    final dio = await authorizedDio();
    try {
      final resp = await dio.get(
        '${ApiConfig.extraCollectionRequests}$id/nearby-stops/',
        queryParameters: {
          if (radiusKm != null) 'radius_km': radiusKm,
        },
      );
      return ExtraCollectionNearby.fromJson(
          Map<String, dynamic>.from(resp.data as Map));
    } on DioException catch (e) {
      throw ApiRequestException.fromDio(e,
          fallback: 'Could not load nearby stops.');
    }
  }

  Future<Map<String, dynamic>> fetchManualStops(
    String id, {
    String area = '',
    String ward = '',
    String search = '',
    int page = 1,
    bool showUnavailable = false,
  }) async {
    final dio = await authorizedDio();
    try {
      final response = await dio.get(
          '${ApiConfig.extraCollectionRequests}$id/manual-stops/',
          queryParameters: {
            'area': area,
            'ward': ward,
            'term': search,
            'page': page,
            'show_unavailable': showUnavailable.toString()
          });
      return Map<String, dynamic>.from(response.data as Map);
    } on DioException catch (e) {
      throw ApiRequestException.fromDio(e,
          fallback: 'Could not load collection points.');
    }
  }

  Future<ExtraCollectionRequest> assign(String id,
      {required List<String> stopIds, String? remarks}) async {
    final dio = await authorizedDio();
    try {
      final resp = await dio.post(
        '${ApiConfig.extraCollectionRequests}$id/assign/',
        data: {
          'stop_ids': stopIds,
          if (remarks != null && remarks.trim().isNotEmpty)
            'remarks': remarks.trim(),
        },
      );
      return ExtraCollectionRequest.fromJson(
          Map<String, dynamic>.from(resp.data as Map));
    } on DioException catch (e) {
      throw ApiRequestException.fromDio(e,
          fallback: 'Could not assign the stops.');
    }
  }

  Future<ExtraCollectionRequest> decline(String id, {String? remarks}) async {
    final dio = await authorizedDio();
    try {
      final resp = await dio.post(
        '${ApiConfig.extraCollectionRequests}$id/decline/',
        data: {
          if (remarks != null && remarks.trim().isNotEmpty)
            'remarks': remarks.trim(),
        },
      );
      return ExtraCollectionRequest.fromJson(
          Map<String, dynamic>.from(resp.data as Map));
    } on DioException catch (e) {
      throw ApiRequestException.fromDio(e,
          fallback: 'Could not send the decision.');
    }
  }
}
