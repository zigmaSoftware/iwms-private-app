import 'dart:async';

import 'package:flutter/material.dart';

import 'package:iwms_private_app/data/models/trip_retrip_models.dart';
import 'package:iwms_private_app/data/repositories/trip_retrip_repository.dart';
import 'package:iwms_private_app/modules/module5_supervisor/presentation/screens/supervisor_retrip_review_screen.dart';
import 'package:iwms_private_app/modules/module5_supervisor/presentation/widgets/kit/kit.dart';

/// Re-Trip requests awaiting (or already given) this supervisor's decision —
/// raised when a driver ends a trip early with stops still pending (see
/// `trip_lifecycle_control.dart` on the driver side and
/// `app/services/retrip_service.py` on the backend). Reachable from the
/// Dashboard's "Re-Trips" quick-action tile; tapping a card pushes
/// [SupervisorRetripReviewScreen], the same decision flow the Trips screen's
/// pinned panel opens.
///
/// Deliberately separate from [SupervisorBreakdownsScreen] — a Re-Trip
/// request and a vehicle breakdown report are different features that just
/// happen to share the same approve/reject shape.
class SupervisorRetripRequestsScreen extends StatefulWidget {
  const SupervisorRetripRequestsScreen({super.key});

  @override
  State<SupervisorRetripRequestsScreen> createState() =>
      _SupervisorRetripRequestsScreenState();
}

class _SupervisorRetripRequestsScreenState
    extends State<SupervisorRetripRequestsScreen> {
  final TripRetripRepository _repo = TripRetripRepository();

  bool _loading = true;
  String? _error;
  List<TripRetripRequest> _requests = const [];
  Timer? _deadlineTimer;

  /// '' = all; otherwise Pending / Approved / Rejected / Expired.
  String _status = 'Pending';

  @override
  void initState() {
    super.initState();
    _load();
    _deadlineTimer = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _deadlineTimer?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final requests = await _repo.fetchRequests(status: '');
      if (!mounted) return;
      setState(() {
        _requests = requests;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = friendlyError(e, fallback: 'Could not load re-trip requests.');
        _loading = false;
      });
    }
  }

  Future<void> _openReview(TripRetripRequest r) async {
    final result = await SupervisorRetripReviewScreen.push(context, r);
    if (result == true) await _load();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: SupervisorTheme.background,
      appBar: SAppBar.adaptive(
        context,
        title: 'Re-trip requests',
        subtitle: 'Drivers asking to finish a route on another trip',
      ),
      body: _body(),
    );
  }

  int _count(String status) => status.isEmpty
      ? _requests.length
      : _requests
          .where((r) => r.status.toLowerCase() == status.toLowerCase())
          .length;

  Widget _body() {
    if (_loading) return const SLoading();
    if (_error != null) {
      return Center(child: SEmpty.error(message: _error!, onAction: _load));
    }
    final shown = _status.isEmpty
        ? _requests
        : _requests
            .where((r) => r.status.toLowerCase() == _status.toLowerCase())
            .toList();
    return RefreshIndicator(
      color: SupervisorTheme.accent,
      onRefresh: _load,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.fromLTRB(
            16, 12, 16, 24 + MediaQuery.viewPaddingOf(context).bottom),
        children: [
          SFilterChips<String>(
            selected: _status,
            onChanged: (v) => setState(() => _status = v),
            segments: [
              for (final st in const [
                'Pending',
                'Approved',
                'Rejected',
                'Expired',
                ''
              ])
                SSegment(st, st.isEmpty ? 'All' : st, count: _count(st)),
            ],
          ),
          const SizedBox(height: 12),
          if (shown.isEmpty)
            SCard(
              child: SEmpty(
                icon: Icons.published_with_changes_rounded,
                title: _status == 'Pending'
                    ? 'No re-trip requests waiting'
                    : 'No re-trip requests here',
                tone: _status == 'Pending' ? SupervisorTone.done : null,
              ),
            )
          else
            for (final r in shown)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: _RetripCard(request: r, onTap: () => _openReview(r)),
              ),
        ],
      ),
    );
  }
}

class _RetripCard extends StatelessWidget {
  const _RetripCard({required this.request, required this.onTap});

  final TripRetripRequest request;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final r = request;
    final tone = SupervisorStatuses.toneOf(r.status);
    final expired = r.isExpired || r.isLocallyExpired;
    return SCard(
      onTap: onTap,
      edgeColor: tone.color,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  r.areaName.isEmpty ? r.assignmentUniqueId : r.areaName,
                  style: SupervisorText.heading.copyWith(fontSize: 17),
                ),
              ),
              SStatusPill(r.status),
            ],
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (r.vehicleNo.isNotEmpty) SPlateChip(r.vehicleNo),
              SInfoChip(
                  icon: Icons.place_outlined,
                  label:
                      '${r.pendingTotal} stop${r.pendingTotal == 1 ? '' : 's'} left'),
              if (r.isPending && r.expiryLabel().isNotEmpty)
                SPill(
                  label: r.expiryLabel(),
                  icon: Icons.timer_outlined,
                  color: expired
                      ? SupervisorTheme.danger
                      : SupervisorTheme.warning,
                  soft: expired
                      ? SupervisorTheme.dangerSoft
                      : SupervisorTheme.warningSoft,
                ),
            ],
          ),
          if (r.reason.isNotEmpty) ...[
            const SizedBox(height: 10),
            Text('“${r.reason}”',
                style: SupervisorText.body.copyWith(fontSize: 15)),
          ],
          if (r.requestedByName.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text('Requested by ${r.requestedByName}',
                style: SupervisorText.caption),
          ],
          if (!r.isPending && r.reviewRemarks.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text('Remarks: ${r.reviewRemarks}',
                style: SupervisorText.caption
                    .copyWith(color: SupervisorTheme.strongText)),
          ],
          if (r.isPending) ...[
            const SizedBox(height: 10),
            const Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                Text('Review',
                    style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: SupervisorTheme.accent)),
                Icon(Icons.chevron_right_rounded,
                    color: SupervisorTheme.accent),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
