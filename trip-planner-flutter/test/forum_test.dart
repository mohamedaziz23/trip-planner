import 'package:flutter_test/flutter_test.dart';
import 'package:trip_planner/features/forum/forum_filters.dart';
import 'package:trip_planner/features/forum/forum_models.dart';
import 'package:trip_planner/features/forum/forum_validation.dart';

Map<String, dynamic> _post({String id = 'p1', Object? author}) => {
      '_id': id,
      'title': 'Is three days enough for Lisbon?',
      'body': 'We plan to visit Lisbon in May.',
      'category': 'destinations',
      'destinationTags': ['lisbon', 'portugal'],
      'author': author ?? {'_id': 'u1', 'name': 'Ana', 'avatarUrl': null},
      'status': 'published',
      'isLocked': false,
      'upvotes': 3,
      'replyCount': 2,
      'hasVoted': true,
      'isFollowing': true,
      'editedAt': null,
      'lastActivityAt': '2027-01-02T10:00:00.000Z',
      'createdAt': '2027-01-01T10:00:00.000Z',
    };

Map<String, dynamic> _reply(String id, {String? parent, List<Map<String, dynamic>> comments = const []}) => {
      '_id': id,
      'post': 'p1',
      'parentReply': parent,
      'author': {'_id': 'u2', 'name': 'Ben', 'avatarUrl': '/uploads/b.jpg'},
      'body': 'Yes, enough.',
      'status': 'published',
      'upvotes': 1,
      'hasVoted': false,
      'editedAt': '2027-01-03T10:00:00.000Z',
      'createdAt': '2027-01-02T10:00:00.000Z',
      'comments': comments,
    };

