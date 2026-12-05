import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api/api_client.dart';
import '../../core/api/api_exception.dart';
import '../../core/auth/auth_controller.dart';
import '../../core/db/local_db.dart';
import '../../core/util/json.dart';
import 'forum_filters.dart';
import 'forum_models.dart';

/// Result of a read: [offline] is true when the data comes from the local copy.
class ForumListResult {
  const ForumListResult(this.page, {this.offline = false});
  final ForumPostPage page;
  final bool offline;
}

class ForumThreadResult {
  const ForumThreadResult(this.thread, {this.offline = false});
  final ForumThread thread;
  final bool offline;
}

/// Value of a vote toggle (`POST .../vote`).
class VoteResult {
  const VoteResult(this.upvotes, this.hasVoted);
  final int upvotes;
  final bool hasVoted;
}

/// Bumped after every write so that the list (kept alive in the bottom navigation) reloads.
final forumVersionProvider = NotifierProvider<ForumVersion, int>(ForumVersion.new);

class ForumVersion extends Notifier<int> {
  @override
  int build() => 0;

  void bump() => state++;
}

final forumRepositoryProvider = Provider<ForumRepository>((ref) => ForumRepository(ref.watch(apiClientProvider), () => ref.read(authProvider).user?.id));

/// Forum API calls and the offline copy of what was read.
///
/// Reads are public (`optionalAuth`, so `hasVoted` / `isFollowing` are right for a logged-in user); the
/// last successful first page of every filter combination and the 30 latest opened posts are kept in
/// `LocalDb` meta and served when the API is unreachable. Writes are online only.
class ForumRepository {
  ForumRepository(this._api, this._userId);

  final ApiClient _api;
  final String? Function() _userId;

  // ------------------------------------------------------------------ reads
  Future<ForumListResult> fetchPosts(ForumFilters filters, {int page = 1, int limit = 15}) async {
    final key = forumListCacheKey(filters, userId: _userId());
    try {
      final data = asMap(await _api.get('/forum/posts', query: filters.toQuery(page: page, limit: limit), optionalAuth: true));
      if (page == 1) await _remember(key, data, forumRecentListsKey, forumMaxCachedLists);
      return ForumListResult(ForumPostPage.fromJson(data));
    } on NetworkException {
      final cached = page == 1 ? LocalDb.getMeta(key) : null;
      if (cached is Map) return ForumListResult(ForumPostPage.fromJson(asMap(cached)), offline: true);
      rethrow;
    }
  }

  Future<List<ForumTag>> fetchTags() async {
    final data = await _api.get('/forum/tags', optionalAuth: true);
    return asMapList(data).map(ForumTag.fromJson).toList();
  }

  Future<ForumThreadResult> fetchThread(String id) async {
    final key = forumPostCacheKey(id);
    try {
      final data = asMap(await _api.get('/forum/posts/$id', optionalAuth: true));
      await _remember(key, data, forumRecentPostsKey, forumMaxCachedPosts);
      return ForumThreadResult(ForumThread.fromJson(data));
    } on NetworkException {
      final cached = LocalDb.getMeta(key);
      if (cached is Map) return ForumThreadResult(ForumThread.fromJson(asMap(cached)), offline: true);
      rethrow;
    }
  }

  /// Stores [data] under [key] and evicts the oldest entries of the index [indexKey].
  Future<void> _remember(String key, Map<String, dynamic> data, String indexKey, int max) async {
    try {
      await LocalDb.setMeta(key, data);
      final current = strList(LocalDb.getMeta(indexKey));
      final recent = touchRecent(current, key, max: max);
      for (final old in recent.evicted) {
        await LocalDb.deleteMeta(old);
      }
      await LocalDb.setMeta(indexKey, recent.kept);
    } catch (_) {
      // the offline copy is a bonus: never fail a read because it could not be saved
    }
  }

  // ------------------------------------------------------------------ posts (online only)
  Future<ForumPost> createPost({required String title, required String body, required String category, required List<String> tags}) async {
    final data = await _api.post('/forum/posts', body: {'title': title, 'body': body, 'category': category, 'destinationTags': tags});
    return ForumPost.fromJson(asMap(data));
  }

  Future<void> updatePost(String id, {required String title, required String body, required String category, required List<String> tags}) async {
    await _api.patch('/forum/posts/$id', body: {'title': title, 'body': body, 'category': category, 'destinationTags': tags});
  }

  Future<void> deletePost(String id) async {
    await _api.delete('/forum/posts/$id');
    await LocalDb.deleteMeta(forumPostCacheKey(id));
  }

  Future<VoteResult> votePost(String id) async => _vote('/forum/posts/$id/vote');

  Future<VoteResult> voteReply(String id) async => _vote('/forum/replies/$id/vote');

  Future<VoteResult> _vote(String path) async {
    final data = asMap(await _api.post(path));
    return VoteResult(integer(data['upvotes']), boolean(data['hasVoted']));
  }

  /// Follow / unfollow (unfollow also mutes notifications of the thread). Returns the API message.
  Future<ApiResult> setFollow(String id, {required bool follow}) => _api.request(follow ? 'POST' : 'DELETE', '/forum/posts/$id/follow');

  Future<String> reportPost(String id, String reason) async => (await _api.request('POST', '/forum/posts/$id/report', body: {'reason': reason.trim()})).message;

  Future<String> reportReply(String id, String reason) async => (await _api.request('POST', '/forum/replies/$id/report', body: {'reason': reason.trim()})).message;

  // ------------------------------------------------------------------ replies (online only)
  Future<void> reply(String postId, String body, {String? parentReply}) async {
    await _api.post('/forum/posts/$postId/replies', body: {'body': body.trim(), 'parentReply': parentReply});
  }

  Future<void> editReply(String id, String body) async {
    await _api.patch('/forum/replies/$id', body: {'body': body.trim()});
  }

  Future<void> deleteReply(String id) async {
    await _api.delete('/forum/replies/$id');
  }
}
