import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:get_it/get_it.dart';

import 'package:iwms_private_app/core/ui/app_flash.dart';
import 'package:iwms_private_app/data/models/operator_trip_models.dart';
import 'package:iwms_private_app/data/repositories/operator_trip_repository.dart';
import 'package:iwms_private_app/modules/module2_driver/presentation/theme/captain_theme.dart';
import 'package:iwms_private_app/modules/module2_driver/presentation/state/trip_sequence.dart';
import 'package:iwms_private_app/modules/module2_driver/presentation/widgets/household_action_sheet.dart';
import 'package:iwms_private_app/modules/module2_driver/presentation/widgets/bin_detail_sheet.dart';
import 'package:iwms_private_app/modules/module2_driver/presentation/widgets/captain_glass.dart';
import 'package:iwms_private_app/modules/module2_driver/presentation/widgets/captain_nav_bar.dart';
import 'package:iwms_private_app/modules/module2_driver/presentation/widgets/trip_completion_nudge.dart';
import 'package:iwms_private_app/modules/module2_driver/presentation/widgets/driver_extra_collection.dart';
import 'package:iwms_private_app/modules/module2_driver/presentation/widgets/trip_lifecycle_control.dart';
import 'package:iwms_private_app/modules/module2_driver/presentation/widgets/waste_breakdown_window.dart';
import 'package:iwms_private_app/shared/widgets/crew_avatar_stack.dart';

/// Captain Home — the "today-first" dashboard of the merged driver app.
///
/// Captain 2 layout, top to bottom:
///   1. trip switcher (only with several trips today)
///   2. trip status card — plate, status, area, progress ring, crew,
///      lock explainer, Start / End control
///   3. next-stop card — Navigate + Collect
///   4. filter tabs (To do / Done / Later / All, + Bins / Houses on a mixed
///      trip) and the stop rows — tap a row to collect
class CaptainHomeTab extends StatefulWidget {
  const CaptainHomeTab({
    super.key,
    required this.trips,
    required this.loading,
    required this.error,
    required this.onRefresh,
    required this.onOpenMap,
    required this.onScan,
    this.onOpenTrips,
    this.driverName,
    this.closedTripCount = 0,
    this.serviceNotices = const [],
  });

  /// The driver's OPEN trips today — closed (Completed / Re-Trip-closed)
  /// assignments are filtered out upstream by `DriverHomePage._tripsForMode`.
  /// When more than one, a trip switcher appears above the status card.
  final List<OperatorTripToday> trips;

  /// How many of today's trips for the current mode are already closed. Only
  /// used to word the empty state: with [trips] empty and this non-zero the
  /// driver has FINISHED their day, which is a very different message from
  /// "nothing has been assigned to you".
  final int closedTripCount;
  final List<OperatorServiceNotice> serviceNotices;
  final bool loading;
  final String? error;
  final Future<void> Function() onRefresh;

  /// Opens the Map tab for a specific trip so the map plots that trip's stops
  /// (bin collection points, or household customer locations).
  final void Function(OperatorTripToday trip) onOpenMap;
  final VoidCallback onScan;

  /// Opens the trips view (current + history). Falls back to the shared
  /// trip-history screen when the host doesn't provide one.
  final VoidCallback? onOpenTrips;
  final String? driverName;

  @override
  State<CaptainHomeTab> createState() => _CaptainHomeTabState();
}

/// Which stops the list shows. Counts come from the server's progress totals,
/// so they stay right even when only the first page of stops is loaded.
enum _StopFilter { todo, done, later, all }

/// On a trip that holds both bins and households: which kind to list.
enum _KindFilter { all, bins, houses }

class _CaptainHomeTabState extends State<CaptainHomeTab> {
  int _selected = 0;
  // The selected trip's stable identity, so a background refresh (the driver's
  // location poll rebuilds this tab periodically) that returns the trips in a
  // different order doesn't silently swap which trip "index 1" points at.
  String? _selectedTripId;

  _StopFilter _filter = _StopFilter.todo;
  _KindFilter _kind = _KindFilter.all;

  // ── Paginated stops ──────────────────────────────────────────────────────
  // The stops lists are nested inside THIS page's own ListView rather than
  // owning a scrollable of their own, so "the driver scrolled near the
  // bottom" has to be detected here and forwarded down — hence the keys.
  final GlobalKey<_StopsTimelineState> _binTimelineKey = GlobalKey();
  final GlobalKey<_HouseholdTimelineState> _householdTimelineKey = GlobalKey();

  /// True only for a genuine scroll delta (a drag, or its momentum) — NOT a
  /// relayout because the list's content grew. A plain controller listener
  /// also fires on content growth, which cascaded through every page before
  /// the driver touched the screen; `ScrollUpdateNotification` specifically
  /// means "the position actually moved".
  bool _onPageScroll(ScrollUpdateNotification notification) {
    final metrics = notification.metrics;
    // Trigger a bit before the true bottom (300px) so the next page is
    // usually already loaded by the time the driver reaches it.
    if (metrics.pixels >= metrics.maxScrollExtent - 300) {
      _binTimelineKey.currentState?.loadMore();
      _householdTimelineKey.currentState?.loadMore();
    }
    return false; // Don't swallow it — RefreshIndicator etc. still need it.
  }

  // ── Trip-completion nudge ────────────────────────────────────────────────
  // Whether each trip (by assignment id) was fully resolved the last time we
  // looked — fires the nudge exactly on the pending>0 -> pending==0
  // transition, not on every rebuild.
  final Map<String, bool> _wasFullyResolved = {};
  // Dismissed ("Not now") trips don't nag again for the SAME resolution.
  final Set<String> _nudgeDismissed = {};
  // The one trip currently eligible for the nudge, or null.
  String? _activeNudgeTripId;

  @override
  void initState() {
    super.initState();
    // A trip that was ALREADY fully resolved when this tab first mounts still
    // genuinely needs ending — don't wait for a NEW resolution to remind them.
    _checkForNewlyResolvedTrip(widget.trips);
  }

  @override
  void didUpdateWidget(covariant CaptainHomeTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    _checkForNewlyResolvedTrip(widget.trips);
    if (widget.trips.isEmpty) return;

    // Re-locate the previously-selected trip by identity in the (possibly
    // reordered) new list, rather than trusting the old raw index.
    final newIndex = _selectedTripId == null
        ? -1
        : widget.trips
            .indexWhere((t) => t.assignmentUniqueId == _selectedTripId);
    _selected =
        newIndex != -1 ? newIndex : _selected.clamp(0, widget.trips.length - 1);
    _selectedTripId = widget.trips[_selected].assignmentUniqueId;
  }

  void _selectTrip(int index) {
    if (index == _selected) return;
    setState(() {
      _selected = index;
      _selectedTripId = widget.trips[index].assignmentUniqueId;
    });
  }

