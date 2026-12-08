import 'dart:io';

import 'package:dio/dio.dart';

import 'package:iwms_private_app/core/api_config.dart';
import 'package:iwms_private_app/core/network/authorized_dio.dart';
import 'package:iwms_private_app/data/models/trip_weighment_models.dart';
import 'package:iwms_private_app/data/repositories/api_error_text.dart';

/// Weighbridge weighments of a trip's secondary bins — same endpoints as the
/// web's Weighbridge Weighment Entry (schedule-operations/trip-weighments/).
class TripWeighmentRepository {
  Future<TripWeighingState> fetchTripState(String tripAssignmentId) async {
    final dio = await authorizedDio();
    try {
      final resp = await dio.get(
        '${ApiConfig.tripWeighments}trip-state/',
        queryParameters: {'trip_assignment_id': tripAssignmentId},
      );
      return TripWeighingState.fromJson(
          Map<String, dynamic>.from(resp.data as Map));
    } on DioException catch (e) {
      throw ApiRequestException.fromDio(e,
          fallback: 'Could not load this trip for weighing.');
    }
  }

  /// Reads the slip photo on the server (OCR) to prefill the form. Saves
  /// nothing; the photo is uploaded again with the entry.
  Future<WeighbridgeSlipReading> readSlip(File image,
      {String? tripAssignmentId}) async {
    final dio = await authorizedDio();
    try {
      final resp = await dio.post(
        '${ApiConfig.tripWeighments}read-slip/',
        data: FormData.fromMap({
          'slip_image': await _imagePart(image),
          if (tripAssignmentId != null) 'trip_assignment_id': tripAssignmentId,
        }),
        options: Options(receiveTimeout: const Duration(seconds: 60)),
      );
      return WeighbridgeSlipReading.fromJson(
          Map<String, dynamic>.from(resp.data as Map));
    } on DioException catch (e) {
      throw ApiRequestException.fromDio(e,
          fallback: 'Could not read the slip. Enter the values by hand.');
    }
  }

  Future<TripWeighmentResult> create({
    required String tripAssignmentId,
    required String weighmentType, // INTERMEDIATE | PLANT
    String? weighbridgeName,
    String? ticketNo,
    DateTime? weighedAt,
    double? grossWeightKg,
    double? tareWeightKg,
    double? netWeightKg,
    bool isCumulative = true,
    List<String> tripCollectionPointIds = const [],
    String? remarks,
    File? slipImage,
  }) async {
    final dio = await authorizedDio();
    String kg(double v) => v.toStringAsFixed(2);
    final fields = <MapEntry<String, String>>[
      MapEntry('trip_assignment_id', tripAssignmentId),
      MapEntry('weighment_type', weighmentType),
      if ((weighbridgeName ?? '').trim().isNotEmpty)
        MapEntry('weighbridge_name', weighbridgeName!.trim()),
      if ((ticketNo ?? '').trim().isNotEmpty)
        MapEntry('ticket_no', ticketNo!.trim()),
      if (weighedAt != null)
        MapEntry('weighed_at', weighedAt.toUtc().toIso8601String()),
      if (grossWeightKg != null) MapEntry('gross_weight_kg', kg(grossWeightKg)),
      if (tareWeightKg != null) MapEntry('tare_weight_kg', kg(tareWeightKg)),
      if (netWeightKg != null) MapEntry('net_weight_kg', kg(netWeightKg)),
      MapEntry('is_cumulative', isCumulative ? 'true' : 'false'),
      // DRF's multipart ListField reads repeated keys.
      for (final id in tripCollectionPointIds)
        MapEntry('trip_collection_point_ids', id),
      if ((remarks ?? '').trim().isNotEmpty) MapEntry('remarks', remarks!.trim()),
    ];
    final form = FormData()..fields.addAll(fields);
    if (slipImage != null) {
      form.files.add(MapEntry('slip_image', await _imagePart(slipImage)));
    }
    try {
      final resp = await dio.post(ApiConfig.tripWeighments, data: form);
      return TripWeighmentResult.fromJson(
          Map<String, dynamic>.from(resp.data as Map));
    } on DioException catch (e) {
      throw ApiRequestException.fromDio(e,
          fallback: 'Could not save the weighment.');
    }
  }

  /// The server checks the content type (JPG / PNG / WEBP / HEIC).
  static Future<MultipartFile> _imagePart(File file) {
    final lower = file.path.toLowerCase();
    final subtype = lower.endsWith('.png')
        ? 'png'
        : lower.endsWith('.webp')
            ? 'webp'
            : lower.endsWith('.heic')
                ? 'heic'
                : 'jpeg';
    return MultipartFile.fromFile(
      file.path,
      filename: file.uri.pathSegments.last,
      contentType: DioMediaType('image', subtype),
    );
  }
}
