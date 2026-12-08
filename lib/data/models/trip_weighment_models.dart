import 'package:iwms_private_app/data/repositories/api_error_text.dart';

/// A collected secondary bin as the weighment form lists it.
class WeighmentBin {
  const WeighmentBin({
    required this.tripCollectionPointId,
    this.sequence,
    this.collectionPointName = '',
    this.binName = '',
    this.wasteTypeName = '',
    this.collectedAt,
    this.currentWeightKg,
  });

  final String tripCollectionPointId;
  final int? sequence;
  final String collectionPointName;
  final String binName;
  final String wasteTypeName;
  final DateTime? collectedAt;
  final double? currentWeightKg;

  String get label => [collectionPointName, binName]
      .where((v) => v.isNotEmpty)
      .join(' · ');

  factory WeighmentBin.fromJson(Map<String, dynamic> j) => WeighmentBin(
        tripCollectionPointId: apiString(j['trip_collection_point_id']),
        sequence: apiDouble(j['sequence'])?.round(),
        collectionPointName: apiString(j['collection_point_name']),
        binName: apiString(j['bin_name']),
        wasteTypeName: apiString(j['waste_type_name']),
        collectedAt: apiDate(j['collected_at']),
        currentWeightKg: apiDouble(j['current_weight_kg']),
      );
}

/// `trip-weighments/trip-state/`: what the form needs for one trip.
class TripWeighingState {
  const TripWeighingState({
    required this.tripAssignmentId,
    this.tripStatus = '',
    this.vehicleNo = '',
    this.wasteTypes = const [],
    this.tareWeightKg,
    this.tareSource = '',
    this.weighmentCount = 0,
    this.previousNetWeightKg = 0,
    this.previousWeighedAt,
    this.hasPlantWeighment = false,
    this.weighedWeightKg = 0,
    this.pendingBins = const [],
    this.binsWithWeight = const [],
    this.weighedBinCount = 0,
  });

  final String tripAssignmentId;
  final String tripStatus;
  final String vehicleNo;
  final List<String> wasteTypes;
  final double? tareWeightKg;

  /// vehicle | last_weighment | empty.
  final String tareSource;
  final int weighmentCount;
  final double previousNetWeightKg;
  final DateTime? previousWeighedAt;

  /// A plant weighment closes the trip's weighing.
  final bool hasPlantWeighment;
  final double weighedWeightKg;
  final List<WeighmentBin> pendingBins;
  final List<WeighmentBin> binsWithWeight;
  final int weighedBinCount;

  bool get hasPrevious => weighmentCount > 0;

  factory TripWeighingState.fromJson(Map<String, dynamic> j) {
    List<WeighmentBin> bins(Object? raw) => raw is List
        ? raw
            .whereType<Map>()
            .map((m) => WeighmentBin.fromJson(Map<String, dynamic>.from(m)))
            .toList()
        : const [];
    final types = j['waste_types'];
    return TripWeighingState(
      tripAssignmentId: apiString(j['trip_assignment_id']),
      tripStatus: apiString(j['trip_status']),
      vehicleNo: apiString(j['vehicle_no']),
      wasteTypes: types is List ? types.map((e) => e.toString()).toList() : const [],
      tareWeightKg: apiDouble(j['tare_weight_kg']),
      tareSource: apiString(j['tare_source']),
      weighmentCount: apiDouble(j['weighment_count'])?.round() ?? 0,
      previousNetWeightKg: apiDouble(j['previous_net_weight_kg']) ?? 0,
      previousWeighedAt: apiDate(j['previous_weighed_at']),
      hasPlantWeighment: j['has_plant_weighment'] == true,
      weighedWeightKg: apiDouble(j['weighed_weight_kg']) ?? 0,
      pendingBins: bins(j['pending_bins']),
      binsWithWeight: bins(j['bins_with_weight']),
      weighedBinCount: apiDouble(j['weighed_bin_count'])?.round() ?? 0,
    );
  }
}

/// `trip-weighments/read-slip/`: values read off the slip photo (Gemini OCR
/// on the server) to prefill the form, with warnings to show.
class WeighbridgeSlipReading {
  const WeighbridgeSlipReading({
    this.weighbridgeName,
    this.ticketNo,
    this.vehicleNo,
    this.weighedAt,
    this.material,
    this.grossWeightKg,
    this.tareWeightKg,
    this.netWeightKg,
    this.confidence,
    this.notes = '',
    this.warnings = const [],
  });

  final String? weighbridgeName;
  final String? ticketNo;
  final String? vehicleNo;
  final DateTime? weighedAt;
  final String? material;
  final double? grossWeightKg;
  final double? tareWeightKg;
  final double? netWeightKg;
  final double? confidence;
  final String notes;
  final List<String> warnings;

  factory WeighbridgeSlipReading.fromJson(Map<String, dynamic> j) {
    final data = j['data'] is Map
        ? Map<String, dynamic>.from(j['data'] as Map)
        : <String, dynamic>{};
    String? s(String k) {
      final v = apiString(data[k]);
      return v.isEmpty ? null : v;
    }

    final warnings = j['warnings'];
    // "2026-12-08T14:05" has no zone: it is the slip's local time.
    final rawAt = s('weighed_at');
    return WeighbridgeSlipReading(
      weighbridgeName: s('weighbridge_name'),
      ticketNo: s('ticket_no'),
      vehicleNo: s('vehicle_no'),
      weighedAt: rawAt == null ? null : DateTime.tryParse(rawAt),
      material: s('material'),
      grossWeightKg: apiDouble(data['gross_weight_kg']),
      tareWeightKg: apiDouble(data['tare_weight_kg']),
      netWeightKg: apiDouble(data['net_weight_kg']),
      confidence: apiDouble(data['confidence']),
      notes: apiString(data['notes']),
      warnings: warnings is List
          ? warnings.map((e) => e.toString()).toList()
          : const [],
    );
  }
}

/// A saved weighment (the create response), for the success message.
class TripWeighmentResult {
  const TripWeighmentResult({
    required this.uniqueId,
    this.allocatedWeightKg = 0,
    this.binCount = 0,
    this.perBinWeightKg = 0,
  });

  final String uniqueId;
  final double allocatedWeightKg;
  final int binCount;
  final double perBinWeightKg;

  factory TripWeighmentResult.fromJson(Map<String, dynamic> j) =>
      TripWeighmentResult(
        uniqueId: apiString(j['unique_id']),
        allocatedWeightKg: apiDouble(j['allocated_weight_kg']) ?? 0,
        binCount: apiDouble(j['bin_count'])?.round() ?? 0,
        perBinWeightKg: apiDouble(j['per_bin_weight_kg']) ?? 0,
      );
}
