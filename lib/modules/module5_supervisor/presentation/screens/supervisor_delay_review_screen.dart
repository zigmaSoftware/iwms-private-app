import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import 'package:iwms_private_app/data/repositories/trip_delay_repository.dart';
import 'package:iwms_private_app/core/ui/app_flash.dart';
import 'package:iwms_private_app/modules/module5_supervisor/presentation/widgets/kit/kit.dart';
import 'package:iwms_private_app/modules/module5_supervisor/presentation/widgets/supervisor_photo_viewer.dart';

/// One driver-reported delay: the evidence photo, what happened, and the
/// supervisor's response — Acknowledge (seen, trip carries on) and Resolve
/// (the delay is over). Opened from a trip card's alerts sheet.
///
/// Pops `true` when the report's status changed.
class SupervisorDelayReviewScreen extends StatefulWidget {
  const SupervisorDelayReviewScreen({
    super.key,
    required this.reportId,
    this.repository,
  });

  final String reportId;
  final TripDelayRepository? repository;

  static Future<bool?> push(BuildContext context, String reportId) =>
      Navigator.of(context).push<bool>(MaterialPageRoute(
          builder: (_) => SupervisorDelayReviewScreen(reportId: reportId)));

  @override
  State<SupervisorDelayReviewScreen> createState() =>
      _SupervisorDelayReviewScreenState();
}

