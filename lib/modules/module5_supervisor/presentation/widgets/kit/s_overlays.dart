import 'package:flutter/material.dart';

import 'package:iwms_private_app/modules/module5_supervisor/presentation/theme/supervisor_theme.dart';
import 'package:iwms_private_app/modules/module5_supervisor/presentation/widgets/kit/s_basics.dart';
import 'package:iwms_private_app/shared/widgets/keyboard_safe_bottom_sheet.dart';

/// Standard supervisor bottom sheet: drag handle, title + subtitle, a
/// scrolling body and an optional sticky action bar that stays above the
/// keyboard and the system navigation bar.
class SSheet extends StatelessWidget {
  const SSheet({
    super.key,
    required this.title,
    required this.child,
    this.subtitle,
    this.actions,
    this.headerTrailing,
    this.maxHeightFactor = 0.9,
    this.scrollable = true,
    this.bodyPadding = const EdgeInsets.fromLTRB(16, 4, 16, 16),
  });

  final String title;
  final String? subtitle;
  final Widget child;

  /// Sticky bottom bar (usually one or two buttons in a Row).
  final Widget? actions;
  final Widget? headerTrailing;
  final double maxHeightFactor;

  /// False when [child] manages its own scrolling (e.g. a ListView).
  final bool scrollable;
  final EdgeInsetsGeometry bodyPadding;

  /// Shows [SSheet] content built by [builder] as a modal bottom sheet.
  static Future<T?> show<T>(
    BuildContext context, {
    required WidgetBuilder builder,
    bool isDismissible = true,
  }) {
    return showModalBottomSheet<T>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      isDismissible: isDismissible,
      enableDrag: isDismissible,
      backgroundColor: Colors.transparent,
      builder: (ctx) => KeyboardSafeBottomSheet(child: builder(ctx)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.viewPaddingOf(context).bottom;
    final body = Padding(padding: bodyPadding, child: child);
    return Container(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * maxHeightFactor,
      ),
      decoration: const BoxDecoration(
        color: SupervisorTheme.surface,
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Center(
            child: Container(
              width: 40,
              height: 4,
              margin: const EdgeInsets.only(top: 10, bottom: 6),
              decoration: BoxDecoration(
                color: SupervisorTheme.inputLine,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 6, 8, 10),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title, style: SupervisorText.title),
                      if (subtitle != null &&
                          subtitle!.trim().isNotEmpty) ...[
                        const SizedBox(height: 4),
                        Text(subtitle!,
                            style:
                                SupervisorText.caption.copyWith(fontSize: 14)),
                      ],
                    ],
                  ),
                ),
                if (headerTrailing != null) headerTrailing!,
                IconButton(
                  tooltip: 'Close',
                  onPressed: () => Navigator.of(context).maybePop(),
                  icon: const Icon(Icons.close_rounded,
                      color: SupervisorTheme.mutedText),
                ),
              ],
            ),
          ),
          Flexible(
            child: scrollable ? SingleChildScrollView(child: body) : body,
          ),
          if (actions != null)
            Container(
              padding: EdgeInsets.fromLTRB(16, 12, 16, 12 + bottomInset),
              decoration: const BoxDecoration(
                color: SupervisorTheme.surface,
                border: Border(
                  top: BorderSide(color: SupervisorTheme.hairline),
                ),
              ),
              child: actions,
            )
          else
            SizedBox(height: bottomInset),
        ],
      ),
    );
  }
}

/// Yes/no confirmation. Returns true only when confirmed.
class SConfirmDialog {
  SConfirmDialog._();

