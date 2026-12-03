import 'dart:async';

import 'package:flutter/material.dart';

import 'package:iwms_private_app/data/models/trip_retrip_models.dart';
import 'package:iwms_private_app/modules/module5_supervisor/presentation/widgets/kit/kit.dart';

/// Pinned above the Trips filters — a driver is parked waiting on this
/// decision, so a pending Re-Trip request stays visible whatever filter is
/// active. Amber card: header with count, then one row per request with the
/// area, stops left, a live expiry countdown, the driver's reason, who asked,
/// and a Review button.
class SupervisorRetripRequestsPanel extends StatelessWidget {
  const SupervisorRetripRequestsPanel({
    super.key,
    required this.requests,
    required this.onReview,
  });

  final List<TripRetripRequest> requests;
  final ValueChanged<TripRetripRequest> onReview;

  @override
  Widget build(BuildContext context) {
    if (requests.isEmpty) return const SizedBox.shrink();
    final count = requests.length;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: SCard(
        padding: EdgeInsets.zero,
        edgeColor: SupervisorTheme.warning,
        borderColor: SupervisorTheme.warning.withValues(alpha: 0.35),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              color: SupervisorTheme.warningSoft,
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
              child: Row(
                children: [
                  const Icon(Icons.hourglass_top_rounded,
                      size: 20, color: SupervisorTheme.warning),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      count == 1
                          ? 'Re-trip request needs your decision'
                          : '$count re-trip requests need your decision',
                      style: SupervisorText.label.copyWith(
                          fontSize: 15, fontWeight: FontWeight.w700),
                    ),
                  ),
                ],
              ),
            ),
            for (final (i, r) in requests.indexed) ...[
              if (i > 0)
                const Divider(
                    height: 1, indent: 14, color: SupervisorTheme.hairline),
              _RetripRow(request: r, onReview: () => onReview(r)),
            ],
          ],
        ),
      ),
    );
  }
}

class _RetripRow extends StatelessWidget {
  const _RetripRow({required this.request, required this.onReview});

  final TripRetripRequest request;
  final VoidCallback onReview;

  @override
  Widget build(BuildContext context) {
    final pending = request.livePendingBins.isNotEmpty ||
            request.livePendingHouseholds.isNotEmpty
        ? request.livePendingBins.length + request.livePendingHouseholds.length
        : request.pendingTotal;
    final kind = request.livePendingBins.isNotEmpty &&
            request.livePendingHouseholds.isNotEmpty
        ? 'Stops'
        : (request.isHousehold ? 'Households' : 'Collection points');

    return InkWell(
      onTap: onReview,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    request.areaName.isEmpty
                        ? request.assignmentUniqueId
                        : request.areaName,
                    style: SupervisorText.heading.copyWith(fontSize: 17),
                  ),
                ),
                SPill(
                  label: '$pending left',
                  color: SupervisorTheme.warning,
                  soft: SupervisorTheme.warningSoft,
                ),
              ],
            ),
            const SizedBox(height: 4),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(kind, style: SupervisorText.caption.copyWith(fontSize: 14)),
                if (request.vehicleNo.isNotEmpty) SPlateChip(request.vehicleNo),
              ],
            ),
            if (request.expiresAt != null) ...[
              const SizedBox(height: 8),
              _RetripDeadline(request: request),
            ],
            if (request.reason.isNotEmpty) ...[
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: const BoxDecoration(
                  color: SupervisorTheme.surfaceMuted,
                  borderRadius: SupervisorTheme.controlRadius,
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(Icons.format_quote_rounded,
                        size: 18, color: SupervisorTheme.mutedText),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(request.reason,
                          style: SupervisorText.body.copyWith(fontSize: 15)),
                    ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 10),
            Row(
              children: [
                if (request.requestedByName.isNotEmpty) ...[
                  const Icon(Icons.person_outline_rounded,
                      size: 18, color: SupervisorTheme.mutedText),
                  const SizedBox(width: 4),
                  Expanded(
                    child: Text(request.requestedByName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: SupervisorText.caption.copyWith(fontSize: 14)),
                  ),
                ] else
                  const Spacer(),
                SPrimaryButton(
                  label: 'Review',
                  icon: Icons.arrow_forward_rounded,
                  color: SupervisorTheme.warning,
                  onPressed: onReview,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// "Expires in 6m" — ticks every 15 s, turns red under 10 minutes.
class _RetripDeadline extends StatefulWidget {
  const _RetripDeadline({required this.request});

  final TripRetripRequest request;

  @override
  State<_RetripDeadline> createState() => _RetripDeadlineState();
}

class _RetripDeadlineState extends State<_RetripDeadline> {
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 15), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final remaining = widget.request.remaining();
    final urgent = remaining != null && remaining.inMinutes < 10;
    final tone = urgent ? SupervisorTone.problem : SupervisorTone.waiting;
    return SPill(
      label: widget.request.expiryLabel(),
      icon: Icons.timer_outlined,
      color: tone.color,
      soft: tone.soft,
    );
  }
}
