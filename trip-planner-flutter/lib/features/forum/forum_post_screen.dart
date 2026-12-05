import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api/api_exception.dart';
import '../../core/auth/auth_controller.dart';
import '../../core/data/data_providers.dart';
import '../../core/models/user.dart';
import '../../core/ui/responsive.dart';
import '../../core/ui/theme.dart';
import '../../core/ui/toast.dart';
import '../../core/ui/widgets.dart';
import '../../core/util/format.dart';
import '../../core/util/json.dart';
import 'forum_models.dart';
import 'forum_repository.dart';
import 'forum_widgets.dart';
import 'post_card.dart';
import 'post_form.dart';
import 'reply_tile.dart';

/// A post with its replies and comments (route `/forum/:id`).
class ForumPostScreen extends ConsumerStatefulWidget {
  const ForumPostScreen({super.key, required this.postId});

  final String postId;

  @override
  ConsumerState<ForumPostScreen> createState() => _ForumPostScreenState();
}

class _ForumPostScreenState extends ConsumerState<ForumPostScreen> {
  ForumThread? _thread;
  bool _loading = true;
  bool _offline = false;
  bool _notFound = false;
  String? _error;
  String? _commentingOn;
  final Set<String> _busy = {};

  ForumRepository get _repo => ref.read(forumRepositoryProvider);

  @override
  void initState() {
    super.initState();
    Future.microtask(_load);
  }

