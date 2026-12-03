import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:intl/intl.dart';

import '../../data/supervisor_models.dart';
import '../../data/supervisor_trip_workbench.dart';
import '../../logic/supervisor_bloc.dart';
import '../widgets/supervisor_assignment_card.dart';
import '../widgets/supervisor_assignment_detail_sheet.dart';
import '../widgets/supervisor_retrip_panel.dart';
import '../widgets/kit/kit.dart';
import '../widgets/supervisor_animated_nav_bar.dart';
import '../widgets/supervisor_trip_actions_sheet.dart';
import 'supervisor_breakdowns_screen.dart';
import 'supervisor_history_screen.dart';
import 'supervisor_retrip_review_screen.dart';
import 'supervisor_trip_map_screen.dart';

enum _TripFilter { all, running, scheduled, attention }

class SupervisorTripsScreen extends StatefulWidget {
  const SupervisorTripsScreen({super.key});
  @override
  State<SupervisorTripsScreen> createState() => _SupervisorTripsScreenState();
}

class _SupervisorTripsScreenState extends State<SupervisorTripsScreen> {
  _TripFilter _filter = _TripFilter.all;
  bool _history = false;
  bool _historyVisited = false;
  DateTime? _historyDate;
  int _historyRevision = 0;
  int _historyRefresh = 0;
  final _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _openHistory({DateTime? date}) => setState(() {
        if (_history && date == null) return;
        _history = true;
        if (!_historyVisited || date != null) {
          _historyDate = date;
          _historyRevision++;
        }
        _historyVisited = true;
        _historyRefresh++;
      });

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: SupervisorTheme.background,
      child: SafeArea(
          bottom: false,
          child: BlocBuilder<SupervisorBloc, SupervisorState>(
            builder: (context, state) => Column(children: [
              Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 8, 0),
                  child: Row(children: [
                    Expanded(
                        child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                          const Text('Trips', style: SupervisorText.title),
                          if (!_history && state.updatedAt != null)
                            Text(
                                'Updated ${DateFormat('HH:mm').format(state.updatedAt!.toLocal())}',
                                style: SupervisorText.caption),
                        ])),
                    SizedBox(
                      width: SupervisorTheme.minTap,
                      height: SupervisorTheme.minTap,
                      child: state.refreshing && !_history
                          ? const Center(
                              child: SizedBox(
                                width: 20,
                                height: 20,
                                child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: SupervisorTheme.accent),
                              ),
                            )
                          : IconButton(
                              tooltip: 'Refresh trips',
                              onPressed: () {
                                if (_history) {
                                  setState(() => _historyRefresh++);
                                } else {
                                  context.read<SupervisorBloc>().refresh();
                                }
                              },
                              icon: const Icon(Icons.refresh_rounded,
                                  color: SupervisorTheme.strongText)),
                    ),
                  ])),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
                child: SSegmented<bool>(
                  selected: _history,
                  onChanged: (h) => h
                      ? _openHistory()
                      : setState(() => _history = false),
                  segments: [
                    SSegment(false, 'Active',
                        count: state.activeTrips.length),
                    const SSegment(true, 'History'),
                  ],
                ),
              ),
              Expanded(
                  child: IndexedStack(index: _history ? 1 : 0, children: [
                _active(context, state),
                if (_historyVisited)
                  SupervisorHistoryScreen(
                    key: ValueKey(_historyRevision),
                    embedded: true,
                    initialDate: _historyDate,
                    refreshRevision: _historyRefresh,
                    serviceDate: state.workbench?.serviceDate,
                  )
                else
                  const SizedBox.shrink(),
              ])),
            ]),
          )),
    );
  }

  Widget _active(BuildContext context, SupervisorState state) {
    if (state.workbench == null) {
      if (state.status == SupervisorStatus.failure) {
        return Center(
          child: SEmpty.error(
              message: friendlyError(state.errorMessage ?? '',
                  fallback: 'Could not load trips.'),
              onAction: () => context.read<SupervisorBloc>().refresh()),
        );
      }
      return const SLoading();
    }
    final board = state.workbench!;
    final active = state.activeTrips;
    final attention = active
        .where((a) => a.attentionLabels(board.serverNow).isNotEmpty)
        .toList();
    final query = _search.text.trim().toLowerCase();
    final visible = active.where((a) {
      final matches = switch (_filter) {
        _TripFilter.all => true,
        _TripFilter.running => a.isInProgress,
        _TripFilter.scheduled => a.isScheduled,
        _TripFilter.attention => attention.contains(a),
      };
      return matches &&
          (query.isEmpty ||
              '${a.uniqueId} ${a.tripCode} ${a.areaName} ${a.vehicleNo} ${a.driverName}'
                  .toLowerCase()
                  .contains(query));
    }).toList();
    final earlier = visible.where((a) => !board.isToday(a)).toList();
    final running =
        visible.where((a) => board.isToday(a) && a.isInProgress).toList();
    final scheduled =
        visible.where((a) => board.isToday(a) && !a.isInProgress).toList();
    int compare(SupervisorAssignment a, SupervisorAssignment b) {
      final priority = (a.attentionLabels(board.serverNow).isEmpty ? 1 : 0)
          .compareTo(b.attentionLabels(board.serverNow).isEmpty ? 1 : 0);
      if (priority != 0) return priority;
      final byDate = a.tripDate!.compareTo(b.tripDate!);
      if (byDate != 0) return byDate;
      final byTime = a.scheduledTime.compareTo(b.scheduledTime);
      return byTime != 0 ? byTime : a.uniqueId.compareTo(b.uniqueId);
    }

    earlier.sort(compare);
    running.sort(compare);
    scheduled.sort(compare);

    return RefreshIndicator(
      onRefresh: () => context.read<SupervisorBloc>().refresh(),
      color: SupervisorTheme.accent,
      child: ListView(
          key: const PageStorageKey('supervisor-active-trips'),
          physics: const AlwaysScrollableScrollPhysics(),
          padding: EdgeInsets.fromLTRB(16, 0, 16,
              kSupervisorNavBarHeight + MediaQuery.viewPaddingOf(context).bottom + 24),
          children: [
            if (state.errorMessage != null)
              _notice(
                  friendlyError(state.errorMessage!,
                      fallback: 'Showing the last update — refresh failed.'),
                  Icons.cloud_off_rounded,
                  SupervisorTone.problem),
            if (state.attentionError != null)
              _notice(
                  friendlyError(state.attentionError!,
                      fallback: 'Some decisions could not be checked.'),
                  Icons.sync_problem_rounded,
                  SupervisorTone.waiting),
            if (state.pendingRetripRequests.isNotEmpty)
              SupervisorRetripRequestsPanel(
                requests: state.pendingRetripRequests,
                onReview: (request) async {
                  await SupervisorRetripReviewScreen.push(context, request);
                  if (context.mounted) {
                    await context.read<SupervisorBloc>().refresh();
                  }
                },
              ),
            if (state.pendingBreakdowns.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: SBanner(
                  tone: SupervisorTone.problem,
                  icon: Icons.car_crash_outlined,
                  title: state.pendingBreakdowns.length == 1
                      ? 'Breakdown needs review'
                      : '${state.pendingBreakdowns.length} breakdowns need review',
                  message: 'Approve a replacement so the route can continue.',
                  actionLabel: 'Review',
                  onAction: () async {
                    await Navigator.of(context).push(MaterialPageRoute(
                        builder: (_) => const SupervisorBreakdownsScreen()));
                    if (context.mounted) {
                      await context.read<SupervisorBloc>().refresh();
                    }
                  },
                ),
              ),
            _summary(board, state),
            if (active.isNotEmpty) ...[
              const SizedBox(height: 12),
              SSearchField(
                controller: _search,
                hint: 'Search trip, vehicle, driver or area',
                onChanged: (_) => setState(() {}),
              ),
              const SizedBox(height: 10),
              SFilterChips<_TripFilter>(
                selected: _filter,
                onChanged: (f) => setState(() => _filter = f),
                segments: [
                  SSegment(_TripFilter.all, 'All', count: active.length),
                  SSegment(_TripFilter.running, 'Running',
                      count: active.where((a) => a.isInProgress).length),
                  SSegment(_TripFilter.scheduled, 'Not started',
                      count: active.where((a) => a.isScheduled).length),
                  SSegment(_TripFilter.attention, 'Needs attention',
                      count: attention.length),
                ],
              ),
            ],
            if (active.isEmpty)
              _empty(state)
            else if (visible.isEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 16),
                child: SCard(
                  child: SEmpty(
                    icon: Icons.filter_alt_off_outlined,
                    title: _filter == _TripFilter.running && query.isEmpty
                        ? 'No trips running right now'
                        : _filter == _TripFilter.attention && query.isEmpty
                            ? 'Nothing needs attention'
                            : 'No trips match these filters',
                    actionLabel: 'Show all remaining trips',
                    onAction: () => setState(() {
                      _filter = _TripFilter.all;
                      _search.clear();
                    }),
                  ),
                ),
              ),
            ..._group('From earlier days', earlier, state,
                SupervisorTheme.warning),
            ..._group('Running now', running, state, SupervisorTheme.info),
            ..._group('Not started', scheduled, state, SupervisorTheme.neutral),
          ]),
    );
  }

  Widget _summary(SupervisorTripWorkbench board, SupervisorState state) {
    final cancelled = board.today.where((a) => a.isCancelled).length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SSectionHeader(
          title: 'Today',
          subtitle: DateFormat('EEEE, d MMMM').format(board.serviceDate),
        ),
        SStatRow(children: [
          SStatTile(value: '${board.today.length}', label: 'Planned'),
          SStatTile(
              value: '${state.completed.length}',
              label: 'Done',
              color: SupervisorTheme.success),
          SStatTile(
              value: '${board.today.where((a) => a.isRemaining).length}',
              label: 'Remaining',
              color: SupervisorTheme.info),
          SStatTile(
              value: '$cancelled',
              label: 'Cancelled',
              color: cancelled > 0
                  ? SupervisorTheme.danger
                  : SupervisorTheme.neutral),
        ]),
        if (state.carriedOver.isNotEmpty) ...[
          const SizedBox(height: 10),
          SBanner(
            tone: SupervisorTone.waiting,
            icon: Icons.history_toggle_off_rounded,
            message: state.carriedOver.length == 1
                ? '1 trip from an earlier day is still open'
                : '${state.carriedOver.length} trips from earlier days are still open',
          ),
        ],
      ],
    );
  }

  Widget _notice(String message, IconData icon, SupervisorTone tone) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: SBanner(message: message, icon: icon, tone: tone),
      );

  Widget _empty(SupervisorState state) {
    final today = state.assignments;
    final allCompleted = today.isNotEmpty && today.every((a) => a.isCompleted);
    final safeSuccess = allCompleted &&
        !state.hasOutstandingDecisions &&
        state.errorMessage == null;
    final title = state.hasOutstandingDecisions || state.errorMessage != null
        ? 'No active trips in the last update'
        : allCompleted
            ? 'All today’s trips completed'
            : today.isEmpty
                ? 'No trips scheduled today'
                : 'No remaining trips';
    return Padding(
      padding: const EdgeInsets.only(top: 16),
      child: SCard(
        child: SEmpty(
          icon: safeSuccess ? Icons.task_alt_rounded : Icons.route_outlined,
          tone: safeSuccess ? SupervisorTone.done : null,
          title: title,
          message: state.hasOutstandingDecisions
              ? 'Check the decisions and update notices above.'
              : today.isEmpty
                  ? 'New assignments will appear here when they are scheduled.'
                  : '${state.completed.length} completed · ${today.where((a) => a.isCancelled).length} cancelled',
          actionLabel:
              today.isEmpty ? 'View trip history' : 'View today’s history',
          onAction: () => _openHistory(
              date: today.isEmpty ? null : state.workbench!.serviceDate),
        ),
      ),
    );
  }

  List<Widget> _group(String title, List<SupervisorAssignment> items,
          SupervisorState state, Color dot) =>
      items.isEmpty
          ? []
          : [
              Padding(
                  padding: const EdgeInsets.only(top: 14),
                  child: SSectionHeader(
                    title: title,
                    count: items.length,
                    trailing: Container(
                      width: 10,
                      height: 10,
                      decoration:
                          BoxDecoration(color: dot, shape: BoxShape.circle),
                    ),
                  )),
              for (final a in items)
                Padding(
                    key: ValueKey(a.uniqueId),
                    padding: const EdgeInsets.only(bottom: 12),
                    child: SupervisorAssignmentCard(
                      assignment: a,
                      serverNow: state.workbench!.serverNow,
                      onTap: () =>
                          SupervisorAssignmentDetailSheet.show(context, a),
                      onNavigate: a.isInProgress
                          ? () => Navigator.of(context).push(MaterialPageRoute(
                              builder: (_) => SupervisorTripMapScreen(
                                  assignmentId: a.uniqueId,
                                  title: a.areaName,
                                  driverName: a.driverName,
                                  vehicleNo: a.vehicleNo,
                                  tripDate: a.tripDate)))
                          : null,
                      onAlertHandled: () =>
                          context.read<SupervisorBloc>().refresh(),
                      onActions: () async {
                        await SupervisorTripActionsSheet.show(context,
                            assignmentId: a.uniqueId, assignment: a);
                        if (mounted) {
                          await context.read<SupervisorBloc>().refresh();
                        }
                      },
                    )),
            ];
}
