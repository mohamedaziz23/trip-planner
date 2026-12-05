import '../../core/util/json.dart';

/// Author of a post / reply. `id` is null once the account was deleted (anonymised by the API).
class ForumAuthor {
  const ForumAuthor({this.id, required this.name, this.avatarUrl});

  final String? id;
  final String name;
  final String? avatarUrl;

  factory ForumAuthor.fromJson(dynamic v) {
    if (v is Map) {
      final m = asMap(v);
      return ForumAuthor(id: strOrNull(m['_id']), name: str(m['name'], 'Deleted user'), avatarUrl: strOrNull(m['avatarUrl']));
    }
    return const ForumAuthor(name: 'Deleted user');
  }
}

class ForumPost {
  const ForumPost({
    required this.id,
    required this.title,
    required this.body,
    required this.category,
    this.destinationTags = const [],
    required this.author,
    this.status = 'published',
    this.isLocked = false,
    this.upvotes = 0,
    this.replyCount = 0,
    this.hasVoted = false,
    this.isFollowing = false,
    this.isMuted = false,
    this.editedAt,
    required this.lastActivityAt,
    required this.createdAt,
  });

  final String id;
  final String title;
  final String body;
  final String category;
  final List<String> destinationTags;
  final ForumAuthor author;

  /// `published` or `hidden`
  final String status;
  final bool isLocked;
  final int upvotes;
  final int replyCount;
  final bool hasVoted;
  final bool isFollowing;
  final bool isMuted;
  final DateTime? editedAt;
  final DateTime lastActivityAt;
  final DateTime createdAt;

  bool get isHidden => status == 'hidden';

  factory ForumPost.fromJson(Map<String, dynamic> j) => ForumPost(
        id: str(j['_id']),
        title: str(j['title']),
        body: str(j['body']),
        category: str(j['category']),
        destinationTags: strList(j['destinationTags']),
        author: ForumAuthor.fromJson(j['author']),
        status: str(j['status'], 'published'),
        isLocked: boolean(j['isLocked']),
        upvotes: integer(j['upvotes']),
        replyCount: integer(j['replyCount']),
        hasVoted: boolean(j['hasVoted']),
        isFollowing: boolean(j['isFollowing']),
        isMuted: boolean(j['isMuted']),
        editedAt: dateOrNull(j['editedAt']),
        lastActivityAt: utcDate(j['lastActivityAt'] ?? j['createdAt']),
        createdAt: utcDate(j['createdAt']),
      );

  ForumPost copyWith({int? upvotes, bool? hasVoted, bool? isFollowing, bool? isMuted}) => ForumPost(
        id: id,
        title: title,
        body: body,
        category: category,
        destinationTags: destinationTags,
        author: author,
        status: status,
        isLocked: isLocked,
        upvotes: upvotes ?? this.upvotes,
        replyCount: replyCount,
        hasVoted: hasVoted ?? this.hasVoted,
        isFollowing: isFollowing ?? this.isFollowing,
        isMuted: isMuted ?? this.isMuted,
        editedAt: editedAt,
        lastActivityAt: lastActivityAt,
        createdAt: createdAt,
      );
}

/// A reply to a post (`parentReply == null`) or a comment on a reply (one level only).
class ForumReply {
  const ForumReply({
    required this.id,
    required this.post,
    this.parentReply,
    required this.author,
    required this.body,
    this.status = 'published',
    this.upvotes = 0,
    this.hasVoted = false,
    this.editedAt,
    required this.createdAt,
    this.comments = const [],
  });

  final String id;
  final String post;
  final String? parentReply;
  final ForumAuthor author;
  final String body;
  final String status;
  final int upvotes;
  final bool hasVoted;
  final DateTime? editedAt;
  final DateTime createdAt;
  final List<ForumReply> comments;

  bool get isHidden => status == 'hidden';
  bool get isComment => parentReply != null;

  /// Character limit of the body: 5000 for a reply, 500 for a comment.
  int get maxLength => isComment ? forumCommentMax : forumReplyMax;

  factory ForumReply.fromJson(Map<String, dynamic> j) => ForumReply(
        id: str(j['_id']),
        post: str(j['post']),
        parentReply: strOrNull(j['parentReply']),
        author: ForumAuthor.fromJson(j['author']),
        body: str(j['body']),
        status: str(j['status'], 'published'),
        upvotes: integer(j['upvotes']),
        hasVoted: boolean(j['hasVoted']),
        editedAt: dateOrNull(j['editedAt']),
        createdAt: utcDate(j['createdAt']),
        comments: asMapList(j['comments']).map(ForumReply.fromJson).toList(),
      );

  ForumReply copyWith({int? upvotes, bool? hasVoted, List<ForumReply>? comments}) => ForumReply(
        id: id,
        post: post,
        parentReply: parentReply,
        author: author,
        body: body,
        status: status,
        upvotes: upvotes ?? this.upvotes,
        hasVoted: hasVoted ?? this.hasVoted,
        editedAt: editedAt,
        createdAt: createdAt,
        comments: comments ?? this.comments,
      );
}

const forumReplyMax = 5000;
const forumCommentMax = 500;

/// Applies [change] to the reply (or comment) `id`, wherever it is in the tree.
List<ForumReply> patchReply(List<ForumReply> replies, String id, ForumReply Function(ForumReply) change) => [
      for (final r in replies)
        if (r.id == id) change(r) else r.copyWith(comments: patchReply(r.comments, id, change)),
    ];

/// Reply, comment, or the whole tree: how many items does the thread hold?
int countReplies(List<ForumReply> replies) => replies.fold(0, (sum, r) => sum + 1 + countReplies(r.comments));

/// `Paginated<ForumPost>` of `GET /forum/posts`.
class ForumPostPage {
  const ForumPostPage({required this.items, this.page = 1, this.limit = 15, this.total = 0, this.pages = 1});

  final List<ForumPost> items;
  final int page;
  final int limit;
  final int total;
  final int pages;

  bool get hasMore => page < pages;

  factory ForumPostPage.fromJson(Map<String, dynamic> j) => ForumPostPage(
        items: asMapList(j['items']).map(ForumPost.fromJson).toList(),
        page: integer(j['page'], 1),
        limit: integer(j['limit'], 15),
        total: integer(j['total']),
        pages: integer(j['pages'], 1),
      );
}

/// `GET /forum/posts/:id` -> `{ post, replies }`.
class ForumThread {
  const ForumThread({required this.post, required this.replies});

  final ForumPost post;
  final List<ForumReply> replies;

  factory ForumThread.fromJson(Map<String, dynamic> j) => ForumThread(
        post: ForumPost.fromJson(asMap(j['post'])),
        replies: asMapList(j['replies']).map(ForumReply.fromJson).toList(),
      );

  ForumThread copyWith({ForumPost? post, List<ForumReply>? replies}) => ForumThread(post: post ?? this.post, replies: replies ?? this.replies);
}

/// Popular destination of `GET /forum/tags`.
class ForumTag {
  const ForumTag(this.tag, this.count);

  final String tag;
  final int count;

  factory ForumTag.fromJson(Map<String, dynamic> j) => ForumTag(str(j['tag']), integer(j['count']));
}