class _SupervisorDelayReviewScreenState
    extends State<SupervisorDelayReviewScreen> {
  late final TripDelayRepository _repo =
      widget.repository ?? TripDelayRepository();
  final _remarks = TextEditingController();
  TripDelayReport? _report;
  String? _error;
  bool _busy = false;
  bool _changed = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _remarks.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() => _error = null);
    try {
      final report = await _repo.fetchReport(widget.reportId);
      if (mounted) setState(() => _report = report);
    } catch (e) {
      if (mounted) {
        setState(() => _error =
            friendlyError(e, fallback: 'Could not load this delay report.'));
      }
    }
  }

  Future<void> _act(bool resolve) async {
    setState(() => _busy = true);
    try {
      final report = resolve
          ? await _repo.resolve(widget.reportId, remarks: _remarks.text)
          : await _repo.acknowledge(widget.reportId, remarks: _remarks.text);
      if (!mounted) return;
      _changed = true;
      _remarks.clear();
      setState(() => _report = report);
      AppFlash.success(
          context, resolve ? 'Delay resolved.' : 'Delay acknowledged.');
    } catch (e) {
      if (!mounted) return;
      AppFlash.error(context,
          friendlyError(e, fallback: 'Could not update the delay report.'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final r = _report;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) Navigator.of(context).pop(_changed);
      },
      child: Scaffold(
        backgroundColor: SupervisorTheme.background,
        appBar: SAppBar(
          title: 'Driver delay',
          subtitle: r == null || r.vehicleNo.isEmpty ? null : r.vehicleNo,
        ),
        body: _body(),
        bottomNavigationBar: r == null || r.isResolved || _error != null
            ? null
            : _actionBar(r),
      ),
    );
  }

  Widget _actionBar(TripDelayReport r) {
    return Container(
      decoration: const BoxDecoration(
        color: SupervisorTheme.surface,
        border: Border(top: BorderSide(color: SupervisorTheme.hairline)),
      ),
      padding: EdgeInsets.fromLTRB(
          16, 12, 16, 12 + MediaQuery.viewPaddingOf(context).bottom),
      child: Row(children: [
        if (r.isReported) ...[
          Expanded(
            child: SSecondaryButton(
              label: 'Acknowledge',
              icon: Icons.visibility_outlined,
              expand: true,
              onPressed: _busy ? null : () => _act(false),
            ),
          ),
          const SizedBox(width: 10),
        ],
        Expanded(
          child: SPrimaryButton(
            label: 'Mark resolved',
            icon: Icons.check_circle_outline_rounded,
            color: SupervisorTheme.success,
            expand: true,
            busy: _busy,
            onPressed: _busy ? null : () => _act(true),
          ),
        ),
      ]),
    );
  }

  Widget _body() {
    if (_error != null) {
      return Center(child: SEmpty.error(message: _error!, onAction: _load));
    }
    final r = _report;
    if (r == null) return const SLoading();
    final (tone, statusText) = r.isResolved
        ? (SupervisorTone.done, 'Resolved')
        : r.isReported
            ? (SupervisorTone.waiting, 'Awaiting your response')
            : (SupervisorTone.running, 'Acknowledged');
    final when = r.reportedAt == null
        ? ''
        : DateFormat('d MMM, HH:mm').format(r.reportedAt!);
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
      children: [
        if (r.imageUrl != null) ...[
          Semantics(
            button: true,
            label: 'View evidence photo',
            child: GestureDetector(
              onTap: () => showSupervisorPhoto(context, r.imageUrl!),
              child: ClipRRect(
                borderRadius: SupervisorTheme.cardRadius,
                child: AspectRatio(
                  aspectRatio: 4 / 3,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      Image.network(
                        r.imageUrl!,
                        fit: BoxFit.cover,
                        errorBuilder: (_, __, ___) => Container(
                          color: SupervisorTheme.surfaceMuted,
                          child: const Icon(Icons.broken_image_outlined,
                              size: 40, color: SupervisorTheme.mutedText),
                        ),
                      ),
                      Positioned(
                        right: 10,
                        bottom: 10,
                        child: SPill(
                          label: 'Tap to enlarge',
                          icon: Icons.zoom_out_map_rounded,
                          color: Colors.white,
                          soft: Colors.black.withValues(alpha: 0.55),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 16),
        ],
        SCard(
          edgeColor: tone.color,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Text(
                        r.reason.isEmpty ? 'Delay reported' : r.reason,
                        style: SupervisorText.title.copyWith(fontSize: 20)),
                  ),
                  const SizedBox(width: 8),
                  SPill(
                      label: statusText,
                      icon: tone.icon,
                      color: tone.color,
                      soft: tone.soft),
                ],
              ),
              if (r.reportedBy.isNotEmpty || when.isNotEmpty) ...[
                const SizedBox(height: 4),
                Text(
                  [
                    if (r.reportedBy.isNotEmpty) r.reportedBy,
                    if (when.isNotEmpty) when,
                  ].join(' · '),
                  style: SupervisorText.caption.copyWith(fontSize: 14),
                ),
              ],
              const SizedBox(height: 12),
              if (r.estimatedMinutes != null)
                SKeyValueRow(
                    icon: Icons.timer_outlined,
                    label: 'Expected delay',
                    value: 'About ${r.estimatedMinutes} min'),
              if (r.vehicleNo.isNotEmpty)
                SKeyValueRow(
                    icon: Icons.local_shipping_outlined,
                    label: 'Vehicle',
                    value: r.vehicleNo),
              if (r.location.isNotEmpty)
                SKeyValueRow(
                    icon: Icons.place_outlined,
                    label: 'Location',
                    value: r.location),
            ],
          ),
        ),
        if (r.remarks.isNotEmpty) ...[
          const SizedBox(height: 12),
          SBanner(
            tone: SupervisorTone.neutral,
            icon: Icons.format_quote_rounded,
            title: 'Driver says',
            message: r.remarks,
          ),
        ],
        if (r.supervisorRemarks.isNotEmpty) ...[
          const SizedBox(height: 12),
          SBanner(
            tone: SupervisorTone.running,
            icon: Icons.reply_rounded,
            title: 'Your note',
            message: r.supervisorRemarks,
          ),
        ],
        if (!r.isResolved) ...[
          const SizedBox(height: 16),
          const SSectionHeader(title: 'Reply'),
          TextField(
            controller: _remarks,
            maxLines: 3,
            minLines: 2,
            maxLength: 500,
            enabled: !_busy,
            style: SupervisorTheme.inputTextStyle,
            decoration: SupervisorTheme.inputDecoration(
                'Note for the driver (optional)'),
          ),
        ] else ...[
          const SizedBox(height: 16),
          const SBanner(
            tone: SupervisorTone.done,
            message: 'This delay is resolved. No further action needed.',
          ),
        ],
      ],
    );
  }
}
