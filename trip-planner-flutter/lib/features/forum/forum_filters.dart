/// Filters of the forum list and the keys of the offline cache (pure logic, no storage here).
class ForumFilters {
  const ForumFilters({this.q = '', this.category, this.tag, this.sort, this.mine = false});

  final String q;
  final String? category;
  final String? tag;

  /// `relevance`, `recent`, `top`, `active`; null = default (relevance when searching, otherwise recent).
  final String? sort;
  final bool mine;

  /// The sort really sent to the API: "relevance" only makes sense with a search text.
  String get effectiveSort {
    final s = sort;
    if (s == null || (s == 'relevance' && q.isEmpty)) return q.isEmpty ? 'recent' : 'relevance';
    return s;
  }

  bool get hasFilters => q.isNotEmpty || category != null || tag != null || mine;

  /// Searching switches to relevance (and back to "recent" when the text is cleared), like the PWA.
  ForumFilters withQuery(String text) => ForumFilters(q: text.trim(), category: category, tag: tag, sort: null, mine: mine);

  ForumFilters withCategory(String? value) => ForumFilters(q: q, category: value, tag: tag, sort: sort, mine: mine);

  ForumFilters withTag(String? value) => ForumFilters(q: q, category: category, tag: value, sort: sort, mine: mine);

  ForumFilters withSort(String value) => ForumFilters(q: q, category: category, tag: tag, sort: value, mine: mine);

  ForumFilters withMine(bool value) => ForumFilters(q: q, category: category, tag: tag, sort: sort, mine: value);

  /// Query string of `GET /forum/posts`.
  Map<String, dynamic> toQuery({int page = 1, int limit = 15}) => {
        'page': page,
        'limit': limit,
        'sort': effectiveSort,
        if (q.isNotEmpty) 'q': q,
        'category': ?category,
        'tag': ?tag,
        if (mine) 'mine': 'true',
      };

  /// Canonical text of the combination (the view of a post depends on the viewer: `hasVoted`).
  String signature({String? userId}) => '${userId ?? ''}|$q|${category ?? ''}|${tag ?? ''}|$effectiveSort|$mine';

  @override
  bool operator ==(Object other) => other is ForumFilters && other.signature() == signature();

  @override
  int get hashCode => signature().hashCode;
}

/// FNV-1a 32 bit as 8 hex digits: unlike `String.hashCode` it is stable across runs, so it is safe in a storage key.
String stableHash(String text) {
  var h = 0x811c9dc5;
  for (final unit in text.codeUnits) {
    h ^= unit;
    h = (h * 0x01000193) & 0xFFFFFFFF;
  }
  return h.toRadixString(16).padLeft(8, '0');
}

/// `forum:list:<hash>`: first page of a filter combination.
String forumListCacheKey(ForumFilters filters, {String? userId}) => 'forum:list:${stableHash(filters.signature(userId: userId))}';

/// `forum:post:<id>`: an opened post with its replies.
String forumPostCacheKey(String postId) => 'forum:post:$postId';

const forumRecentPostsKey = 'forum:index:posts';
const forumRecentListsKey = 'forum:index:lists';
const forumMaxCachedPosts = 30;
const forumMaxCachedLists = 12;

/// Puts [id] first in the "most recent" list and returns what to keep and what to evict.
({List<String> kept, List<String> evicted}) touchRecent(List<String> current, String id, {int max = forumMaxCachedPosts}) {
  final all = [id, ...current.where((e) => e != id)];
  if (all.length <= max) return (kept: all, evicted: const <String>[]);
  return (kept: all.sublist(0, max), evicted: all.sublist(max));
}
