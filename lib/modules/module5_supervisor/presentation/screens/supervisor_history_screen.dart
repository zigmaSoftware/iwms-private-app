import 'dart:async';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import 'package:iwms_private_app/core/di.dart';
import '../../data/supervisor_models.dart';
import '../../data/supervisor_repository.dart';
import '../widgets/kit/kit.dart';
import '../widgets/supervisor_animated_nav_bar.dart';
import '../widgets/supervisor_assignment_card.dart';
import '../widgets/supervisor_assignment_detail_sheet.dart';

/// Assignment-based history includes completed/cancelled trips with no log.
/// Query filters and pagination run on the server across the whole result set.
///
/// Layout: debounced search, Today / Yesterday / 7 days / Custom, outcome and
/// Re-trips / Exceptions chips, a result count, cards grouped under date
/// headers, and automatic "load more" near the end (button kept as fallback).
class SupervisorHistoryScreen extends StatefulWidget {
  const SupervisorHistoryScreen(
      {super.key,
      this.embedded = false,
      this.initialDate,
      this.serviceDate,
      this.repository,
      this.refreshRevision = 0});
  final bool embedded;
  final DateTime? initialDate;
  final DateTime? serviceDate;
  final SupervisorRepository? repository;
  final int refreshRevision;
  @override
  State<SupervisorHistoryScreen> createState() =>
      _SupervisorHistoryScreenState();
}

enum _Preset { today, yesterday, week, custom }

