import '../../core/models/user.dart';
import '../../core/util/json.dart';

/// Response of GET /admin/stats.
class AdminStats {
  const AdminStats({
    this.users = 0,
    this.activeUsersLast7Days = 0,
    this.newUsersLast7Days = 0,
    this.trips = 0,
    this.places = 0,
    this.expenses = 0,
    this.checklistItems = 0,
    this.journalEntries = 0,
    this.forumPosts = 0,
    this.forumReplies = 0,
    this.openReports = 0,
    this.topDestinations = const [],
  });

  final int users;
  final int activeUsersLast7Days;
  final int newUsersLast7Days;
  final int trips;
  final int places;
  final int expenses;
  final int checklistItems;
  final int journalEntries;
  final int forumPosts;
  final int forumReplies;
  final int openReports;

  /// (ISO country code, number of trips)
  final List<(String, int)> topDestinations;

  factory AdminStats.fromJson(Map<String, dynamic> j) => AdminStats(
        users: integer(j['users']),
        activeUsersLast7Days: integer(j['activeUsersLast7Days']),
        newUsersLast7Days: integer(j['newUsersLast7Days']),
        trips: integer(j['trips']),
        places: integer(j['places']),
        expenses: integer(j['expenses']),
        checklistItems: integer(j['checklistItems']),
        journalEntries: integer(j['journalEntries']),
        forumPosts: integer(j['forumPosts']),
        forumReplies: integer(j['forumReplies']),
        openReports: integer(j['openReports']),
        topDestinations: asMapList(j['topDestinations']).map((d) => (str(d['country']), integer(d['trips']))).where((d) => d.$1.isNotEmpty).toList(),
      );

  /// (label, value, caption) of the stat tiles.
  List<(String, int, String)> get tiles => [
        ('Users', users, '$newUsersLast7Days new this week'),
        ('Active (7 days)', activeUsersLast7Days, 'logged in recently'),
        ('New users', newUsersLast7Days, 'last 7 days'),
        ('Trips', trips, 'created'),
        ('Places', places, 'on itineraries'),
        ('Expenses', expenses, 'logged'),
        ('Checklist items', checklistItems, 'generated + manual'),
        ('Journal entries', journalEntries, 'written'),
        ('Forum posts', forumPosts, 'threads'),
        ('Forum replies', forumReplies, 'in all threads'),
        ('Open reports', openReports, 'to moderate'),
      ];
}

/// "1 trip" / "3 trips"
String tripCountLabel(int n) => '$n trip${n == 1 ? '' : 's'}';

class ReportInfo {
  const ReportInfo({required this.id, required this.reporterName, required this.reason, this.createdAt});

  final String id;
  final String reporterName;
  final String reason;
  final DateTime? createdAt;

  factory ReportInfo.fromJson(Map<String, dynamic> j) => ReportInfo(
        id: str(j['_id']),
        reporterName: j['reporter'] is Map ? str(asMap(j['reporter'])['name'], 'Deleted user') : 'Deleted user',
        reason: str(j['reason']),
        createdAt: dateOrNull(j['createdAt']),
      );
}

enum ModerationKind {
  post('posts', 'Post'),
  reply('replies', 'Reply');

  const ModerationKind(this.segment, this.label);

  /// URL segment of POST /forum/moderation/:segment/:id
  final String segment;
  final String label;
}

/// A reported forum post or reply waiting for a moderator.
class ModerationItem {
  const ModerationItem({
    required this.id,
    required this.kind,
    required this.title,
    required this.body,
    required this.hidden,
    required this.locked,
    required this.authorName,
    this.postId,
    this.postTitle,
    this.reports = const [],
    this.createdAt,
  });

  final String id;
  final ModerationKind kind;
  final String title;
  final String body;
  final bool hidden;
  final bool locked;
  final String authorName;

  /// For a reply: the thread it belongs to.
  final String? postId;
  final String? postTitle;
  final List<ReportInfo> reports;
  final DateTime? createdAt;

  /// Id of the forum thread to open (the post itself, or the post of a reply).
  String? get threadId => kind == ModerationKind.post ? id : postId;

  /// Actions offered for this item, in display order.
  List<String> get actions => [
        hidden ? 'unhide' : 'hide',
        if (kind == ModerationKind.post) (locked ? 'unlock' : 'lock'),
        'dismiss',
        'delete',
      ];

  factory ModerationItem.fromJson(Map<String, dynamic> j, ModerationKind kind) {
    final post = asMap(j['post']);
    return ModerationItem(
      id: str(j['_id']),
      kind: kind,
      title: str(j['title']),
      body: str(j['body']),
      hidden: str(j['status']) == 'hidden',
      locked: boolean(j['isLocked']),
      authorName: j['author'] is Map ? str(asMap(j['author'])['name'], 'Deleted user') : 'Deleted user',
      postId: strOrNull(post['_id']),
      postTitle: strOrNull(post['title']),
      reports: asMapList(j['reports']).map(ReportInfo.fromJson).toList(),
      createdAt: dateOrNull(j['createdAt']),
    );
  }
}

/// Response of GET /forum/moderation.
class ModerationQueue {
  const ModerationQueue({this.posts = const [], this.replies = const []});

  final List<ModerationItem> posts;
  final List<ModerationItem> replies;

  bool get isEmpty => posts.isEmpty && replies.isEmpty;
  List<ModerationItem> get all => [...posts, ...replies];

  factory ModerationQueue.fromJson(Map<String, dynamic> j) => ModerationQueue(
        posts: asMapList(j['posts']).map((e) => ModerationItem.fromJson(e, ModerationKind.post)).toList(),
        replies: asMapList(j['replies']).map((e) => ModerationItem.fromJson(e, ModerationKind.reply)).toList(),
      );
}

/// Button label of a moderation action.
String moderationActionLabel(String action) => switch (action) {
      'hide' => 'Hide',
      'unhide' => 'Unhide',
      'lock' => 'Lock thread',
      'unlock' => 'Unlock thread',
      'dismiss' => 'Dismiss reports',
      'delete' => 'Delete',
      _ => action,
    };

/// Response of GET /admin/users (`{items, page, limit, total, pages}`).
class AdminUserPage {
  const AdminUserPage({required this.items, required this.page, required this.pages, required this.total});

  final List<AppUser> items;
  final int page;
  final int pages;
  final int total;

  bool get hasMore => page < pages;

  factory AdminUserPage.fromJson(Map<String, dynamic> j) => AdminUserPage(
        items: asMapList(j['items']).map(AppUser.fromJson).toList(),
        page: integer(j['page'], 1),
        pages: integer(j['pages'], 1),
        total: integer(j['total']),
      );
}

/// Appends a freshly loaded page to the users already shown (no duplicates).
List<AppUser> mergeUsers(List<AppUser> current, List<AppUser> next) {
  final ids = current.map((u) => u.id).toSet();
  return [...current, ...next.where((u) => !ids.contains(u.id))];
}

/// Body of PATCH /admin/users/:id for each menu action.
Map<String, dynamic> userPatch({bool? isActive, String? role}) => {'isActive': ?isActive, 'role': ?role};

/// The next role when toggling admin rights.
String toggledRole(AppUser u) => u.isAdmin ? 'member' : 'admin';