  static Future<bool> show(
    BuildContext context, {
    required String title,
    required String message,
    String confirmLabel = 'Confirm',
    String cancelLabel = 'Cancel',
    bool destructive = false,
  }) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: SupervisorTheme.surface,
        surfaceTintColor: Colors.transparent,
        shape: const RoundedRectangleBorder(
            borderRadius: SupervisorTheme.cardRadius),
        title: Text(title, style: SupervisorText.heading),
        content: Text(message,
            style: SupervisorText.body
                .copyWith(color: SupervisorTheme.mutedText, fontSize: 15)),
        actionsPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        actions: [
          STextButton(
            label: cancelLabel,
            color: SupervisorTheme.mutedText,
            onPressed: () => Navigator.of(ctx).pop(false),
          ),
          SPrimaryButton(
            label: confirmLabel,
            color: destructive ? SupervisorTheme.danger : SupervisorTheme.accent,
            onPressed: () => Navigator.of(ctx).pop(true),
          ),
        ],
      ),
    );
    return ok == true;
  }
}

/// Asks for a reason or note. Returns the trimmed text, or null when
/// cancelled. When [required] is true an empty submit shows an inline error
/// instead of silently doing nothing.
class SReasonDialog {
  SReasonDialog._();

  static Future<String?> show(
    BuildContext context, {
    required String title,
    String? message,
    String label = 'Reason',
    String hint = 'Add a short note…',
    String confirmLabel = 'Confirm',
    bool required = true,
    bool destructive = false,
    int maxLength = 500,
    String initialValue = '',
  }) {
    return showDialog<String>(
      context: context,
      builder: (_) => _ReasonDialog(
        title: title,
        message: message,
        label: label,
        hint: hint,
        confirmLabel: confirmLabel,
        required: required,
        destructive: destructive,
        maxLength: maxLength,
        initialValue: initialValue,
      ),
    );
  }
}

class _ReasonDialog extends StatefulWidget {
  const _ReasonDialog({
    required this.title,
    required this.message,
    required this.label,
    required this.hint,
    required this.confirmLabel,
    required this.required,
    required this.destructive,
    required this.maxLength,
    required this.initialValue,
  });

  final String title;
  final String? message;
  final String label;
  final String hint;
  final String confirmLabel;
  final bool required;
  final bool destructive;
  final int maxLength;
  final String initialValue;

  @override
  State<_ReasonDialog> createState() => _ReasonDialogState();
}

class _ReasonDialogState extends State<_ReasonDialog> {
  late final TextEditingController _controller =
      TextEditingController(text: widget.initialValue);
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final text = _controller.text.trim();
    if (widget.required && text.isEmpty) {
      setState(() => _error = 'Please add a ${widget.label.toLowerCase()}.');
      return;
    }
    Navigator.of(context).pop(text);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: SupervisorTheme.surface,
      surfaceTintColor: Colors.transparent,
      shape:
          const RoundedRectangleBorder(borderRadius: SupervisorTheme.cardRadius),
      title: Text(widget.title, style: SupervisorText.heading),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (widget.message != null) ...[
              Text(widget.message!,
                  style: SupervisorText.body.copyWith(
                      color: SupervisorTheme.mutedText, fontSize: 15)),
              const SizedBox(height: 14),
            ],
            TextField(
              controller: _controller,
              autofocus: true,
              minLines: 3,
              maxLines: 5,
              maxLength: widget.maxLength,
              textCapitalization: TextCapitalization.sentences,
              style: SupervisorTheme.inputTextStyle,
              cursorColor: SupervisorTheme.accent,
              onChanged: (_) {
                if (_error != null) setState(() => _error = null);
              },
              decoration: SupervisorTheme.inputDecoration(
                widget.required ? widget.label : '${widget.label} (optional)',
                hintText: widget.hint,
                errorText: _error,
              ),
            ),
          ],
        ),
      ),
      actionsPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      actions: [
        STextButton(
          label: 'Cancel',
          color: SupervisorTheme.mutedText,
          onPressed: () => Navigator.of(context).pop(),
        ),
        SPrimaryButton(
          label: widget.confirmLabel,
          color:
              widget.destructive ? SupervisorTheme.danger : SupervisorTheme.accent,
          onPressed: _submit,
        ),
      ],
    );
  }
}