class _SupervisorHistoryScreenState extends State<SupervisorHistoryScreen>
    with WidgetsBindingObserver {
  late final SupervisorRepository _repo =
      widget.repository ?? getIt<SupervisorRepository>();
  final _search = TextEditingController();
  final _scroll = ScrollController();
  Timer? _debounce;
  int _generation = 0;
  bool _loading = true;
  bool _loadingMore = false;
  bool _hasMore = false;
  bool _failedMore = false;
  String? _error;
  List<SupervisorAssignment> _items = [];
  int _count = 0;
  int _offset = 0;
  DateTime? _serviceDate;
  DateTime? _from;
  DateTime? _to;
  String? _status;
  bool _retripOnly = false;
  bool _exceptionsOnly = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _serviceDate = widget.serviceDate;
    _from =
        widget.initialDate ?? _serviceDate?.subtract(const Duration(days: 6));
    _to = widget.initialDate ?? _serviceDate;
    _scroll.addListener(_onScroll);
    _load();
  }

  /// Fetch the next page when the user nears the end.
  void _onScroll() {
    if (!_scroll.hasClients || !_hasMore || _loadingMore || _loading) return;
    if (_error != null) return; // the Retry button handles failures
    if (_scroll.position.extentAfter < 600) _load(more: true);
  }

  bool _sameDay(DateTime? a, DateTime? b) =>
      a != null &&
      b != null &&
      a.year == b.year &&
      a.month == b.month &&
      a.day == b.day;

  _Preset get _preset {
    final sd = _serviceDate;
    if (sd == null || _from == null || _to == null) return _Preset.week;
    final yesterday = sd.subtract(const Duration(days: 1));
    if (_sameDay(_from, sd) && _sameDay(_to, sd)) return _Preset.today;
    if (_sameDay(_from, yesterday) && _sameDay(_to, yesterday)) {
      return _Preset.yesterday;
    }
    if (_sameDay(_to, sd) &&
        _sameDay(_from, sd.subtract(const Duration(days: 6)))) {
      return _Preset.week;
    }
    return _Preset.custom;
  }

  void _setPreset(_Preset p) {
    switch (p) {
      case _Preset.today:
        _range(1);
      case _Preset.yesterday:
        _range(1, yesterday: true);
      case _Preset.week:
        _range(7);
      case _Preset.custom:
        _dateRange();
    }
  }

  void _resetFilters() {
    setState(() {
      _status = null;
      _retripOnly = false;
      _exceptionsOnly = false;
      _search.clear();
    });
    _range(7);
  }

  @override
  void didUpdateWidget(covariant SupervisorHistoryScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.refreshRevision != widget.refreshRevision) _load();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _debounce?.cancel();
    _search.dispose();
    _scroll.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && !widget.embedded) _load();
  }

  Future<void> _load({bool more = false}) async {
    if (more && (_loading || _loadingMore || !_hasMore)) return;
    final generation = more ? _generation : ++_generation;
    setState(() {
      _error = null;
      if (more) {
        _loadingMore = true;
      } else {
        _loading = true;
        _loadingMore = false;
      }
    });
    try {
      final page = await _repo.fetchTripHistoryPage(
          from: _from,
          to: _to,
          status: _status,
          search: _search.text,
          retripOnly: _retripOnly,
          exceptionsOnly: _exceptionsOnly,
          offset: more ? _offset : 0);
      if (!mounted || generation != _generation) return;
      setState(() {
        _serviceDate = page.serviceDate;
        _from ??= page.serviceDate.subtract(const Duration(days: 6));
        _to ??= page.serviceDate;
        final merged = <String, SupervisorAssignment>{
          if (more)
            for (final a in _items) a.uniqueId: a,
          for (final a in page.items) a.uniqueId: a,
        };
        _items = merged.values.toList();
        _count = page.count;
        _offset = (more ? _offset : 0) + page.items.length;
        _hasMore = page.hasMore && page.items.isNotEmpty;
        _failedMore = false;
        _loading = false;
        _loadingMore = false;
      });
    } catch (e) {
      if (!mounted || generation != _generation) return;
      setState(() {
        _loading = false;
        _loadingMore = false;
        _failedMore = more;
        _error = e is SupervisorException && e.code == 'FORBIDDEN'
            ? 'You do not have access to trip history.'
            : 'Could not load trip history. Please retry.';
        if (e is SupervisorException && e.code == 'FORBIDDEN') _items = [];
      });
    }
  }

  void _filterChanged() {
    _debounce?.cancel();
    // Immediately invalidate responses for the previous filters.
    _generation++;
    setState(() {
      _items = [];
      _offset = 0;
      _count = 0;
      _hasMore = false;
    });
    if (_scroll.hasClients) _scroll.jumpTo(0);
    _load();
  }

  Future<void> _dateRange() async {
    if (_serviceDate == null) return;
    final picked = await showDateRangePicker(
        context: context,
        firstDate: DateTime(2000),
        lastDate: _serviceDate!,
        initialDateRange: DateTimeRange(start: _from!, end: _to!));
    if (picked == null || !mounted) return;
    setState(() {
      _from = picked.start;
      _to = picked.end;
    });
    _filterChanged();
  }

  void _range(int days, {bool yesterday = false}) {
    if (_serviceDate == null) return;
    setState(() {
      _to = _serviceDate!.subtract(Duration(days: yesterday ? 1 : 0));
      _from = _to!.subtract(Duration(days: days - 1));
    });
    _filterChanged();
  }

  void _onSearch(String _) {
    _debounce?.cancel();
    _generation++;
    setState(() {
      _items = [];
      _count = 0;
      _loading = true;
    });
    _debounce = Timer(const Duration(milliseconds: 350), _filterChanged);
  }

  @override
  Widget build(BuildContext context) {
    final ready = _serviceDate != null;
    final bottomPad = widget.embedded
        ? kSupervisorNavBarHeight + MediaQuery.viewPaddingOf(context).bottom + 24
        : MediaQuery.viewPaddingOf(context).bottom + 24;
    final body = RefreshIndicator(
        color: SupervisorTheme.accent,
        onRefresh: _load,
        child: CustomScrollView(
            controller: _scroll,
            physics: const AlwaysScrollableScrollPhysics(),
            slivers: [
              SliverToBoxAdapter(
                  child: Padding(
                      padding: EdgeInsets.fromLTRB(
                          16, widget.embedded ? 0 : 12, 16, 4),
                      child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            SSearchField(
                              controller: _search,
                              hint: 'Search trip, vehicle, driver or area',
                              onChanged: _onSearch,
                            ),
                            const SizedBox(height: 10),
                            IgnorePointer(
                              ignoring: !ready,
                              child: Opacity(
                                opacity: ready ? 1 : 0.5,
                                child: SSegmented<_Preset>(
                                  selected: _preset,
                                  onChanged: _setPreset,
                                  segments: const [
                                    SSegment(_Preset.today, 'Today'),
                                    SSegment(_Preset.yesterday, 'Yesterday'),
                                    SSegment(_Preset.week, '7 days'),
                                    SSegment(_Preset.custom, 'Custom'),
                                  ],
                                ),
                              ),
                            ),
                            if (_from != null && _to != null)
                              Padding(
                                padding: const EdgeInsets.only(top: 8),
                                child: Row(
                                  children: [
                                    const Icon(Icons.date_range_rounded,
                                        size: 18,
                                        color: SupervisorTheme.mutedText),
                                    const SizedBox(width: 6),
                                    Expanded(
                                      child: Text(
                                          _sameDay(_from, _to)
                                              ? DateFormat('EEEE, d MMM yyyy')
                                                  .format(_from!)
                                              : '${DateFormat('d MMM').format(_from!)} – ${DateFormat('d MMM yyyy').format(_to!)}',
                                          style: SupervisorText.caption
                                              .copyWith(fontSize: 14)),
                                    ),
                                  ],
                                ),
                              ),
                            const SizedBox(height: 10),
                            SingleChildScrollView(
                              scrollDirection: Axis.horizontal,
                              child: Row(children: [
                                for (final entry in <String?, String>{
                                  null: 'All outcomes',
                                  'Completed': 'Completed',
                                  'Cancelled': 'Cancelled'
                                }.entries) ...[
                                  SToggleChip(
                                      label: entry.value,
                                      selected: _status == entry.key,
                                      onTap: () {
                                        setState(() => _status = entry.key);
                                        _filterChanged();
                                      }),
                                  const SizedBox(width: 8),
                                ],
                                SToggleChip(
                                    label: 'Re-trips',
                                    icon: Icons.replay_rounded,
                                    selected: _retripOnly,
                                    onTap: () {
                                      setState(
                                          () => _retripOnly = !_retripOnly);
                                      _filterChanged();
                                    }),
                                const SizedBox(width: 8),
                                SToggleChip(
                                    label: 'With exceptions',
                                    icon: Icons.report_gmailerrorred_rounded,
                                    selected: _exceptionsOnly,
                                    onTap: () {
                                      setState(() =>
                                          _exceptionsOnly = !_exceptionsOnly);
                                      _filterChanged();
                                    }),
                              ]),
                            ),
                            if (!_loading)
                              Padding(
                                padding: const EdgeInsets.only(top: 12),
                                child: Text(
                                    _count == 1 ? '1 trip' : '$_count trips',
                                    style: SupervisorText.label),
                              ),
                          ]))),
              if (_loading)
                const SliverToBoxAdapter(child: SLoading())
              else ...[
                if (_error != null)
                  SliverToBoxAdapter(
                      child: Padding(
                          padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                          child: SBanner(
                            tone: SupervisorTone.problem,
                            message: _items.isEmpty
                                ? _error!
                                : '$_error Showing previously loaded trips.',
                            actionLabel: 'Retry',
                            onAction: () => _load(more: _failedMore),
                          ))),
                if (_items.isEmpty && _error == null)
                  SliverToBoxAdapter(
                      child: Padding(
                          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                          child: SCard(
                            child: SEmpty(
                              icon: Icons.history_rounded,
                              title: 'No trips found',
                              message:
                                  'No trips match this date range and filters.',
                              actionLabel: 'Reset filters',
                              onAction: _resetFilters,
                            ),
                          ))),
                SliverPadding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    sliver: SliverList(
                        delegate: SliverChildBuilderDelegate((context, index) {
                      final a = _items[index];
                      final date = a.tripDate == null
                          ? 'Date unavailable'
                          : DateFormat('EEEE, d MMM yyyy').format(a.tripDate!);
                      final showDate = index == 0 ||
                          _items[index - 1].tripDate != a.tripDate;
                      return Padding(
                          key: ValueKey(a.uniqueId),
                          padding: const EdgeInsets.only(bottom: 10),
                          child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                if (showDate)
                                  Padding(
                                      padding: const EdgeInsets.only(top: 8),
                                      child: SSectionHeader(title: date)),
                                SupervisorAssignmentCard(
                                    assignment: a,
                                    historical: true,
                                    onTap: () =>
                                        SupervisorAssignmentDetailSheet.show(
                                            context, a)),
                              ]));
                    }, childCount: _items.length))),
                if (_hasMore)
                  SliverToBoxAdapter(
                      child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 16),
                          child: SLoadMore(
                            loading: _loadingMore,
                            label: 'Load more trips',
                            onTap: () => _load(more: true),
                          ))),
              ],
              SliverToBoxAdapter(child: SizedBox(height: bottomPad)),
            ]));
    if (widget.embedded) return body;
    return Scaffold(
        backgroundColor: SupervisorTheme.background,
        appBar: const SAppBar(title: 'Trip history'),
        body: body);
  }
}
