/// Sequencing rules for a crew holding more than one trip in a day.
///
/// A vehicle and its crew run one trip at a time, in scheduled order. The
/// backend enforces this on Start (`collection_blocking_assignment`, 409
/// TRIP_BLOCKED): a trip already In Progress blocks every other trip, and
/// otherwise the earliest trip not yet ended blocks the later ones — even when
/// all its stops are resolved, until the driver presses End Trip. This is the
/// UI half of that one rule, so the two can never disagree.
///
/// Collection type no longer matters: one trip can hold bins, households and
/// bulk generators together.
library;

import 'package:iwms_private_app/data/models/operator_trip_models.dart';

/// The trip that must be finished before a locked trip opens.
class TripBlocker {
  const TripBlocker({required this.blockedBy, required this.position});

  /// The running or earlier trip still holding this one closed.
  final OperatorTripToday blockedBy;

  /// 1-based position of the locked trip in today's run order, for copy like
  /// "Trip 2 of 2".
  final int position;

  String get message {
    final time = blockedBy.scheduledTimeLabel;
    if (time.isEmpty) {
      return 'End your current trip to unlock this one.';
    }
    return 'End your $time trip to unlock this one.';
  }
}

/// Map of assignment id → blocker, for every trip in [trips] that is locked.
/// Trips absent from the map are open for work.
///
/// [trips] is expected in run order (the backend serves them sorted by
/// scheduled time); ordering is by position in the list, so callers must not
/// re-sort into e.g. alphabetical order first.
Map<String, TripBlocker> tripBlockers(List<OperatorTripToday> trips) {
  final blockers = <String, TripBlocker>{};

  // The live trip: the one already running, else the earliest not yet ended.
  OperatorTripToday? liveTrip;
  for (final trip in trips) {
    if (!trip.isClosed && trip.isStarted) {
      liveTrip = trip;
      break;
    }
  }
  liveTrip ??= trips.where((trip) => !trip.isClosed).firstOrNull;
  if (liveTrip == null) return blockers;

  // Every other open trip waits for it — trip 3 says "end your 06:30 trip",
  // not "end your 15:00 trip", which the driver cannot act on yet either.
  for (var i = 0; i < trips.length; i++) {
    final trip = trips[i];
    if (trip.isClosed || identical(trip, liveTrip)) continue;
    if (trip.assignmentUniqueId == liveTrip.assignmentUniqueId) continue;
    blockers[trip.assignmentUniqueId] = TripBlocker(
      blockedBy: liveTrip,
      position: i + 1,
    );
  }

  return blockers;
}

/// True when [trip] cannot be worked yet.
bool isTripLocked(List<OperatorTripToday> trips, OperatorTripToday? trip) {
  if (trip == null) return false;
  return tripBlockers(trips).containsKey(trip.assignmentUniqueId);
}

/// The first trip in [trips] the driver can actually work on — the earliest
/// unlocked, unfinished one, falling back to the first unlocked trip and then
/// to the first trip. Used to pick which card the carousel opens on.
OperatorTripToday? firstWorkableTrip(List<OperatorTripToday> trips) {
  if (trips.isEmpty) return null;
  final blockers = tripBlockers(trips);
  for (final trip in trips) {
    if (blockers.containsKey(trip.assignmentUniqueId)) continue;
    if (!trip.isFinished) return trip;
  }
  for (final trip in trips) {
    if (!blockers.containsKey(trip.assignmentUniqueId)) return trip;
  }
  return trips.first;
}