  /// Updates the "was this fully resolved last time we looked" tracker for
  /// every trip on screen, and arms [_activeNudgeTripId] on the
  /// pending>0 -> pending==0 transition.
  void _checkForNewlyResolvedTrip(List<OperatorTripToday> trips) {
    if (_activeNudgeTripId != null &&
        !trips.any((t) => t.assignmentUniqueId == _activeNudgeTripId)) {
      _activeNudgeTripId = null;
    }

    for (final trip in trips) {
      final id = trip.assignmentUniqueId;
      final nowResolved = isFullyResolved(trip) && !trip.isClosed;
      final wasResolved = _wasFullyResolved[id] ?? false;
      _wasFullyResolved[id] = nowResolved;

      if (nowResolved &&
          !wasResolved &&
          !_nudgeDismissed.contains(id) &&
          _activeNudgeTripId == null) {
        _activeNudgeTripId = id;
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return CaptainBackground(
      child: _buildBody(context),
    );
  }

  Widget _buildBody(BuildContext context) {
    // Only the FIRST load (no data yet) blocks on the full-page spinner/error
    // view. Later refreshes (e.g. right after a collection) keep the list
    // mounted so the driver doesn't lose their scroll position.
    if (widget.loading && widget.trips.isEmpty) {
      return Center(
        child: CircularProgressIndicator(color: CaptainTheme.accent),
      );
    }
    if (widget.error != null && widget.trips.isEmpty) {
      return _MessageView(
        icon: Icons.error_outline_rounded,
        iconColor: CaptainTheme.danger,
        title: 'Could not load your trip',
        message: widget.error!,
        actionLabel: 'Retry',
        onAction: widget.onRefresh,
      );
    }
    if (widget.trips.isEmpty) {
      if (widget.serviceNotices.isNotEmpty) {
        final notice = widget.serviceNotices.first;
        return _MessageView(
          icon: Icons.event_busy_outlined,
          iconColor: CaptainTheme.danger,
          title: 'No collection today',
          message:
              '${notice.planCode}: collection is suspended due to ${notice.explanation.toLowerCase()}. You do not need to begin this route.',
          actionLabel: 'Refresh',
          onAction: widget.onRefresh,
        );
      }
      final allDone = widget.closedTripCount > 0;
      return _MessageView(
        imageAsset: 'assets/images/no_assignments.png',
        title: allDone ? 'All trips completed' : 'No trip today',
        message: allDone
            ? 'You have finished every trip assigned to you today. '
                'Completed trips are in Trip History.'
            : 'No trip has been assigned to this vehicle yet. Pull to refresh or check with your supervisor.',
        actionLabel: 'Refresh',
        onAction: widget.onRefresh,
      );
    }

    final trips = widget.trips;
    final selected = _selected.clamp(0, trips.length - 1);
    final t = trips[selected];
    _selectedTripId ??= t.assignmentUniqueId;

    final blockers = tripBlockers(trips);
    final blocker = blockers[t.assignmentUniqueId];
    final locked = blocker != null;
    // Stops are greyed out and untappable until the driver presses Start.
    final notStarted = !locked && !t.isFinished && !t.isStarted;
    final stopsInert = locked || notStarted;

    // The next stop only exists once the trip is running and workable.
    final next = (!stopsInert && !t.isClosed) ? _findNextStop(t) : null;
    final nextId = next?.id;

    final kind = t.isMixed ? _kind : _KindFilter.all;
    final showBins = t.hasBins && kind != _KindFilter.houses;
    final showHouses = t.hasHouseholds && kind != _KindFilter.bins;
    final showSectionTitles = t.isMixed && kind == _KindFilter.all;

    final p = t.progress;
    final todo = p.total - p.resolved;

    final bottomSafeArea = MediaQuery.viewPaddingOf(context).bottom;

    return NotificationListener<ScrollUpdateNotification>(
      onNotification: _onPageScroll,
      child: RefreshIndicator(
        color: CaptainTheme.accent,
        onRefresh: widget.onRefresh,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: EdgeInsets.fromLTRB(
            16,
            8,
            16,
            kCaptainHomeBottomClearance + bottomSafeArea,
          ),
          children: [
            if (trips.length > 1) ...[
              _TripSwitcher(
                trips: trips,
                selected: selected,
                blockers: blockers,
                onSelect: _selectTrip,
              ),
              const SizedBox(height: 12),
            ],
            _TripStatusCard(
              trip: t,
              blocker: blocker,
              onOpenMap: () => widget.onOpenMap(t),
              // isClosed (status == Completed), not isFinished: a fully
              // resolved but not-yet-ended trip must keep its End control.
              control: (!locked && !t.isClosed)
                  ? TripLifecycleControl(
                      trip: t,
                      locked: locked,
                      onChanged: widget.onRefresh,
                    )
                  : null,
            ),
            // Extra collection: offered once every stop is done, then
            // follows the supervisor's answer (helpDoc 14).
            if (!locked && !t.isClosed && t.isStarted)
              ExtraCollectionTripCard(
                key: ValueKey('extra-${t.assignmentUniqueId}'),
                trip: t,
                onChanged: widget.onRefresh,
              ),
            // Shown once, right when this trip's stops all become resolved.
            // "End Trip" here runs the same confirmAndEndTrip flow.
            if (!locked && t.assignmentUniqueId == _activeNudgeTripId) ...[
              const SizedBox(height: 12),
              TripCompletionNudge(
                trip: t,
                onChanged: widget.onRefresh,
                onDismiss: () => setState(() {
                  _nudgeDismissed.add(t.assignmentUniqueId);
                  _activeNudgeTripId = null;
                }),
              ),
            ],
            if (next != null) ...[
              const SizedBox(height: 12),
              _NextStopCard(
                next: next,
                trip: t,
                onNavigate: () => widget.onOpenMap(t),
                onChanged: widget.onRefresh,
              ),
            ],
            const SizedBox(height: 20),
            _Segmented<_StopFilter>(
              selected: _filter,
              onChanged: (f) => setState(() => _filter = f),
              items: [
                _SegmentItem(_StopFilter.todo, 'To do',
                    count: todo < 0 ? 0 : todo,
                    icon: Icons.local_shipping_outlined),
                _SegmentItem(_StopFilter.done, 'Done',
                    count: p.collected,
                    icon: Icons.check_circle_rounded,
                    iconColor: CaptainTheme.accent),
                _SegmentItem(_StopFilter.later, 'Later',
                    count: p.postponed,
                    icon: Icons.schedule_rounded,
                    iconColor: CaptainTheme.warning),
                _SegmentItem(_StopFilter.all, 'All',
                    count: p.total, icon: Icons.apps_rounded),
              ],
            ),
            if (t.isMixed) ...[
              const SizedBox(height: 8),
              _Segmented<_KindFilter>(
                selected: kind,
                compact: true,
                onChanged: (k) => setState(() => _kind = k),
                items: [
                  const _SegmentItem(_KindFilter.all, 'All'),
                  _SegmentItem(_KindFilter.bins, 'Bins',
                      count: p.binTotalOr(0)),
                  _SegmentItem(_KindFilter.houses,
                      p.bulkTotal > 0 ? 'Houses & bulk' : 'Houses',
                      count: p.householdTotalOr(0)),
                ],
              ),
            ],
            const SizedBox(height: 14),
            if (showBins) ...[
              if (showSectionTitles) ...[
                _SectionTitle(
                  title: 'Collection points',
                  trailing: _doneLabel(
                    p.bins?.resolved ?? p.resolved,
                    p.binTotalOr(p.total),
                  ),
                ),
                const SizedBox(height: 8),
              ],
              _StopsTimeline(
                key: _binTimelineKey,
                trip: t,
                filter: _filter,
                nextId: nextId,
                onChanged: widget.onRefresh,
                locked: stopsInert,
              ),
            ],
            if (showBins && showHouses) const SizedBox(height: 16),
            if (showHouses) ...[
              if (showSectionTitles) ...[
                _SectionTitle(
                  title: p.bulkTotal > 0
                      ? 'Households and bulk generators'
                      : 'Households',
                  trailing: _doneLabel(
                    p.households?.resolved ?? p.resolved,
                    p.householdTotalOr(p.total),
                  ),
                ),
                const SizedBox(height: 8),
              ],
              _HouseholdTimeline(
                key: _householdTimelineKey,
                trip: t,
                filter: _filter,
                nextId: nextId,
                onChanged: widget.onRefresh,
                locked: stopsInert,
              ),
            ],
          ],
        ),
      ),
    );
  }

  String _doneLabel(int resolved, int total) => '$resolved/$total done';
}

// Crew avatar widgets moved to lib/shared/widgets/crew_avatar_stack.dart
// (CrewAvatarStack / CrewAvatar) so the supervisor module can reuse them.

Future<void> _showCrewDialog(BuildContext context, OperatorTripCrew crew) {
  return showGeneralDialog<void>(
    context: context,
    barrierLabel: 'Crew',
    barrierDismissible: true,
    barrierColor: Colors.black.withValues(alpha: 0.18),
    transitionDuration: const Duration(milliseconds: 220),
    pageBuilder: (dialogContext, _, __) {
      return _CrewDialog(crew: crew);
    },
    transitionBuilder: (context, animation, secondaryAnimation, child) {
      final curved = CurvedAnimation(
        parent: animation,
        curve: Curves.easeOutCubic,
        reverseCurve: Curves.easeInCubic,
      );
      return FadeTransition(
        opacity: curved,
        child: ScaleTransition(
          scale: Tween<double>(begin: 0.96, end: 1).animate(curved),
          child: child,
        ),
      );
    },
  );
}

class _CrewDialog extends StatelessWidget {
  const _CrewDialog({required this.crew});

