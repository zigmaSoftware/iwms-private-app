/// Keeps BLE scan starts below Android's short-window scan limit.
/// The Android stack may throttle earlier, so callers can also record a
/// throttle response and wait before trying again.
class BleScanPacer {
  final List<DateTime> _starts = [];
  DateTime? _retryAt;

  Duration delayUntilNext(DateTime now) {
    _starts.removeWhere(
        (start) => now.difference(start) >= const Duration(seconds: 30));
    var until = _retryAt;
    if (_starts.length >= 4) {
      final windowEnd = _starts.first.add(const Duration(seconds: 31));
      if (until == null || windowEnd.isAfter(until)) until = windowEnd;
    }
    if (until == null || !until.isAfter(now)) return Duration.zero;
    return until.difference(now);
  }

  void recordStart(DateTime now) => _starts.add(now);

  void recordThrottle(DateTime now) {
    _retryAt = now.add(const Duration(seconds: 35));
  }
}