void main() {
  group('models', () {
    test('ForumPost.fromJson', () {
      final p = ForumPost.fromJson(_post());
      expect(p.id, 'p1');
      expect(p.destinationTags, ['lisbon', 'portugal']);
      expect(p.author.name, 'Ana');
      expect(p.author.id, 'u1');
      expect(p.upvotes, 3);
      expect(p.hasVoted, isTrue);
      expect(p.isFollowing, isTrue);
      expect(p.isHidden, isFalse);
      expect(p.editedAt, isNull);
      expect(p.createdAt.isUtc, isTrue);
    });

    test('deleted author is anonymised', () {
      final p = ForumPost.fromJson(_post(author: {'_id': null, 'name': 'Deleted user', 'avatarUrl': null}));
      expect(p.author.id, isNull);
      expect(p.author.name, 'Deleted user');
      expect(ForumPost.fromJson(_post(author: 'oops')).author.name, 'Deleted user');
    });

    test('missing optional flags default to false', () {
      final json = _post()..remove('isFollowing')..remove('hasVoted');
      final p = ForumPost.fromJson(json);
      expect(p.isFollowing, isFalse);
      expect(p.hasVoted, isFalse);
    });

    test('copyWith keeps the rest', () {
      final p = ForumPost.fromJson(_post()).copyWith(upvotes: 4, hasVoted: false);
      expect(p.upvotes, 4);
      expect(p.hasVoted, isFalse);
      expect(p.title, 'Is three days enough for Lisbon?');
    });

    test('ForumThread with nested comments', () {
      final thread = ForumThread.fromJson({
        'post': _post(),
        'replies': [
          _reply('r1', comments: [_reply('c1', parent: 'r1')]),
          _reply('r2'),
        ],
      });
      expect(thread.replies.length, 2);
      expect(thread.replies.first.comments.single.id, 'c1');
      expect(thread.replies.first.comments.single.isComment, isTrue);
      expect(thread.replies.first.maxLength, forumReplyMax);
      expect(thread.replies.first.comments.single.maxLength, forumCommentMax);
      expect(thread.replies.first.editedAt, isNotNull);
      expect(countReplies(thread.replies), 3);
    });

    test('patchReply updates a reply or a comment anywhere in the tree', () {
      final replies = [
        ForumReply.fromJson(_reply('r1', comments: [_reply('c1', parent: 'r1')])),
        ForumReply.fromJson(_reply('r2')),
      ];
      final a = patchReply(replies, 'c1', (r) => r.copyWith(upvotes: 9, hasVoted: true));
      expect(a.first.comments.single.upvotes, 9);
      expect(a.first.upvotes, 1);
      final b = patchReply(replies, 'r2', (r) => r.copyWith(upvotes: 5));
      expect(b.last.upvotes, 5);
      expect(b.first.comments.single.upvotes, 1);
    });

    test('ForumPostPage and tags', () {
      final page = ForumPostPage.fromJson({
        'items': [_post(), _post(id: 'p2')],
        'page': 1,
        'limit': 15,
        'total': 40,
        'pages': 3,
      });
      expect(page.items.length, 2);
      expect(page.hasMore, isTrue);
      expect(ForumPostPage.fromJson({'items': [], 'page': 3, 'pages': 3}).hasMore, isFalse);
      final tag = ForumTag.fromJson({'tag': 'lisbon', 'count': 7});
      expect(tag.tag, 'lisbon');
      expect(tag.count, 7);
    });
  });

  group('tags', () {
    test('normaliseTags trims, lowercases, dedupes and keeps 5 (like uniqTags)', () {
      expect(normaliseTags([' Lisbon ', 'LISBON', 'Porto', '', '  ']), ['lisbon', 'porto']);
      expect(normaliseTags(['a', 'b', 'c', 'd', 'e', 'f', 'g']), ['a', 'b', 'c', 'd', 'e']);
      expect(normaliseTags(['a', 'b', 'c'], limit: 2), ['a', 'b']);
    });

    test('splitTagInput splits on commas', () {
      expect(splitTagInput('Lisbon, Portugal ,, sintra'), ['lisbon', 'portugal', 'sintra']);
      expect(splitTagInput('  '), isEmpty);
    });
  });

  group('validation (API messages)', () {
    test('title 10 to 120', () {
      expect(validateTitle('short'), 'Title must be 10 to 120 characters');
      expect(validateTitle('   short   '), isNotNull);
      expect(validateTitle('a' * 10), isNull);
      expect(validateTitle('a' * 120), isNull);
      expect(validateTitle('a' * 121), 'Title must be 10 to 120 characters');
    });

    test('body 20 to 5000', () {
      expect(validateBody('too short'), 'Body must be 20 to 5000 characters');
      expect(validateBody('a' * 20), isNull);
      expect(validateBody('a' * 5001), isNotNull);
    });

    test('tags 1 to 5', () {
      expect(validateTags([]), 'Add at least one destination tag');
      expect(validateTags(['a']), isNull);
      expect(validateTags(['a', 'b', 'c', 'd', 'e', 'f']), 'Five destinations at most');
      expect(validateTags(['a' * 61]), isNotNull);
    });

    test('report reason 3 to 500', () {
      expect(validateReason('ab'), isNotNull);
      expect(validateReason(' abc '), isNull);
      expect(validateReason('a' * 501), isNotNull);
    });

    test('reply 1 to 5000, comment 1 to 500', () {
      expect(validateReplyBody('   ', max: forumReplyMax), isNotNull);
      expect(validateReplyBody('ok', max: forumReplyMax), isNull);
      expect(validateReplyBody('a' * 501, max: forumCommentMax), 'Max 500 characters');
      expect(validateReplyBody('a' * 501, max: forumReplyMax), isNull);
    });
  });

  group('filters', () {
    test('default sort depends on the search text', () {
      expect(const ForumFilters().effectiveSort, 'recent');
      expect(const ForumFilters(q: 'lisbon').effectiveSort, 'relevance');
      expect(const ForumFilters(sort: 'relevance').effectiveSort, 'recent');
      expect(const ForumFilters(q: 'x', sort: 'top').effectiveSort, 'top');
    });

    test('withQuery resets the sort, other changes keep it', () {
      final f = const ForumFilters(sort: 'top').withQuery('  lisbon ');
      expect(f.q, 'lisbon');
      expect(f.sort, isNull);
      expect(const ForumFilters(sort: 'top').withTag('porto').sort, 'top');
      expect(const ForumFilters(category: 'food').withCategory(null).category, isNull);
    });

    test('query string only carries the active filters', () {
      expect(const ForumFilters().toQuery(), {'page': 1, 'limit': 15, 'sort': 'recent'});
      final q = const ForumFilters(q: 'beach', category: 'food', tag: 'lisbon', mine: true).toQuery(page: 2, limit: 10);
      expect(q, {'page': 2, 'limit': 10, 'sort': 'relevance', 'q': 'beach', 'category': 'food', 'tag': 'lisbon', 'mine': 'true'});
    });

    test('hasFilters and equality', () {
      expect(const ForumFilters().hasFilters, isFalse);
      expect(const ForumFilters(tag: 'x').hasFilters, isTrue);
      expect(const ForumFilters(q: 'a'), const ForumFilters(q: 'a'));
      expect(const ForumFilters(q: 'a') == const ForumFilters(q: 'b'), isFalse);
    });
  });

  group('offline cache keys', () {
    test('stableHash is deterministic', () {
      expect(stableHash('abc'), stableHash('abc'));
      expect(stableHash('abc'), isNot(stableHash('abd')));
      expect(stableHash('hello'), hasLength(8));
      expect(stableHash(''), '811c9dc5');
    });

    test('list key depends on filters and on the viewer', () {
      const a = ForumFilters(tag: 'lisbon');
      expect(forumListCacheKey(a), forumListCacheKey(const ForumFilters(tag: 'lisbon')));
      expect(forumListCacheKey(a), startsWith('forum:list:'));
      expect(forumListCacheKey(a), isNot(forumListCacheKey(const ForumFilters(tag: 'porto'))));
      expect(forumListCacheKey(a, userId: 'u1'), isNot(forumListCacheKey(a, userId: 'u2')));
      // "recent" by default and explicitly: same view, same key
      expect(forumListCacheKey(const ForumFilters()), forumListCacheKey(const ForumFilters(sort: 'recent')));
    });

    test('post key', () {
      expect(forumPostCacheKey('abc'), 'forum:post:abc');
    });

    test('touchRecent keeps the 30 most recent and reports the evicted ones', () {
      final ids = [for (var i = 0; i < 30; i++) 'p$i'];
      final r = touchRecent(ids, 'new');
      expect(r.kept.length, 30);
      expect(r.kept.first, 'new');
      expect(r.evicted, ['p29']);

      final again = touchRecent(ids, 'p5');
      expect(again.kept.first, 'p5');
      expect(again.kept.length, 30);
      expect(again.evicted, isEmpty);

      expect(touchRecent(const [], 'a').kept, ['a']);
    });
  });
}