  final OperatorTripCrew crew;

  @override
  Widget build(BuildContext context) {
    final members = <OperatorTripCrewMember>[
      if (crew.driver != null) crew.driver!,
      ...crew.operators,
    ];

    return Material(
      color: Colors.transparent,
      child: Stack(
        children: [
          Positioned.fill(
            child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 12, sigmaY: 12),
              child: GestureDetector(
                onTap: () => Navigator.of(context).pop(),
                child: Container(color: Colors.transparent),
              ),
            ),
          ),
          SafeArea(
            child: Center(
              child: Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 420),
                  child: CaptainGlassCard(
                    padding: const EdgeInsets.fromLTRB(18, 18, 18, 16),
                    borderRadius: const BorderRadius.all(Radius.circular(24)),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(
                              Icons.groups_rounded,
                              size: 20,
                              color: CaptainTheme.accent,
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                'Crew details',
                                style: TextStyle(
                                  fontSize: 17,
                                  fontWeight: FontWeight.w800,
                                  color: CaptainTheme.strongText,
                                ),
                              ),
                            ),
                            IconButton(
                              onPressed: () => Navigator.of(context).pop(),
                              icon: const Icon(Icons.close_rounded),
                              color: CaptainTheme.mutedText,
                              visualDensity: VisualDensity.compact,
                            ),
                          ],
                        ),
                        if (crew.isAltActive) ...[
                          const SizedBox(height: 4),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 6,
                            ),
                            decoration: BoxDecoration(
                              color:
                                  CaptainTheme.warning.withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(
                              'Alternative crew active',
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                                color: CaptainTheme.warning,
                              ),
                            ),
                          ),
                        ],
                        const SizedBox(height: 14),
                        for (var i = 0; i < members.length; i++) ...[
                          _CrewMemberTile(member: members[i]),
                          if (i != members.length - 1)
                            const SizedBox(height: 10),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _CrewMemberTile extends StatelessWidget {
  const _CrewMemberTile({required this.member});

  final OperatorTripCrewMember member;

  @override
  Widget build(BuildContext context) {
    final statusText = member.attendanceStatus?.trim().isNotEmpty == true
        ? member.attendanceStatus!
        : (member.isPresent ? 'Present' : 'Absent');
    final statusColor =
        member.isPresent ? CaptainTheme.success : CaptainTheme.danger;

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.72),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: statusColor.withValues(alpha: 0.18),
        ),
      ),
      child: Row(
        children: [
          CrewAvatar(
              member: member,
              size: 48,
              borderWidth: 2,
              borderColor: CaptainTheme.surface),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  member.displayName,
                  style: TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w800,
                    color: CaptainTheme.strongText,
                  ),
                ),
                const SizedBox(height: 3),
                if (member.roleLabel.isNotEmpty)
                  Text(
                    member.roleLabel,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: CaptainTheme.mutedText,
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
            decoration: BoxDecoration(
              color: statusColor.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(999),
            ),
            child: Text(
              statusText,
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w800,
                color: statusColor,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Sequential-trip lock
// ─────────────────────────────────────────────────────────────────────────────

/// Luminance-preserving greyscale (Rec. 601 weights). Drains a locked trip's
/// colour without darkening it, so it stays readable in both themes.
const List<double> _greyscaleMatrix = <double>[
  0.2126, 0.7152, 0.0722, 0, 0, //
  0.2126, 0.7152, 0.0722, 0, 0, //
  0.2126, 0.7152, 0.0722, 0, 0, //
  0, 0, 0, 1, 0, //
];

/// Greys out and disables anything belonging to a locked trip — the stop list,
/// the household list. Same treatment as the locked trip card, so the whole
/// screen reads as one state rather than a card that disagrees with its list.
class _LockedContent extends StatelessWidget {
  const _LockedContent({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: Opacity(
        opacity: 0.5,
        child: ColorFiltered(
          colorFilter: const ColorFilter.matrix(_greyscaleMatrix),
          child: child,
        ),
      ),
    );
  }
}

/// Sits at the bottom of a paginated stops list while more pages remain.
/// Scrolling near the bottom loads the next page automatically; the button
/// covers a filtered list that is too short to scroll.
class _LoadMoreIndicator extends StatelessWidget {
  const _LoadMoreIndicator({required this.loading, required this.onTap});

  final bool loading;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Center(
        child: loading
            ? SizedBox(
                width: 22,
                height: 22,
                child: CircularProgressIndicator(
                  strokeWidth: 2.4,
                  color: CaptainTheme.accent,
                ),
              )
            : SizedBox(
                height: CaptainTheme.minTap,
                child: TextButton.icon(
                  onPressed: onTap,
                  style: TextButton.styleFrom(
                    foregroundColor: CaptainTheme.accent,
                  ),
                  icon: const Icon(Icons.expand_more_rounded, size: 22),
                  label: const Text(
                    'Load more stops',
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                  ),
                ),
              ),
      ),
    );
  }
}

/// Lock explainer inside the status card when the SELECTED trip is
/// blocked: says *why* and what to do about it.
class _LockedTripBanner extends StatelessWidget {
  const _LockedTripBanner({required this.blocker});

  final TripBlocker blocker;

