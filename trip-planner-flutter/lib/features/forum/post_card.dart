import 'package:material_ui/material_ui.dart';

import '../../core/ui/theme.dart';
import '../../core/ui/widgets.dart';
import '../../core/util/format.dart';
import 'forum_models.dart';

/// A post in the list: title, 2-line snippet, category, tags, author, votes, replies, time.
class PostCard extends StatelessWidget {
  const PostCard({super.key, required this.post, required this.onTap, this.onTagTap});

  final ForumPost post;
  final VoidCallback onTap;
  final ValueChanged<String>? onTagTap;

  @override
  Widget build(BuildContext context) {
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Semantics(
              label: '${post.upvotes} upvotes',
              excludeSemantics: true,
              child: SizedBox(
                width: 40,
                child: Column(children: [
                  Icon(Icons.arrow_circle_up_outlined, size: 24, color: post.hasVoted ? brand : muted),
                  Text('${post.upvotes}', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
                ]),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text.rich(
                  TextSpan(children: [
                    TextSpan(text: post.title),
                    if (post.isLocked) const WidgetSpan(alignment: PlaceholderAlignment.middle, child: Padding(padding: EdgeInsets.only(left: 6), child: Icon(Icons.lock_outline, size: 16, color: muted))),
                  ]),
                  style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16),
                ),
                const SizedBox(height: 4),
                Text(post.body, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(color: muted, fontSize: 14)),
                const SizedBox(height: 8),
                Wrap(spacing: 6, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
                  TagBadge(capitalize(post.category)),
                  if (post.isHidden) const TagBadge('Hidden', color: danger),
                  if (post.isLocked) const TagBadge('Locked', color: warning),
                  for (final t in post.destinationTags) DestinationTag(tag: t, onTap: onTagTap == null ? null : () => onTagTap!(t)),
                ]),
                const SizedBox(height: 10),
                Row(children: [
                  UserAvatar(name: post.author.name, url: post.author.avatarUrl, radius: 11),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text('${post.author.name} · ${relativeTime(post.createdAt)}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: muted, fontSize: 12)),
                  ),
                  const Icon(Icons.chat_bubble_outline, size: 15, color: muted),
                  const SizedBox(width: 4),
                  Text('${post.replyCount}', style: const TextStyle(color: muted, fontSize: 12)),
                ]),
              ]),
            ),
          ]),
        ),
      ),
    );
  }
}

/// `#lisbon` pill, tappable to filter the list.
class DestinationTag extends StatelessWidget {
  const DestinationTag({super.key, required this.tag, this.onTap});

  final String tag;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
          decoration: BoxDecoration(color: line.withValues(alpha: 0.6), borderRadius: BorderRadius.circular(20)),
          child: Text('#$tag', style: const TextStyle(fontSize: 12, color: ink)),
        ),
      );
}
