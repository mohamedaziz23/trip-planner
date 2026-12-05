import 'package:material_ui/material_ui.dart';

import '../../core/api/api_exception.dart';
import '../../core/ui/theme.dart';
import 'forum_validation.dart';

/// "Offline - showing saved content" strip.
class OfflineBanner extends StatelessWidget {
  const OfflineBanner({super.key, this.message = 'Offline - showing saved content'});

  final String message;

  @override
  Widget build(BuildContext context) => Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(color: warning.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(10)),
        child: Row(children: [
          const Icon(Icons.cloud_off_outlined, size: 18, color: warning),
          const SizedBox(width: 8),
          Expanded(child: Text(message, style: const TextStyle(color: warning, fontSize: 13, fontWeight: FontWeight.w600))),
        ]),
      );
}

/// Upvote toggle with its counter.
class VoteButton extends StatelessWidget {
  const VoteButton({super.key, required this.count, required this.active, required this.label, this.onPressed});

  final int count;
  final bool active;
  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        toggled: active,
        label: '$label ($count upvotes)',
        excludeSemantics: true,
        child: Tooltip(
          message: label,
          child: InkWell(
            borderRadius: BorderRadius.circular(8),
            onTap: onPressed,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
              decoration: BoxDecoration(color: active ? brandLight : null, borderRadius: BorderRadius.circular(8)),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Icon(active ? Icons.arrow_circle_up : Icons.arrow_circle_up_outlined, size: 20, color: onPressed == null ? line : (active ? brand : muted)),
                const SizedBox(width: 4),
                Text('$count', style: TextStyle(fontWeight: FontWeight.w600, color: onPressed == null ? muted : (active ? brandDark : muted))),
              ]),
            ),
          ),
        ),
      );
}

/// Text box with a counter and a send button. Used for the reply composer, the comment box and the reply editor.
/// [onSubmit] errors (API refusal such as the "one reply per minute" cooldown) are shown under the box.
class ReplyComposer extends StatefulWidget {
  const ReplyComposer({
    super.key,
    required this.onSubmit,
    required this.hint,
    required this.max,
    required this.submitLabel,
    this.initial = '',
    this.rows = 3,
    this.autofocus = false,
    this.enabled = true,
    this.clearOnSuccess = true,
    this.onCancel,
  });

  final Future<void> Function(String body) onSubmit;
  final String hint;
  final int max;
  final String submitLabel;
  final String initial;
  final int rows;
  final bool autofocus;
  final bool enabled;

  /// false when the composer is inside a sheet that closes on success (no flash of an emptied box).
  final bool clearOnSuccess;
  final VoidCallback? onCancel;

  @override
  State<ReplyComposer> createState() => _ReplyComposerState();
}

class _ReplyComposerState extends State<ReplyComposer> {
  late final TextEditingController _ctrl = TextEditingController(text: widget.initial);
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final problem = validateReplyBody(_ctrl.text, max: widget.max);
    if (problem != null) {
      setState(() => _error = problem);
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.onSubmit(_ctrl.text.trim());
      if (!mounted) return;
      if (widget.clearOnSuccess) _ctrl.clear();
    } catch (e) {
      if (!mounted) return;
      _error = errorMessage(e);
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final canSend = widget.enabled && !_busy && _ctrl.text.trim().isNotEmpty;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (_error != null)
        Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: Text(_error!, style: const TextStyle(color: danger, fontSize: 13)),
        ),
      TextField(
        controller: _ctrl,
        enabled: widget.enabled && !_busy,
        autofocus: widget.autofocus,
        minLines: widget.rows,
        maxLines: widget.rows + 3,
        maxLength: widget.max,
        textCapitalization: TextCapitalization.sentences,
        decoration: InputDecoration(hintText: widget.hint),
        onChanged: (_) => setState(() => _error = null),
      ),
      Row(mainAxisAlignment: MainAxisAlignment.end, children: [
        if (widget.onCancel != null) TextButton(onPressed: _busy ? null : widget.onCancel, child: const Text('Cancel')),
        const SizedBox(width: 6),
        FilledButton(
          onPressed: canSend ? _submit : null,
          child: _busy ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)) : Text(widget.submitLabel),
        ),
      ]),
    ]);
  }
}

/// Asks why a post / reply is reported. Returns the reason (3 to 500 characters) or null when cancelled.
Future<String?> showReportDialog(BuildContext context) => showDialog<String>(context: context, builder: (_) => const _ReportDialog());

class _ReportDialog extends StatefulWidget {
  const _ReportDialog();

  @override
  State<_ReportDialog> createState() => _ReportDialogState();
}

class _ReportDialogState extends State<_ReportDialog> {
  final _ctrl = TextEditingController();

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final valid = validateReason(_ctrl.text) == null;
    return AlertDialog(
      title: const Text('Report content'),
      content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('Moderators will review it. Tell them what is wrong (spam, abuse, unsafe advice...).', style: TextStyle(color: muted, fontSize: 13)),
        const SizedBox(height: 12),
        TextField(
          controller: _ctrl,
          autofocus: true,
          minLines: 2,
          maxLines: 4,
          maxLength: forumReasonMax,
          decoration: const InputDecoration(labelText: 'Reason'),
          onChanged: (_) => setState(() {}),
        ),
      ]),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
        FilledButton(onPressed: valid ? () => Navigator.of(context).pop(_ctrl.text.trim()) : null, child: const Text('Send report')),
      ],
    );
  }
}
