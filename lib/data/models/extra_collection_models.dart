import 'package:iwms_private_app/data/repositories/api_error_text.dart';

/// A crew's request for more stops once every stop on its trip is done
/// (backend helpDoc 14-extra-collection.md).
/// Statuses: Pending → Assigned / Not Assigned / Expired / Cancelled.
class ExtraCollectionRequest {
  const ExtraCollectionRequest({
    required this.uniqueId,
    required this.assignmentId,
    required this.status,
    this.spareCapacityKg,
    this.note = '',
    this.createdAt,
    this.expiresAt,
    this.reviewedAt,
    this.reviewRemarks = '',
    this.assignedStops = const [],
    this.nextAction,
    this.vehicleNo = '',
    this.tripPlanCode = '',
    this.requestedByName = '',
    this.reviewedByName = '',
    this.latitude,
    this.longitude,
    this.timeRemainingSeconds,
  });

  final String uniqueId;
  final String assignmentId;
  final String status;
  final int? spareCapacityKg;
  final String note;
  final DateTime? createdAt;
  final DateTime? expiresAt;
  final DateTime? reviewedAt;
  final String reviewRemarks;
  final List<Map<String, dynamic>> assignedStops;

  /// wait | collect_assigned_stops | weighment (driver endpoint only).
  final String? nextAction;
  final String vehicleNo;
  final String tripPlanCode;
  final String requestedByName;
  final String reviewedByName;
  final double? latitude;
  final double? longitude;
  final int? timeRemainingSeconds;

  bool get isPending => status == 'Pending';
  bool get isAssigned => status == 'Assigned';
  bool get isNotAssigned => status == 'Not Assigned';
  bool get isExpired => status == 'Expired';
  bool get isCancelled => status == 'Cancelled';

  /// Time left before it expires, from [expiresAt].
  Duration? remaining([DateTime? now]) {
    if (!isPending || expiresAt == null) return null;
    final left = expiresAt!.difference(now ?? DateTime.now());
    return left.isNegative ? Duration.zero : left;
  }

  factory ExtraCollectionRequest.fromJson(Map<String, dynamic> j) {
    final stops = j['assigned_stops'];
    return ExtraCollectionRequest(
      uniqueId: apiString(j['unique_id']),
      assignmentId: apiString(j['assignment_id'] ?? j['assignment_unique_id']),
      status: apiString(j['status']),
      spareCapacityKg: apiDouble(j['spare_capacity_kg'])?.round(),
      note: apiString(j['note']),
      createdAt: apiDate(j['created_at']),
      expiresAt: apiDate(j['expires_at']),
      reviewedAt: apiDate(j['reviewed_at']),
      reviewRemarks: apiString(j['review_remarks']),
      assignedStops: stops is List
          ? stops
              .whereType<Map>()
              .map((m) => Map<String, dynamic>.from(m))
              .toList()
          : const [],
      nextAction: j['next_action']?.toString(),
      vehicleNo: apiString(j['vehicle_no']),
      tripPlanCode: apiString(j['trip_plan_code']),
      requestedByName: apiString(j['requested_by_name']),
      reviewedByName: apiString(j['reviewed_by_name']),
      latitude: apiDouble(j['latitude']),
      longitude: apiDouble(j['longitude']),
      timeRemainingSeconds: apiDouble(j['time_remaining_seconds'])?.round(),
    );
  }
}

/// One stop the supervisor can hand to the requesting crew.
class ExtraCollectionStop {
  const ExtraCollectionStop({
    required this.stopId,
    required this.stopType,
    required this.name,
    this.status = '',
    this.eligible = true,
    this.unavailableReason = '',
    this.collectionPointName = '',
    this.distanceKm,
    this.assignmentId = '',
    this.vehicleNo = '',
    this.tripPlanCode = '',
    this.crew = '',
    this.wasteTypeMatch,
    this.wasteTypeName = '',
  });

  final String stopId;

  /// bin | household (bulk generators come as household with a type).
  final String stopType;
  final String name;
  final String status;
  final bool eligible;
  final String unavailableReason;
  final String collectionPointName;
  final double? distanceKm;
  final String assignmentId;
  final String vehicleNo;
  final String tripPlanCode;
  final String crew;

  /// false: a bin whose waste type the requesting trip does not carry.
  final bool? wasteTypeMatch;
  final String wasteTypeName;

  bool get isBin => stopType.toLowerCase().contains('bin');

  factory ExtraCollectionStop.fromJson(Map<String, dynamic> j) =>
      ExtraCollectionStop(
        stopId: apiString(j['stop_id']),
        stopType: apiString(j['stop_type']),
        name: apiString(j['name']),
        status: apiString(j['status']),
        eligible: j['eligible'] != false && j['waste_type_match'] != false,
        unavailableReason: apiString(j['unavailable_reason']),
        collectionPointName: apiString(j['collection_point_name']),
        distanceKm: apiDouble(j['distance_km']),
        assignmentId: apiString(j['assignment_id']),
        vehicleNo: apiString(j['vehicle_no']),
        tripPlanCode: apiString(j['trip_plan_code']),
        crew: apiString(j['crew']),
        wasteTypeMatch: j['waste_type_match'] is bool
            ? j['waste_type_match'] as bool
            : null,
        wasteTypeName: apiString(j['waste_type_name'] ?? j['waste_type']),
      );
}

class ExtraCollectionNearby {
  const ExtraCollectionNearby({
    required this.stops,
    this.radiusKm,
    this.referenceSource = '',
  });

  final List<ExtraCollectionStop> stops;
  final double? radiusKm;

  /// Where "nearby" was measured from: the request's GPS, the crew's last
  /// collected stop, or empty when unknown (no distances).
  final String referenceSource;

  factory ExtraCollectionNearby.fromJson(Map<String, dynamic> j) {
    final stops = j['stops'];
    return ExtraCollectionNearby(
      stops: stops is List
          ? stops
              .whereType<Map>()
              .map((m) =>
                  ExtraCollectionStop.fromJson(Map<String, dynamic>.from(m)))
              .toList()
          : const [],
      radiusKm: apiDouble(j['radius_km']),
      referenceSource: apiString(j['reference_source']),
    );
  }
}