  Future<void> _load({bool silent = false}) async {
    if (!mounted) return;
    if (!silent) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      final result = await _repo.fetchThread(widget.postId);
      if (!mounted) return;
      setState(() {
        _thread = result.thread;
        _offline = result.offline;
        _notFound = false;
        _error = null;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _offline = e is NetworkException;
        _notFound = e is ApiException && (e.status == 404 || e.status == 403);
        // a failed refresh keeps what is on screen
        if (_thread == null) _error = errorMessage(e);
        _loading = false;
      });
    }
  }

  /// Runs a write; shows the error as a toast.
  Future<bool> _run(Future<void> Function() action) async {
    try {
      await action();
      return true;
    } catch (e) {
      if (mounted) toast(errorMessage(e), error: true);
      return false;
    }
  }

  void _changed() => ref.read(forumVersionProvider.notifier).bump();

  // ------------------------------------------------------------------ post actions
  Future<void> _votePost(ForumPost post) async {
    if (!_busy.add('post')) return;
    await _run(() async {
      final r = await _repo.votePost(post.id);
      if (!mounted) return;
      setState(() => _thread = _thread?.copyWith(post: _thread!.post.copyWith(upvotes: r.upvotes, hasVoted: r.hasVoted)));
      _changed();
    });
    _busy.remove('post');
  }

  Future<void> _toggleFollow(ForumPost post) async {
    if (!_busy.add('follow')) return;
    await _run(() async {
      final res = await _repo.setFollow(post.id, follow: !post.isFollowing);
      final data = asMap(res.data);
      if (!mounted) return;
      setState(() => _thread = _thread?.copyWith(post: _thread!.post.copyWith(isFollowing: boolean(data['isFollowing']), isMuted: boolean(data['isMuted']))));
      if (res.message.isNotEmpty) toast(res.message);
    });
    _busy.remove('follow');
  }

  Future<void> _report({required bool isPost, required String id}) async {
    final reason = await showReportDialog(context);
    if (reason == null) return;
    await _run(() async {
      final message = isPost ? await _repo.reportPost(id, reason) : await _repo.reportReply(id, reason);
      toast(message.isEmpty ? 'Thanks, a moderator will review this' : message);
    });
  }

  Future<void> _editPost(ForumPost post) async {
    final saved = await showFormSheet<bool>(
      context,
      title: 'Edit post',
      builder: (ctx) => PostForm(
        initial: post,
        submitLabel: 'Save',
        onCancel: () => Navigator.of(ctx).pop(),
        onSubmit: (v) async {
          await _repo.updatePost(post.id, title: v.title, body: v.body, category: v.category, tags: v.tags);
          if (ctx.mounted) Navigator.of(ctx).pop(true);
        },
      ),
    );
    if (saved != true || !mounted) return;
    toast('Post updated');
    _changed();
    await _load(silent: true);
  }

  Future<void> _deletePost(ForumPost post) async {
    final ok = await confirmDialog(context, title: 'Delete post', message: 'Delete this post and all its replies?', confirmLabel: 'Delete', destructive: true);
    if (!ok || !mounted) return;
    final done = await _run(() => _repo.deletePost(post.id));
    if (!done || !mounted) return;
    toast('Post deleted');
    _changed();
    if (context.canPop()) {
      context.pop();
    } else {
      context.go('/forum');
    }
  }

  // ------------------------------------------------------------------ reply actions
  Future<void> _voteReply(ForumReply reply) async {
    if (!_busy.add(reply.id)) return;
    await _run(() async {
      final r = await _repo.voteReply(reply.id);
      if (!mounted) return;
      setState(() => _thread = _thread?.copyWith(replies: patchReply(_thread!.replies, reply.id, (x) => x.copyWith(upvotes: r.upvotes, hasVoted: r.hasVoted))));
    });
    _busy.remove(reply.id);
  }

  /// Posts a reply or a comment. Errors (e.g. the one-reply-per-minute cooldown) go back to the composer.
  Future<void> _postReply(String body, {String? parentReply}) async {
    await _repo.reply(widget.postId, body, parentReply: parentReply);
    if (!mounted) return;
    setState(() => _commentingOn = null);
    _changed();
    await _load(silent: true);
  }

  Future<void> _editReply(ForumReply reply) async {
    final saved = await showFormSheet<bool>(
      context,
      title: reply.isComment ? 'Edit comment' : 'Edit reply',
      builder: (ctx) => ReplyComposer(
        initial: reply.body,
        hint: 'Reply',
        max: reply.maxLength,
        rows: 4,
        autofocus: true,
        clearOnSuccess: false,
        submitLabel: 'Save',
        onCancel: () => Navigator.of(ctx).pop(),
        onSubmit: (body) async {
          await _repo.editReply(reply.id, body);
          if (ctx.mounted) Navigator.of(ctx).pop(true);
        },
      ),
    );
    if (saved != true || !mounted) return;
    await _load(silent: true);
  }

  Future<void> _deleteReply(ForumReply reply) async {
    final ok = await confirmDialog(context, title: 'Delete reply', message: 'Delete this reply?', confirmLabel: 'Delete', destructive: true);
    if (!ok || !mounted) return;
    final done = await _run(() => _repo.deleteReply(reply.id));
    if (!done || !mounted) return;
    _changed();
    await _load(silent: true);
  }

  // ------------------------------------------------------------------ build
  @override
  Widget build(BuildContext context) {
    ref.listen(onlineProvider, (prev, next) {
      if (next && prev == false) unawaited(_load(silent: true));
    });
    ref.listen(authProvider.select((a) => a.user?.id), (_, _) => unawaited(_load(silent: true)));

    if (isWebLayout(context)) return Scaffold(backgroundColor: Colors.transparent, body: _webBody());
    return Scaffold(appBar: AppBar(title: const Text('Forum')), body: _body());
  }

  void _back() => context.canPop() ? context.pop() : context.go('/forum');

  /// What to show while the thread is not loaded (spinner, offline, not found, error).
  Widget _missingBody() {
    if (_loading) return const LoadingBlock();
    final back = OutlinedButton(onPressed: _back, child: const Text('Back to the forum'));
    if (_offline) {
      return EmptyState(
        icon: Icons.cloud_off_outlined,
        title: 'This post is not available offline',
        message: 'Only the last 30 posts you opened are kept for offline reading.',
        action: back,
      );
    }
    if (_notFound) return EmptyState(icon: Icons.search_off, title: 'Post not found', message: _error, action: back);
    return ErrorBlock(message: _error ?? 'Something went wrong', onRetry: _load);
  }

  // ------------------------------------------------------------------ web layout (PWA: max-w-3xl column)
  Widget _webBody() {
    final thread = _thread;
    final online = ref.watch(onlineProvider);
    final user = ref.watch(authProvider).user;
    final backLink = Align(
      alignment: Alignment.centerLeft,
      child: TextButton.icon(
        onPressed: _back,
        icon: const Icon(Icons.arrow_back, size: 16),
        label: const Text('Forum'),
        style: TextButton.styleFrom(foregroundColor: brandDark, padding: const EdgeInsets.symmetric(horizontal: 4), minimumSize: const Size(0, 32)),
      ),
    );
    final List<Widget> content;
    if (thread == null) {
      content = [_missingBody()];
    } else {
      final post = thread.post;
      final isAuthor = user != null && post.author.id == user.id;
      final isAdmin = user?.isAdmin ?? false;
      final canWrite = user != null && online && !post.isLocked && !post.isHidden;
      content = [
        if (_offline || !online) ...[
          const OfflineBanner(message: 'Offline copy - voting and replying need a connection.'),
          const SizedBox(height: 24),
        ],
        _postCard(post, user: user, online: online, isAuthor: isAuthor, isAdmin: isAdmin, web: true),
        const SizedBox(height: 24),
        Text(post.replyCount == 1 ? '1 reply' : '${post.replyCount} replies', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
        const SizedBox(height: 16),
        for (final r in thread.replies)
          Padding(
            padding: const EdgeInsets.only(bottom: 16),
            child: Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: _replyBlock(r, user: user, online: online, isAdmin: isAdmin, canWrite: canWrite),
              ),
            ),
          ),
        if (canWrite)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: ReplyComposer(hint: 'Write a reply', max: forumReplyMax, rows: 4, submitLabel: 'Post reply', onSubmit: (body) => _postReply(body)),
            ),
          )
        else
          Padding(padding: const EdgeInsets.symmetric(vertical: 4), child: _composerNotice(post, online: online)),
      ];
    }
    return SingleChildScrollView(
      child: PageContainer(
        maxWidth: 768,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [backLink, const SizedBox(height: 16), ...content]),
      ),
    );
  }

  Widget _body() {
    final thread = _thread;
    if (thread == null) return _missingBody();

    final online = ref.watch(onlineProvider);
    final user = ref.watch(authProvider).user;
    final post = thread.post;
    final isAuthor = user != null && post.author.id == user.id;
    final isAdmin = user?.isAdmin ?? false;
    final canWrite = user != null && online && !post.isLocked && !post.isHidden;

    return Column(children: [
      Expanded(
        child: RefreshIndicator(
          onRefresh: () => _load(silent: true),
          child: Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 720),
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
                children: [
                  if (_offline || !online) ...[
                    const OfflineBanner(message: 'Offline - showing saved content. Voting and replying need a connection.'),
                    const SizedBox(height: 12),
                  ],
                  _postCard(post, user: user, online: online, isAuthor: isAuthor, isAdmin: isAdmin),
                  const SizedBox(height: 18),
                  Text(post.replyCount == 1 ? '1 reply' : '${post.replyCount} replies', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
                  const SizedBox(height: 10),
                  if (thread.replies.isEmpty)
                    const Padding(padding: EdgeInsets.symmetric(vertical: 8), child: Text('No replies yet.', style: TextStyle(color: muted))),
                  for (final r in thread.replies)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: Card(
                        child: Padding(
                          padding: const EdgeInsets.all(12),
                          child: _replyBlock(r, user: user, online: online, isAdmin: isAdmin, canWrite: canWrite),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
      _composer(post, online: online, canWrite: canWrite),
    ]);
  }

  Widget _postCard(ForumPost post, {required AppUser? user, required bool online, required bool isAuthor, required bool isAdmin, bool web = false}) {
    return Card(
      child: Padding(
        padding: EdgeInsets.all(web ? 20 : 16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Wrap(spacing: 6, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
            TagBadge(capitalize(post.category)),
            for (final t in post.destinationTags) DestinationTag(tag: t),
            if (post.isLocked) const TagBadge('Locked', color: warning),
            if (post.isHidden) const TagBadge('Hidden by a moderator', color: danger),
          ]),
          const SizedBox(height: 12),
          Text(post.title, style: (web ? Theme.of(context).textTheme.headlineSmall : Theme.of(context).textTheme.titleLarge)?.copyWith(fontWeight: web ? FontWeight.w700 : FontWeight.w800)),
          const SizedBox(height: 8),
          Row(children: [
            UserAvatar(name: post.author.name, url: post.author.avatarUrl, radius: 12),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                '${post.author.name} · ${formatDateTime(post.createdAt)}${post.editedAt != null ? ' · edited' : ''}',
                style: const TextStyle(color: muted, fontSize: 12),
              ),
            ),
          ]),
          const SizedBox(height: 14),
          SelectableText(post.body, style: const TextStyle(fontSize: 15, height: 1.5)),
          const SizedBox(height: 12),
          const Divider(),
          const SizedBox(height: 4),
          Wrap(crossAxisAlignment: WrapCrossAlignment.center, spacing: 2, runSpacing: 2, children: [
            VoteButton(count: post.upvotes, active: post.hasVoted, label: 'Upvote post', onPressed: user != null && online ? () => _votePost(post) : null),
            if (user != null)
              TextButton.icon(
                onPressed: online ? () => _toggleFollow(post) : null,
                icon: Icon(post.isFollowing ? Icons.notifications_off_outlined : Icons.notifications_none, size: 18),
                label: Text(post.isFollowing ? 'Unfollow' : 'Follow'),
                style: _actionStyle,
              ),
            if (user != null && !isAuthor) _postAction(Icons.flag_outlined, 'Report', online ? () => _report(isPost: true, id: post.id) : null),
            if (isAuthor && !post.isLocked) _postAction(Icons.edit_outlined, 'Edit', online ? () => _editPost(post) : null),
            if (isAuthor || isAdmin) _postAction(Icons.delete_outline, 'Delete', online ? () => _deletePost(post) : null),
          ]),
        ]),
      ),
    );
  }

  static final ButtonStyle _actionStyle = TextButton.styleFrom(foregroundColor: muted, visualDensity: VisualDensity.compact, textStyle: const TextStyle(fontSize: 13));

  Widget _postAction(IconData icon, String label, VoidCallback? onPressed) =>
      TextButton.icon(onPressed: onPressed, icon: Icon(icon, size: 18), label: Text(label), style: _actionStyle);

  /// A reply with its comments (one level) and the inline comment box.
  Widget _replyBlock(ForumReply r, {required AppUser? user, required bool online, required bool isAdmin, required bool canWrite}) {
    Widget tile(ForumReply x) {
      final mine = user != null && x.author.id == user.id;
      return ReplyTile(
        reply: x,
        online: online,
        canVote: user != null,
        onVote: () => _voteReply(x),
        onComment: !x.isComment && canWrite ? () => setState(() => _commentingOn = _commentingOn == x.id ? null : x.id) : null,
        onReport: user != null && !mine && online ? () => _report(isPost: false, id: x.id) : null,
        onEdit: mine && online ? () => _editReply(x) : null,
        onDelete: (mine || isAdmin) && online ? () => _deleteReply(x) : null,
      );
    }

    final hasNested = r.comments.isNotEmpty || _commentingOn == r.id;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      tile(r),
      if (hasNested)
        Container(
          margin: const EdgeInsets.only(left: 14, top: 8),
          padding: const EdgeInsets.only(left: 12),
          decoration: const BoxDecoration(border: Border(left: BorderSide(color: line, width: 2))),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            for (final c in r.comments) Padding(padding: const EdgeInsets.only(top: 10), child: tile(c)),
            if (_commentingOn == r.id)
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: ReplyComposer(
                  key: ValueKey('comment-${r.id}'),
                  hint: 'Write a comment (500 characters max)',
                  max: forumCommentMax,
                  rows: 2,
                  autofocus: true,
                  submitLabel: 'Comment',
                  onCancel: () => setState(() => _commentingOn = null),
                  onSubmit: (body) => _postReply(body, parentReply: r.id),
                ),
              ),
          ]),
        ),
    ]);
  }

  /// Why the viewer cannot reply (offline, locked, hidden, logged out).
  Widget _composerNotice(ForumPost post, {required bool online}) {
    final text = !online
        ? 'Replying needs a connection.'
        : post.isLocked
            ? 'This thread is locked by a moderator.'
            : post.isHidden
                ? 'This post is hidden: replies are closed.'
                : 'Log in to reply.';
    return Row(children: [
      Icon(post.isLocked ? Icons.lock_outline : Icons.info_outline, size: 18, color: muted),
      const SizedBox(width: 8),
      Expanded(child: Text(text, style: const TextStyle(color: muted))),
    ]);
  }

  Widget _composer(ForumPost post, {required bool online, required bool canWrite}) {
    Widget child;
    if (canWrite) {
      child = ReplyComposer(
        hint: 'Write a reply',
        max: forumReplyMax,
        rows: 2,
        submitLabel: 'Post reply',
        onSubmit: (body) => _postReply(body),
      );
    } else {
      child = _composerNotice(post, online: online);
    }
    return Material(
      color: Colors.white,
      elevation: 6,
      child: SafeArea(
        top: false,
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: Padding(padding: const EdgeInsets.fromLTRB(16, 10, 16, 8), child: child),
          ),
        ),
      ),
    );
  }
}
