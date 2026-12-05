import 'package:material_ui/material_ui.dart';

import '../../core/ui/theme.dart';
import '../../core/ui/widgets.dart';
import '../../core/util/format.dart';
import 'forum_widgets.dart';
import 'forum_models.dart';

/// One reply (or comment): author, date, body, vote and the actions the viewer may use.
/// Passing a null callback hides the action (not allowed for this viewer / this item).
class ReplyTile extends StatelessWidget {
  const ReplyTile({
    super.key,
    required this.reply,
    required this.online,
    required this.canVote,
    this.onVote,
    this.onComment,
    this.onReport,
    this.onEdit,
    this.onDelete,
  });

  final ForumReply reply;
  final bool online;

  /// A session is needed to vote (and the device must be online).
  final bool canVote;
  final VoidCallback? onVote;
  final VoidCallback? onComment;
  final VoidCallback? onReport;
  final VoidCallback? onEdit;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) {
    final comment = reply.isComment;
    return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
      UserAvatar(name: reply.author.name, url: reply.author.avatarUrl, radius: comment ? 12 : 16),
      const SizedBox(width: 10),
      Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Wrap(spacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
            Text(reply.author.name, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
            Text('· ${relativeTime(reply.createdAt)}', style: const TextStyle(color: muted, fontSize: 12)),
            if (reply.editedAt != null) const Text('· edited', style: TextStyle(color: muted, fontSize: 12, fontStyle: FontStyle.italic)),
            if (reply.isHidden) const TagBadge('hidden', color: danger),
          ]),
          const SizedBox(height: 4),
          SelectableText(reply.body, style: const TextStyle(fontSize: 14, height: 1.4)),
          const SizedBox(height: 2),
          Wrap(crossAxisAlignment: WrapCrossAlignment.center, spacing: 2, children: [
            VoteButton(count: reply.upvotes, active: reply.hasVoted, label: 'Upvote reply', onPressed: canVote && online ? onVote : null),
            if (onComment != null) _Action(icon: Icons.chat_bubble_outline, label: 'Reply', onPressed: onComment),
            if (onReport != null) _Action(icon: Icons.flag_outlined, label: 'Report', onPressed: onReport),
            if (onEdit != null) _Action(icon: Icons.edit_outlined, label: 'Edit', onPressed: onEdit),
            if (onDelete != null) _Action(icon: Icons.delete_outline, label: 'Delete', onPressed: onDelete),
          ]),
        ]),
      ),
    ]);
  }
}

class _Action extends StatelessWidget {
  const _Action({required this.icon, required this.label, required this.onPressed});

  final IconData icon;
  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => TextButton.icon(
        onPressed: onPressed,
        icon: Icon(icon, size: 16),
        label: Text(label),
        style: TextButton.styleFrom(
          foregroundColor: muted,
          visualDensity: VisualDensity.compact,
          padding: const EdgeInsets.symmetric(horizontal: 8),
          minimumSize: const Size(0, 32),
          textStyle: const TextStyle(fontSize: 13),
        ),
      );
}