  @override
  Widget build(BuildContext context) {
    final progress = blocker.blockedBy.progress;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: CaptainTheme.goldSoft,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: CaptainTheme.gold.withValues(alpha: 0.4)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.lock_clock_rounded, size: 19, color: CaptainTheme.gold),
          const SizedBox(width: 11),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'This trip is not open yet',
                  style: TextStyle(
                    color: CaptainTheme.strongText,
                    fontWeight: FontWeight.w800,
                    fontSize: 15,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  blocker.message,
                  style: TextStyle(
                    color: CaptainTheme.mutedText,
                    fontWeight: FontWeight.w600,
                    fontSize: 14,
                    height: 1.35,
                  ),
                ),
                if (progress.total > 0) ...[
                  const SizedBox(height: 8),
                  Text(
                    '${progress.resolved} of ${progress.total} stops done on that trip',
                    style: TextStyle(
                      color: CaptainTheme.gold,
                      fontWeight: FontWeight.w800,
                      fontSize: 13,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Trip switcher (several trips today)
// ─────────────────────────────────────────────────────────────────────────────

/// "Trip 1 · 06:30  ✓   Trip 2 · 10:00  🔒" — replaces the old swipe
/// carousel. A tap picks the trip; locked trips can still be looked at.
class _TripSwitcher extends StatelessWidget {
  const _TripSwitcher({
    required this.trips,
    required this.selected,
    required this.blockers,
    required this.onSelect,
  });

  final List<OperatorTripToday> trips;
  final int selected;
  final Map<String, TripBlocker> blockers;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: CaptainTheme.minTap,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: trips.length,
        separatorBuilder: (_, __) => const SizedBox(width: 8),
        itemBuilder: (context, i) {
          final trip = trips[i];
          final isSelected = i == selected;
          final locked = blockers.containsKey(trip.assignmentUniqueId);
          final done = isFullyResolved(trip);
          final time = trip.scheduledTimeLabel;
          final fg = isSelected ? Colors.white : CaptainTheme.strongText;
          return Material(
            color: isSelected ? CaptainTheme.accent : CaptainTheme.surface,
            shape: RoundedRectangleBorder(
              borderRadius: CaptainTheme.controlRadius,
              side: BorderSide(
                color:
                    isSelected ? CaptainTheme.accent : CaptainTheme.hairline,
              ),
            ),
            child: InkWell(
              borderRadius: CaptainTheme.controlRadius,
              onTap: () => onSelect(i),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (locked || done) ...[
                      Icon(
                        locked
                            ? Icons.lock_outline_rounded
                            : Icons.check_circle_rounded,
                        size: 18,
                        color: isSelected
                            ? Colors.white
                            : (locked
                                ? CaptainTheme.mutedText
                                : CaptainTheme.success),
                      ),
                      const SizedBox(width: 6),
                    ],
                    Text(
                      time.isEmpty ? 'Trip ${i + 1}' : 'Trip ${i + 1} · $time',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: fg,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Trip status card
// ─────────────────────────────────────────────────────────────────────────────

/// The one card that says which trip this is and where it stands: number
/// plate, status, area, time / waste / type chips, an 84px progress ring,
/// the crew, the lock explainer when blocked, and the Start / End control.
class _TripStatusCard extends StatelessWidget {
  const _TripStatusCard({
    required this.trip,
    required this.onOpenMap,
    this.blocker,
    this.control,
  });

  final OperatorTripToday trip;
  final VoidCallback onOpenMap;
  final TripBlocker? blocker;
  final Widget? control;

  (String, Color) get _status {
    if (blocker != null) return ('Locked', CaptainTheme.mutedText);
    if (trip.hasPendingRetrip) {
      return ('Waiting for supervisor', CaptainTheme.gold);
    }
    if (!trip.isStarted) return ('Not started', CaptainTheme.mutedText);
    if (isFullyResolved(trip)) return ('All stops done', CaptainTheme.success);
    return ('In progress', CaptainTheme.next);
  }

  IconData get _typeIcon {
    if (trip.isMixed) return Icons.alt_route_rounded;
    switch (trip.collectionType) {
      case 'household_collection':
        return Icons.home_outlined;
      case 'bulk_waste_collection':
        return Icons.storefront_outlined;
      default:
        return Icons.delete_outline_rounded;
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = trip.progress;
    final (statusLabel, statusColor) = _status;
    final zone = trip.effectiveZoneName.trim();
    final ward = trip.areaName.trim();
    final place = [
      if (zone.isNotEmpty && zone != '—') zone,
      if (ward.isNotEmpty && ward != '—') 'Ward $ward',
    ].join(' · ');
    final time = trip.scheduledTimeLabel;
    final crew = trip.crew;
    final hasCrew =
        crew != null && (crew.driver != null || crew.operator != null);
    final crewNames = hasCrew
        ? [
            if (crew.driver?.name != null) crew.driver!.name!,
            ...crew.operators
                .map((m) => m.name)
                .whereType<String>(),
          ].where((n) => n.trim().isNotEmpty).join(', ')
        : '';

    return CaptainGlassCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 10,
                      runSpacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        if (trip.vehicle != null &&
                            trip.vehicle!.vehicleNo.isNotEmpty)
                          _PlateChip(number: trip.vehicle!.vehicleNo),
                        _StatusLabel(label: statusLabel, color: statusColor),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Text(
                      place.isEmpty ? 'Today\'s trip' : place,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                        color: CaptainTheme.strongText,
                        height: 1.25,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        if (time.isNotEmpty)
                          _InfoChip(icon: Icons.schedule_rounded, label: time),
                        if (trip.wasteType.name.isNotEmpty)
                          _InfoChip(
                            icon: Icons.recycling_rounded,
                            label: trip.wasteType.name,
                          ),
                        if (trip.assignmentTypeLabel.isNotEmpty)
                          _InfoChip(
                            icon: _typeIcon,
                            label: trip.assignmentTypeLabel,
                          ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              CaptainProgressRing(
                fraction: p.resolvedFraction,
                label: '${p.resolved}',
                sublabel: 'of ${p.total}',
                size: 84,
                completed: p.completed,
              ),
            ],
          ),
          const SizedBox(height: 12),
          Divider(height: 1, thickness: 1, color: CaptainTheme.hairline),
          const SizedBox(height: 4),
          Row(
            children: [
              if (hasCrew) ...[
                CrewAvatarStack(
                  crew: crew,
                  size: 28,
                  overlap: 14,
                  borderColor: CaptainTheme.surface,
                  onTap: () => _showCrewDialog(context, crew),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: InkWell(
                    onTap: () => _showCrewDialog(context, crew),
                    child: Container(
                      constraints: BoxConstraints(minHeight: CaptainTheme.minTap),
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: Text(
                          crewNames.isEmpty ? 'Crew' : crewNames,
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                            color: CaptainTheme.mutedText,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ] else
                const Spacer(),
              SizedBox(
                height: CaptainTheme.minTap,
                child: TextButton.icon(
                  onPressed: onOpenMap,
                  style: TextButton.styleFrom(
                    foregroundColor: CaptainTheme.accent,
                    shape: RoundedRectangleBorder(
                      borderRadius: CaptainTheme.controlRadius,
                    ),
                  ),
                  icon: const Icon(Icons.map_outlined, size: 20),
                  label: const Text(
                    'Map',
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                  ),
                ),
              ),
            ],
          ),
          if (blocker != null) ...[
            const SizedBox(height: 8),
            _LockedTripBanner(blocker: blocker!),
          ],
          if (control != null) ...[
            const SizedBox(height: 8),
            control!,
          ],
        ],
      ),
    );
  }
}

/// Yellow number plate, so the crew can match the card to the truck.
class _PlateChip extends StatelessWidget {
  const _PlateChip({required this.number});

  final String number;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: CaptainTheme.plate,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: const Color(0xFF0F172A), width: 1.2),
      ),
      child: Text(
        number.toUpperCase(),
        style: const TextStyle(
          fontSize: 14,
          fontWeight: FontWeight.w800,
          letterSpacing: 0.6,
          color: Color(0xFF0F172A),
        ),
      ),
    );
  }
}

class _StatusLabel extends StatelessWidget {
  const _StatusLabel({required this.label, required this.color});

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 8,
          height: 8,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 6),
        Text(
          label,
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w700,
            color: color,
          ),
        ),
      ],
    );
  }
}

class _InfoChip extends StatelessWidget {
  const _InfoChip({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      decoration: BoxDecoration(
        color: CaptainTheme.surfaceMuted,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 15, color: CaptainTheme.mutedText),
          const SizedBox(width: 5),
          Text(
            label,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: CaptainTheme.strongText,
            ),
          ),
        ],
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Next stop
// ─────────────────────────────────────────────────────────────────────────────

/// Either a bin stop or a household stop — whichever comes next.
class _NextStop {
  const _NextStop.bin(OperatorTripCollectionPoint this.bin) : household = null;
  const _NextStop.household(OperatorTripHouseholdStop this.household)
      : bin = null;

  final OperatorTripCollectionPoint? bin;
  final OperatorTripHouseholdStop? household;

  String get id => bin?.uniqueId ?? household!.uniqueId;
}

/// The next stop on [trip], from the stops already loaded: a customer who
/// said "I'm home now" first, then the first pending bin in route order,
/// then the first pending household.
_NextStop? _findNextStop(OperatorTripToday trip) {
  final houses = _sortHouseholds(trip.householdCollections);
  for (final h in houses) {
    if (h.customerWaiting) return _NextStop.household(h);
  }
  final bins = [...trip.collectionPoints]
    ..sort((a, b) => a.sequence.compareTo(b.sequence));
  for (final b in bins) {
    if (_binTone(b) == _StopTone.pending) return _NextStop.bin(b);
  }
  for (final h in houses) {
    if (_householdTone(h) == _StopTone.pending) return _NextStop.household(h);
  }
  return null;
}

/// Big "where to go now" card: Navigate opens the map, Collect runs exactly
/// what tapping that stop's row does.
class _NextStopCard extends StatelessWidget {
  const _NextStopCard({
    required this.next,
    required this.trip,
    required this.onNavigate,
    required this.onChanged,
  });

  final _NextStop next;
  final OperatorTripToday trip;
  final VoidCallback onNavigate;
  final Future<void> Function() onChanged;

  @override
  Widget build(BuildContext context) {
    final bin = next.bin;
    final house = next.household;
    final sequence = bin?.sequence ?? house!.sequence;
    final title = bin?.collectionPoint.name ?? house!.customerName;
    final subtitle = bin != null
        ? bin.bin.binName
        : (house!.address?.trim().isNotEmpty ?? false)
            ? house.address!
            : 'Household ${house.sequence}';
    final kindIcon = bin != null
        ? Icons.delete_outline_rounded
        : (house!.isBulk ? Icons.storefront_outlined : Icons.home_outlined);

    final deep = Color.lerp(CaptainTheme.next, Colors.black, 0.32)!;
    void collect() => bin != null
        ? _collectBinStop(context, bin, onChanged)
        : _collectHouseholdStop(
            context, house!, trip.assignmentUniqueId, onChanged);

    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [CaptainTheme.next, deep],
        ),
        borderRadius: CaptainTheme.cardRadius,
        boxShadow: [
          BoxShadow(
            color: CaptainTheme.next.withValues(alpha: 0.35),
            blurRadius: 18,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Stack(
        children: [
          // Soft decorative ring, purely visual.
          Positioned(
            right: -34,
            top: -34,
            child: Container(
              width: 130,
              height: 130,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(
                    color: Colors.white.withValues(alpha: 0.10), width: 18),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Header chip + stop kind.
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 5),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.18),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.near_me_rounded,
                              size: 14, color: Colors.white),
                          SizedBox(width: 5),
                          Text(
                            'NEXT STOP',
                            maxLines: 1,
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 0.9,
                              color: Colors.white,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Container(
                      width: 52,
                      height: 52,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 6),
                          child: Text(
                            '$sequence',
                            maxLines: 1,
                            style: TextStyle(
                              fontSize: 22,
                              fontWeight: FontWeight.w900,
                              color: deep,
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 19,
                              fontWeight: FontWeight.w800,
                              color: Colors.white,
                              height: 1.2,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Row(
                            children: [
                              Icon(kindIcon,
                                  size: 15,
                                  color: Colors.white.withValues(alpha: 0.8)),
                              const SizedBox(width: 5),
                              Expanded(
                                child: Text(
                                  subtitle,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w500,
                                    color: Colors.white.withValues(alpha: 0.85),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                if (house != null &&
                    (house.isBulk ||
                        house.isWithoutQr ||
                        house.customerWaiting)) ...[
                  const SizedBox(height: 12),
                  // The badges are styled for light surfaces, so they sit on
                  // a white tray rather than directly on the gradient.
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.95),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        if (house.isBulk)
                          _StopKindBadge(label: 'Bulk', color: CaptainTheme.gold),
                        if (house.isWithoutQr)
                          _StopKindBadge(
                              label: 'No QR', color: CaptainTheme.mutedText),
                        if (house.customerWaiting)
                          _CustomerHomeBadge(stop: house),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 16),
                // Collect takes all the width it can; Navigate is a square
                // icon button, so no label can ever clip.
                Row(
                  children: [
                    Expanded(
                      child: SizedBox(
                        height: 54,
                        child: FilledButton(
                          onPressed: collect,
                          style: FilledButton.styleFrom(
                            backgroundColor: Colors.white,
                            foregroundColor: deep,
                            elevation: 0,
                            padding: const EdgeInsets.symmetric(horizontal: 12),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(16),
                            ),
                          ),
                          child: const FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(Icons.scale_rounded, size: 22),
                                SizedBox(width: 10),
                                Text(
                                  'Collect',
                                  maxLines: 1,
                                  style: TextStyle(
                                    fontSize: 17,
                                    fontWeight: FontWeight.w800,
                                    letterSpacing: 0.2,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Tooltip(
                      message: 'Navigate',
                      child: Semantics(
                        button: true,
                        label: 'Navigate to this stop',
                        child: Material(
                          color: Colors.white.withValues(alpha: 0.18),
                          borderRadius: BorderRadius.circular(16),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(16),
                            onTap: onNavigate,
                            child: Container(
                              width: 54,
                              height: 54,
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(16),
                                border: Border.all(
                                    color: Colors.white.withValues(alpha: 0.5),
                                    width: 1.2),
                              ),
                              child: const Icon(Icons.navigation_rounded,
                                  size: 24, color: Colors.white),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Segmented filter tabs
// ─────────────────────────────────────────────────────────────────────────────

class _SegmentItem<T> {
  const _SegmentItem(this.value, this.label,
      {this.count, this.icon, this.iconColor});

  final T value;
  final String label;
  final int? count;
  final IconData? icon;
  final Color? iconColor;
}

/// Equal-width segmented control. The main one (To do / Done / Later / All)
/// shows a recognizable symbol, count and label; the compact one (All / Bins / Houses) is
/// a single line.
class _Segmented<T> extends StatelessWidget {
  const _Segmented({
    required this.items,
    required this.selected,
    required this.onChanged,
    this.compact = false,
  });

  final List<_SegmentItem<T>> items;
  final T selected;
  final ValueChanged<T> onChanged;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: CaptainTheme.surfaceMuted,
        borderRadius: CaptainTheme.controlRadius,
      ),
      child: Row(
        children: [
          for (final item in items)
            Expanded(child: _segment(item, item.value == selected)),
        ],
      ),
    );
  }

  Widget _segment(_SegmentItem<T> item, bool isSelected) {
    final fg = isSelected ? CaptainTheme.strongText : CaptainTheme.mutedText;
    final count = item.count;
    return Semantics(
      selected: isSelected,
      button: true,
      label: count == null ? item.label : '${item.label}, $count stops',
      excludeSemantics: true,
      child: Material(
        color: isSelected ? CaptainTheme.surface : Colors.transparent,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: const BorderRadius.all(Radius.circular(9)),
          side: isSelected
              ? BorderSide(color: CaptainTheme.strongText, width: 1.5)
              : BorderSide.none,
        ),
        child: InkWell(
          borderRadius: const BorderRadius.all(Radius.circular(9)),
          onTap: () => onChanged(item.value),
          child: Container(
            constraints: BoxConstraints(minHeight: compact ? 40 : 96),
            padding: compact
                ? EdgeInsets.zero
                : const EdgeInsets.symmetric(horizontal: 4, vertical: 10),
            child: Center(
              child: compact
                  ? FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 6),
                        child: Text(
                          count == null ? item.label : '${item.label} · $count',
                          maxLines: 1,
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight:
                                isSelected ? FontWeight.w700 : FontWeight.w600,
                            color: fg,
                          ),
                        ),
                      ),
                    )
                  : Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (item.icon != null) ...[
                          Icon(item.icon,
                              size: 28, color: item.iconColor ?? fg),
                          const SizedBox(height: 5),
                        ],
                        if (count != null)
                          Text(
                            '$count',
                            style: TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.w800,
                              color: fg,
                              height: 1.1,
                            ),
                          ),
                        Text(
                          item.label,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight:
                                isSelected ? FontWeight.w700 : FontWeight.w600,
                            color: fg,
                          ),
                        ),
                      ],
                    ),
            ),
          ),
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Stop state helpers
// ─────────────────────────────────────────────────────────────────────────────

enum _StopTone {
  collected,
  skipped, // Collect later
  missed, // Not available
  next,
  pending,
}

_StopTone _binTone(OperatorTripCollectionPoint s) {
  if (s.isCollected) return _StopTone.collected;
  switch (s.status.toLowerCase()) {
    case 'skipped':
    case 'collect later':
      return _StopTone.skipped;
    case 'missed':
    case 'not available':
      return _StopTone.missed;
    default:
      return _StopTone.pending;
  }
}

_StopTone _householdTone(OperatorTripHouseholdStop s) {
  if (s.isCollected) return _StopTone.collected;
  switch (s.status.toLowerCase()) {
    case 'collect later':
    case 'skipped':
      return _StopTone.skipped;
    case 'not available':
    case 'missed':
    case 'not collected':
      return _StopTone.missed;
    default:
      return _StopTone.pending;
  }
}

bool _inFilter(_StopFilter filter, _StopTone tone) {
  switch (filter) {
    case _StopFilter.todo:
      return tone == _StopTone.pending || tone == _StopTone.next;
    case _StopFilter.done:
      return tone == _StopTone.collected;
    case _StopFilter.later:
      return tone == _StopTone.skipped;
    case _StopFilter.all:
      return true;
  }
}

/// A customer who tapped "I'm home now" goes to the top (and so becomes the
/// next stop); everything else keeps route sequence.
List<OperatorTripHouseholdStop> _sortHouseholds(
    Iterable<OperatorTripHouseholdStop> stops) {
  return [...stops]..sort((a, b) {
      final waiting =
          (b.customerWaiting ? 1 : 0).compareTo(a.customerWaiting ? 1 : 0);
      return waiting != 0 ? waiting : a.sequence.compareTo(b.sequence);
    });
}

String _emptyFilterText(_StopFilter filter) {
  switch (filter) {
    case _StopFilter.todo:
      return 'Nothing left to do here.';
    case _StopFilter.done:
      return 'No stops collected yet.';
    case _StopFilter.later:
      return 'No stops marked for later.';
    case _StopFilter.all:
      return 'No stops on this trip yet.';
  }
}

String _timeOf(BuildContext context, DateTime? at) =>
    at == null ? '' : TimeOfDay.fromDateTime(at.toLocal()).format(context);

// ─────────────────────────────────────────────────────────────────────────────
// Collect actions — shared by the rows and the Next stop card
// ─────────────────────────────────────────────────────────────────────────────

/// Validate this stop's bin against today's trip, open the weight-entry
/// sheet, then refresh the dashboard when a collection is submitted.
Future<void> _collectBinStop(
  BuildContext context,
  OperatorTripCollectionPoint stop,
  Future<void> Function() onChanged,
) async {
  final repo = GetIt.instance<OperatorTripRepository>();

  final dialogFuture = showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => Center(
      child: CircularProgressIndicator(color: CaptainTheme.accent),
    ),
  );

  BinScanValidateResult? validation;
  String? errorText;
  try {
    validation = await repo.validateBinQr(stop.bin.scanValue);
  } on OperatorTripException catch (e) {
    errorText = friendlyTripError(e);
  } catch (e) {
    errorText = 'Could not load bin: $e';
  }

  if (context.mounted) {
    Navigator.of(context, rootNavigator: true).pop();
  }
  await dialogFuture.catchError((_) {});

  if (errorText != null) {
    if (context.mounted) AppFlash.error(context, errorText);
    return;
  }
  if (validation == null || !context.mounted) return;

  final result = await showModalBottomSheet<BinScanSubmitResult?>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) => BinDetailSheet(validation: validation!),
  );
  if (result != null) {
    if (result.tripCompleted && context.mounted) {
      AppFlash.success(
          context, 'Trip completed — all stops collected. Great job!');
    }
    await onChanged();
  }
}

/// Open the customer action drawer (Collect / Collect later / Not available)
/// — the same sheet the QR scan shows — then ALWAYS refresh, because the
/// backend is the source of truth for the row's new state.
Future<void> _collectHouseholdStop(
  BuildContext context,
  OperatorTripHouseholdStop stop,
  String assignmentId,
  Future<void> Function() onChanged,
) async {
  await showHouseholdActionSheet(
    context,
    customerId: stop.customerUniqueId,
    customerName: stop.customerName,
    contactNo: stop.contactNo ?? '',
    latitude: stop.latitude?.toString() ?? '',
    longitude: stop.longitude?.toString() ?? '',
    assignmentId: assignmentId,
    currentStatus: stop.isCollected ? 'collected' : stop.status,
  );
  await onChanged();
}

void _showBinBreakdown(BuildContext context, OperatorTripCollectionPoint stop) {
  showWasteBreakdownWindow(
    context,
    title: stop.collectionPoint.name,
    subtitle: stop.bin.binName,
    rows: [
      WasteBreakdownRow(
        wasteType: stop.bin.wasteType?.name ?? 'Waste',
        weightKg: stop.collectedWeightKg ?? 0,
      ),
    ],
  );
}

void _showHouseholdBreakdown(
    BuildContext context, OperatorTripHouseholdStop stop) {
  final rows = stop.wasteBreakdown
      .map((e) => WasteBreakdownRow(wasteType: e.wasteType, weightKg: e.weightKg))
      .toList();
  // A legacy collection with no per-type split still has the combined total.
  if (rows.isEmpty && stop.collectedWeightKg != null) {
    rows.add(WasteBreakdownRow(
      wasteType: 'Waste Collected',
      weightKg: stop.collectedWeightKg!,
    ));
  }
  showWasteBreakdownWindow(
    context,
    title: stop.customerName,
    subtitle: stop.address ?? 'Household ${stop.sequence}',
    rows: rows,
    imageUrl: stop.collectionImageUrl,
  );
}

// ─────────────────────────────────────────────────────────────────────────────
// Stops lists (paginated)
// ─────────────────────────────────────────────────────────────────────────────

/// Bin stops, paginated: `trip.collectionPoints` only ever holds the FIRST
/// page (20 — see `STOPS_PAGE_SIZE` on the backend), so this widget fetches
/// and accumulates the rest via `loadMore()` — called by the OUTER page's
/// scroll listener, or by the "Load more" button when a filter leaves the
/// list too short to scroll.
class _StopsTimeline extends StatefulWidget {
  const _StopsTimeline({
    super.key,
    required this.trip,
    required this.filter,
    required this.onChanged,
    this.nextId,
    this.locked = false,
  });

  final OperatorTripToday trip;
  final _StopFilter filter;
  final String? nextId;
  final Future<void> Function() onChanged;

  /// Stops still render when the trip is locked or not started — the driver
  /// can see what is coming — but greyed and inert.
  final bool locked;

  @override
  State<_StopsTimeline> createState() => _StopsTimelineState();
}

class _StopsTimelineState extends State<_StopsTimeline> {
  /// Stops fetched beyond the embedded first page. Kept separate so a
  /// refresh that re-embeds an UPDATED first page never has to be reconciled
  /// against this list.
  final List<OperatorTripCollectionPoint> _extra = [];
  bool _hasMore = false;
  bool _loadingMore = false;

  int get _total => widget.trip.progress.binTotalOr(widget.trip.progress.total);

  @override
  void initState() {
    super.initState();
    _hasMore = _total > widget.trip.collectionPoints.length;
  }

  @override
  void didUpdateWidget(covariant _StopsTimeline oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.trip.assignmentUniqueId != widget.trip.assignmentUniqueId) {
      _extra.clear();
      _hasMore = _total > widget.trip.collectionPoints.length;
      return;
    }
    final loaded = widget.trip.collectionPoints.length + _extra.length;
    if (loaded >= _total) _hasMore = false;
  }

  /// Fetches the next page and appends it. Safe to call repeatedly.
  Future<void> loadMore() async {
    if (_loadingMore || !_hasMore) return;
    setState(() => _loadingMore = true);
    try {
      // The embedded response IS page 1, so `_extra` holding N items means
      // pages 2..(N/20 + 1) are already in hand.
      final nextPage = (_extra.length ~/ 20) + 2;
      final page = await GetIt.instance<OperatorTripRepository>()
          .fetchCollectionPointsPage(widget.trip.assignmentUniqueId, nextPage);
      if (!mounted) return;
      setState(() {
        _extra.addAll(page.items);
        _hasMore = page.hasNext;
      });
    } catch (_) {
      // Best-effort: leave _hasMore as-is so the next scroll tick retries.
    } finally {
      if (mounted) setState(() => _loadingMore = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final list = _buildList(context);
    return widget.locked ? _LockedContent(child: list) : list;
  }

  Widget _buildList(BuildContext context) {
    final stops = [...widget.trip.collectionPoints, ..._extra]
      ..sort((a, b) => a.sequence.compareTo(b.sequence));
    if (stops.isEmpty && !_hasMore) {
      return const _EmptyList(text: 'No collection points on this trip yet.');
    }

    final visible = [
      for (final s in stops)
        if (_inFilter(widget.filter, _binTone(s))) s,
    ];

    return Column(
      children: [
        if (visible.isEmpty) _EmptyList(text: _emptyFilterText(widget.filter)),
        for (final stop in visible) _binRow(context, stop),
        if (_hasMore)
          _LoadMoreIndicator(loading: _loadingMore, onTap: loadMore),
      ],
    );
  }

  Widget _binRow(BuildContext context, OperatorTripCollectionPoint stop) {
    var tone = _binTone(stop);
    if (tone == _StopTone.pending && stop.uniqueId == widget.nextId) {
      tone = _StopTone.next;
    }
    final collected = tone == _StopTone.collected;
    final at = _timeOf(context, stop.collectedAt);
    return _StopRow(
      sequence: stop.sequence,
      tone: tone,
      title: stop.collectionPoint.name,
      subtitle: collected
          ? (at.isEmpty ? 'Collected' : 'Collected · $at')
          : stop.bin.binName,
      kindIcon: Icons.delete_outline_rounded,
      reason: collected ? null : stop.statusReason,
      weightKg: collected ? stop.collectedWeightKg : null,
      onTap: collected
          ? () => _showBinBreakdown(context, stop)
          : () => _collectBinStop(context, stop, widget.onChanged),
      onBreakdown: collected ? () => _showBinBreakdown(context, stop) : null,
    );
  }
}

/// Household stops, paginated — see [_StopsTimeline]; the same idea applied
/// to `trip.householdCollections`.
class _HouseholdTimeline extends StatefulWidget {
  const _HouseholdTimeline({
    super.key,
    required this.trip,
    required this.filter,
    required this.onChanged,
    this.nextId,
    this.locked = false,
  });

  final OperatorTripToday trip;
  final _StopFilter filter;
  final String? nextId;
  final Future<void> Function() onChanged;
  final bool locked;

  @override
  State<_HouseholdTimeline> createState() => _HouseholdTimelineState();
}

class _HouseholdTimelineState extends State<_HouseholdTimeline> {
  final List<OperatorTripHouseholdStop> _extra = [];
  bool _hasMore = false;
  bool _loadingMore = false;

  int get _total =>
      widget.trip.progress.householdTotalOr(widget.trip.progress.total);

  @override
  void initState() {
    super.initState();
    _hasMore = _total > widget.trip.householdCollections.length;
  }

  @override
  void didUpdateWidget(covariant _HouseholdTimeline oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.trip.assignmentUniqueId != widget.trip.assignmentUniqueId) {
      _extra.clear();
      _hasMore = _total > widget.trip.householdCollections.length;
      return;
    }
    final loaded = widget.trip.householdCollections.length + _extra.length;
    if (loaded >= _total) _hasMore = false;
  }

  /// See [_StopsTimelineState.loadMore] — identical shape, household side.
  Future<void> loadMore() async {
    if (_loadingMore || !_hasMore) return;
    setState(() => _loadingMore = true);
    try {
      final nextPage = (_extra.length ~/ 20) + 2;
      final page = await GetIt.instance<OperatorTripRepository>()
          .fetchHouseholdCollectionsPage(
        widget.trip.assignmentUniqueId,
        nextPage,
      );
      if (!mounted) return;
      setState(() {
        _extra.addAll(page.items);
        _hasMore = page.hasNext;
      });
    } catch (_) {
      // Best-effort — see _StopsTimelineState.loadMore.
    } finally {
      if (mounted) setState(() => _loadingMore = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final list = _buildList(context);
    return widget.locked ? _LockedContent(child: list) : list;
  }

  Widget _buildList(BuildContext context) {
    final stops =
        _sortHouseholds([...widget.trip.householdCollections, ..._extra]);
    if (stops.isEmpty && !_hasMore) {
      return const _EmptyList(text: 'No households on this trip yet.');
    }

    // A customer waiting at home is work to do even though their stop is
    // marked Collect later — keep them in the To do list too.
    final visible = [
      for (final s in stops)
        if (_inFilter(widget.filter, _householdTone(s)) ||
            (widget.filter == _StopFilter.todo && s.customerWaiting))
          s,
    ];

    return Column(
      children: [
        if (visible.isEmpty) _EmptyList(text: _emptyFilterText(widget.filter)),
        for (final stop in visible) _houseRow(context, stop),
        if (_hasMore)
          _LoadMoreIndicator(loading: _loadingMore, onTap: loadMore),
      ],
    );
  }

  Widget _houseRow(BuildContext context, OperatorTripHouseholdStop stop) {
    var tone = _householdTone(stop);
    if (stop.uniqueId == widget.nextId && tone != _StopTone.collected) {
      tone = _StopTone.next;
    }
    final collected = tone == _StopTone.collected;
    final at = _timeOf(context, stop.collectedAt);
    final address = stop.address?.trim() ?? '';
    return _StopRow(
      sequence: stop.sequence,
      tone: tone,
      title: stop.customerName,
      subtitle: collected
          ? (at.isEmpty ? 'Collected' : 'Collected · $at')
          : (address.isNotEmpty ? address : 'Household ${stop.sequence}'),
      kindIcon: stop.isBulk ? Icons.storefront_outlined : Icons.home_outlined,
      reason: collected ? null : stop.statusReason,
      weightKg: collected ? stop.collectedWeightKg : null,
      tags: [
        if (stop.isBulk)
          _StopKindBadge(label: 'Bulk', color: CaptainTheme.gold),
        if (stop.isWithoutQr)
          _StopKindBadge(label: 'No QR', color: CaptainTheme.mutedText),
      ],
      extra: stop.customerWaiting ? _CustomerHomeBadge(stop: stop) : null,
      // A collected household can still be reopened (e.g. to add another
      // waste stream), so the row always opens the action sheet; the eye
      // button shows what was collected.
      onTap: () => _collectHouseholdStop(
        context,
        stop,
        widget.trip.assignmentUniqueId,
        widget.onChanged,
      ),
      onBreakdown:
          collected ? () => _showHouseholdBreakdown(context, stop) : null,
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Stop row
// ─────────────────────────────────────────────────────────────────────────────

/// One stop: 40px sequence badge in the state colour, name, kind icon +
/// subtitle, optional tags, and a trailing weight / state chip / chevron.
class _StopRow extends StatelessWidget {
  const _StopRow({
    required this.sequence,
    required this.tone,
    required this.title,
    required this.subtitle,
    required this.kindIcon,
    this.reason,
    this.weightKg,
    this.tags = const [],
    this.extra,
    this.onTap,
    this.onBreakdown,
  });

  final int sequence;
  final _StopTone tone;
  final String title;
  final String subtitle;
  final IconData kindIcon;
  final String? reason;
  final double? weightKg;
  final List<Widget> tags;
  final Widget? extra;
  final VoidCallback? onTap;
  final VoidCallback? onBreakdown;

  @override
  Widget build(BuildContext context) {
    final isNext = tone == _StopTone.next;
    final subtitleColor = switch (tone) {
      _StopTone.collected => CaptainTheme.success,
      _StopTone.skipped => CaptainTheme.gold,
      _StopTone.missed => CaptainTheme.danger,
      _StopTone.next => CaptainTheme.next,
      _StopTone.pending => CaptainTheme.mutedText,
    };
    final reasonText = reason?.trim() ?? '';

    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: CaptainTheme.surface,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: CaptainTheme.cardRadius,
          side: BorderSide(
            color: isNext ? CaptainTheme.next : CaptainTheme.hairline,
            width: isNext ? 1.5 : 1,
          ),
        ),
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 68),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 6, 10),
              child: Row(
                children: [
                  _SeqBadge(sequence: sequence, tone: tone),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                            color: CaptainTheme.strongText,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Row(
                          children: [
                            Icon(kindIcon,
                                size: 15, color: CaptainTheme.mutedText),
                            const SizedBox(width: 4),
                            Flexible(
                              child: Text(
                                subtitle,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                  color: tone == _StopTone.collected
                                      ? CaptainTheme.mutedText
                                      : subtitleColor,
                                ),
                              ),
                            ),
                          ],
                        ),
                        if (reasonText.isNotEmpty) ...[
                          const SizedBox(height: 2),
                          Text(
                            reasonText,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w500,
                              color: subtitleColor,
                            ),
                          ),
                        ],
                        if (tags.isNotEmpty) ...[
                          const SizedBox(height: 6),
                          Wrap(spacing: 6, runSpacing: 4, children: tags),
                        ],
                        if (extra != null) ...[
                          const SizedBox(height: 6),
                          extra!,
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(width: 6),
                  _trailing(),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _trailing() {
    switch (tone) {
      case _StopTone.collected:
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (weightKg != null)
              Text(
                '${weightKg!.toStringAsFixed(1)} kg',
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w800,
                  color: CaptainTheme.success,
                ),
              ),
            if (onBreakdown != null)
              IconButton(
                tooltip: 'What was collected',
                onPressed: onBreakdown,
                icon: Icon(Icons.visibility_outlined,
                    size: 22, color: CaptainTheme.mutedText),
              )
            else
              const SizedBox(width: 10),
          ],
        );
      case _StopTone.skipped:
        return _StateChip(
          label: 'Later',
          color: CaptainTheme.gold,
          background: CaptainTheme.goldSoft,
        );
      case _StopTone.missed:
        return _StateChip(
          label: 'Not available',
          color: CaptainTheme.danger,
          background: CaptainTheme.dangerSoft,
        );
      case _StopTone.next:
      case _StopTone.pending:
        return Padding(
          padding: const EdgeInsets.only(right: 4),
          child: Icon(Icons.chevron_right_rounded,
              size: 26,
              color: tone == _StopTone.next
                  ? CaptainTheme.next
                  : CaptainTheme.faintText),
        );
    }
  }
}

/// 40px circle carrying the stop's route number in its state colour:
/// done ✓ green · later amber · not available red · next solid blue ·
/// pending grey.
class _SeqBadge extends StatelessWidget {
  const _SeqBadge({required this.sequence, required this.tone});

  final int sequence;
  final _StopTone tone;

  @override
  Widget build(BuildContext context) {
    final (bg, fg) = switch (tone) {
      _StopTone.collected => (CaptainTheme.success, Colors.white),
      _StopTone.skipped => (CaptainTheme.goldSoft, CaptainTheme.gold),
      _StopTone.missed => (CaptainTheme.dangerSoft, CaptainTheme.danger),
      _StopTone.next => (CaptainTheme.next, Colors.white),
      _StopTone.pending => (CaptainTheme.pendingSoft, CaptainTheme.mutedText),
    };
    return Container(
      width: 40,
      height: 40,
      alignment: Alignment.center,
      decoration: BoxDecoration(color: bg, shape: BoxShape.circle),
      child: tone == _StopTone.collected
          ? Icon(Icons.check_rounded, size: 22, color: fg)
          : Padding(
              padding: const EdgeInsets.all(4),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  '$sequence',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                    color: fg,
                  ),
                ),
              ),
            ),
    );
  }
}

class _StateChip extends StatelessWidget {
  const _StateChip({
    required this.label,
    required this.color,
    required this.background,
  });

  final String label;
  final Color color;
  final Color background;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(right: 6),
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w700,
          color: color,
        ),
      ),
    );
  }
}

class _EmptyList extends StatelessWidget {
  const _EmptyList({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 22),
      decoration: BoxDecoration(
        color: CaptainTheme.surface,
        borderRadius: CaptainTheme.cardRadius,
        border: Border.all(color: CaptainTheme.hairline),
      ),
      child: Text(
        text,
        textAlign: TextAlign.center,
        style: TextStyle(
          fontSize: 15,
          fontWeight: FontWeight.w600,
          color: CaptainTheme.mutedText,
        ),
      ),
    );
  }
}

/// Human-friendly messages for the operator-mobile error codes.
String friendlyTripError(OperatorTripException e) {
  switch (e.code) {
    case 'WRONG_WASTE_TYPE':
      return e.message;
    case 'WRONG_PANCHAYAT':
      return 'This bin is outside your assigned area.';
    case 'ALREADY_COLLECTED':
      return 'This bin was already collected.';
    case 'BIN_NOT_FOUND':
      return 'Bin not found.';
    case 'CP_NOT_IN_TRIP':
      return 'This collection point is not in your trip.';
    case 'NO_ACTIVE_TRIP':
      return 'You have no active trip today.';
    case 'NETWORK_UNREACHABLE':
    case 'NETWORK_TIMEOUT':
    case 'NETWORK_ERROR':
      return 'Cannot reach the server. Check your connection.';
    default:
      return e.message.isEmpty ? 'Something went wrong.' : e.message;
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Shared bits
// ─────────────────────────────────────────────────────────────────────────────

class _SectionTitle extends StatelessWidget {
  const _SectionTitle({required this.title, this.trailing});

  final String title;
  final String? trailing;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Text(
          title,
          style: TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.w800,
            color: CaptainTheme.strongText,
          ),
        ),
        const Spacer(),
        if (trailing != null)
          Text(
            trailing!,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: CaptainTheme.mutedText,
            ),
          ),
      ],
    );
  }
}

class _MessageView extends StatelessWidget {
  const _MessageView({
    this.icon,
    this.iconColor,
    required this.title,
    required this.message,
    required this.actionLabel,
    required this.onAction,
    this.imageAsset,
  });

  final IconData? icon;
  final Color? iconColor;
  final String title;
  final String message;
  final String actionLabel;
  final Future<void> Function() onAction;

  /// Optional illustration shown instead of the icon chip (e.g. the
  /// "no assignments" artwork on the empty trip state).
  final String? imageAsset;

  @override
  Widget build(BuildContext context) {
    // A ListView so pull-to-refresh still works on empty/error states.
    return RefreshIndicator(
      color: CaptainTheme.accent,
      onRefresh: onAction,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 64, 16, 32),
        children: [
          Center(
            child: CaptainGlassCard(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (imageAsset != null)
                    Image.asset(
                      imageAsset!,
                      height: 180,
                      fit: BoxFit.contain,
                    )
                  else if (icon != null)
                    CaptainGlassChip(
                        icon: icon!,
                        color: iconColor ?? CaptainTheme.accent,
                        size: 30,
                        padding: const EdgeInsets.all(14)),
                  const SizedBox(height: 14),
                  Text(
                    title,
                    style: TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w800,
                      color: CaptainTheme.strongText,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    message,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 15,
                      color: CaptainTheme.mutedText,
                      height: 1.4,
                    ),
                  ),
                  const SizedBox(height: 16),
                  ElevatedButton.icon(
                    onPressed: onAction,
                    icon: Icon(Icons.refresh_rounded, size: 18),
                    label: Text(actionLabel),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: CaptainTheme.accent,
                      foregroundColor: Colors.white,
                      minimumSize: const Size(0, 48),
                      padding: const EdgeInsets.symmetric(horizontal: 24),
                      elevation: 0,
                      shape: RoundedRectangleBorder(
                        borderRadius: CaptainTheme.controlRadius,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// "Customer home now · 10:42" (+ their note) on a household the customer
/// flagged from the citizen app after it was marked Collect Later.
class _CustomerHomeBadge extends StatelessWidget {
  const _CustomerHomeBadge({required this.stop});

  final OperatorTripHouseholdStop stop;

  @override
  Widget build(BuildContext context) {
    final at = stop.customerAvailableAt;
    final note = (stop.customerAvailableNote ?? '').trim();
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: CaptainTheme.successSoft,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.how_to_reg_rounded, size: 14, color: CaptainTheme.success),
          const SizedBox(width: 5),
          Flexible(
            child: Text(
              'Customer home now'
              '${at == null ? '' : ' · ${TimeOfDay.fromDateTime(at.toLocal()).format(context)}'}'
              '${note.isEmpty ? '' : ' · "$note"'}',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: CaptainTheme.success,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Small outlined tag on a household row: "Bulk" for a bulk waste generator,
/// "No QR" for a count-only customer collected by tapping the row.
class _StopKindBadge extends StatelessWidget {
  const _StopKindBadge({required this.label, required this.color});

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: color.withValues(alpha: 0.4)),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w800,
          color: color,
        ),
      ),
    );
  }
}
