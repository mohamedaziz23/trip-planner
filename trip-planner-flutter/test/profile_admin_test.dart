import 'package:flutter_test/flutter_test.dart';
import 'package:trip_planner/core/models/trip_docs.dart';
import 'package:trip_planner/core/models/user.dart';
import 'package:trip_planner/features/admin/admin_models.dart';
import 'package:trip_planner/features/journal/journal_logic.dart';
import 'package:trip_planner/features/profile/profile_logic.dart';

JournalEntry entry(String id, String date, {String author = 'u1', String title = '', String mood = 'happy'}) => JournalEntry.fromJson({
      '_id': id,
      'trip': 't1',
      'author': {'_id': author, 'name': 'Sam'},
      'title': title,
      'body': 'body',
      'date': date,
      'mood': mood,
    });

void main() {
  group('profile validators', () {
    test('name', () {
      expect(validateProfileName(' a '), isNotNull);
      expect(validateProfileName('Al'), isNull);
      expect(validateProfileName('x' * 81), isNotNull);
    });

    test('passwords', () {
      expect(validateCurrentPassword(''), isNotNull);
      expect(validateCurrentPassword('x'), isNull);
      expect(validateNewPassword('short'), isNotNull);
      expect(validateNewPassword('longenough1'), isNull);
      expect(validateNewPassword('samepassword', currentPassword: 'samepassword'), isNotNull);
      expect(validatePasswordConfirmation('abc', 'abd'), isNotNull);
      expect(validatePasswordConfirmation('abc', 'abc'), isNull);
    });

    test('server url', () {
      expect(validateServerUrl(''), isNotNull);
      expect(validateServerUrl('192.168.1.20:4000'), isNotNull);
      expect(validateServerUrl('ftp://host'), isNotNull);
      expect(validateServerUrl('http://192.168.1.20:4000'), isNull);
      expect(validateServerUrl(' https://api.example.com/ '), isNull);
    });

    test('profile patch sends null for an unset country', () {
      expect(profilePatch(name: ' Sam ', baseCurrency: 'EUR', homeCountry: ''), {'name': 'Sam', 'baseCurrency': 'EUR', 'homeCountry': null});
      expect(profilePatch(name: 'Sam', baseCurrency: 'TND', homeCountry: 'TN')['homeCountry'], 'TN');
    });

    test('logout warning and pending label', () {
      expect(logoutMessage(0), isNot(contains('lose')));
      expect(logoutMessage(1), contains('1 change that has'));
      expect(logoutMessage(3), contains('3 changes that have'));
      expect(pendingLabel(0), 'Everything is synced');
      expect(pendingLabel(1), '1 change waiting to sync');
      expect(pendingLabel(2), '2 changes waiting to sync');
    });
  });

  group('journal helpers', () {
    test('body is required', () {
      expect(validateJournalBody('  \n '), isNotNull);
      expect(validateJournalBody('Great day'), isNull);
    });

    test('coordinates are rounded to 6 decimals', () {
      expect(roundCoord(48.85837011111), 48.85837);
      expect(roundCoord(-2.2945005), anyOf(-2.294501, -2.2945));
    });

    test('payload uses UTC midnight and nulls', () {
      final p = journalPayload(title: ' Day 1 ', body: ' Hello ', date: DateTime(2027, 7, 12, 18, 30), mood: 'amazing', placeId: '', photos: ['/uploads/a.jpg']);
      expect(p['title'], 'Day 1');
      expect(p['body'], 'Hello');
      expect(p['date'], '2027-07-12T00:00:00.000Z');
      expect(p['place'], isNull);
      expect(p['lat'], isNull);
      expect(p['lng'], isNull);
      expect(p['photos'], ['/uploads/a.jpg']);
      final q = journalPayload(title: '', body: 'x', date: DateTime(2027, 1, 2), mood: 'happy', placeId: 'p1', lat: 1.23456789, lng: 2.5);
      expect(q['place'], 'p1');
      expect(q['lat'], 1.234568);
      expect(q['lng'], 2.5);
    });

    test('only the author can edit', () {
      final e = entry('e1', '2027-07-12T00:00:00.000Z');
      expect(canEditEntry(e, 'u1'), isTrue);
      expect(canEditEntry(e, 'u2'), isFalse);
      expect(canEditEntry(e, null), isFalse);
    });

    test('sorted newest first, stable within a day', () {
      final sorted = sortJournal([
        entry('a', '2027-07-10T00:00:00.000Z'),
        entry('b', '2027-07-12T00:00:00.000Z'),
        entry('c', '2027-07-12T00:00:00.000Z'),
        entry('d', '2027-07-11T00:00:00.000Z'),
      ]);
      expect(sorted.map((e) => e.id), ['b', 'c', 'd', 'a']);
    });

    test('heading falls back to the long date', () {
      expect(entryHeading(entry('a', '2027-07-12T00:00:00.000Z', title: 'Louvre')), 'Louvre');
      expect(entryHeading(entry('a', '2027-07-12T00:00:00.000Z')), 'Monday 12 July');
    });
  });

  group('admin models', () {
    test('stats parse defensively', () {
      final s = AdminStats.fromJson({
        'users': 12,
        'activeUsersLast7Days': '5',
        'openReports': 2,
        'topDestinations': [
          {'country': 'FR', 'trips': 4},
          {'country': '', 'trips': 1},
          {'trips': 3},
        ],
      });
      expect(s.users, 12);
      expect(s.activeUsersLast7Days, 5);
      expect(s.trips, 0);
      expect(s.topDestinations, [('FR', 4)]);
      expect(s.tiles.length, 11);
      expect(tripCountLabel(1), '1 trip');
      expect(tripCountLabel(2), '2 trips');
    });

    test('moderation queue', () {
      final q = ModerationQueue.fromJson({
        'posts': [
          {
            '_id': 'p1',
            'title': 'Scam',
            'body': 'Buy now',
            'status': 'published',
            'isLocked': false,
            'author': {'_id': 'u1', 'name': 'Bob'},
            'reports': [
              {'_id': 'r1', 'reporter': {'_id': 'u2', 'name': 'Alice'}, 'reason': 'Spam', 'createdAt': '2027-01-01T10:00:00.000Z'},
              {'_id': 'r2', 'reporter': null, 'reason': 'Rude'},
            ],
          },
        ],
        'replies': [
          {'_id': 'c1', 'body': 'Hi', 'status': 'hidden', 'author': null, 'post': {'_id': 'p9', 'title': 'Trip to Rome'}, 'reports': []},
        ],
      });
      expect(q.isEmpty, isFalse);
      final post = q.posts.single;
      expect(post.authorName, 'Bob');
      expect(post.reports.map((r) => r.reporterName), ['Alice', 'Deleted user']);
      expect(post.threadId, 'p1');
      expect(post.actions, ['hide', 'lock', 'dismiss', 'delete']);
      final reply = q.replies.single;
      expect(reply.hidden, isTrue);
      expect(reply.authorName, 'Deleted user');
      expect(reply.threadId, 'p9');
      expect(reply.postTitle, 'Trip to Rome');
      expect(reply.actions, ['unhide', 'dismiss', 'delete']);
      expect(ModerationKind.reply.segment, 'replies');
      expect(moderationActionLabel('unlock'), 'Unlock thread');
    });

    test('users page, merge and patches', () {
      final page = AdminUserPage.fromJson({
        'items': [
          {'_id': 'u1', 'name': 'A', 'email': 'a@x.io', 'role': 'admin', 'isActive': true},
          {'_id': 'u2', 'name': 'B', 'email': 'b@x.io', 'isActive': false},
        ],
        'page': 1,
        'limit': 20,
        'total': 45,
        'pages': 3,
      });
      expect(page.hasMore, isTrue);
      expect(page.items[1].isActive, isFalse);
      final next = [const AppUser(id: 'u2', name: 'B', email: 'b@x.io'), const AppUser(id: 'u3', name: 'C', email: 'c@x.io')];
      expect(mergeUsers(page.items, next).map((u) => u.id), ['u1', 'u2', 'u3']);
      expect(userPatch(isActive: false), {'isActive': false});
      expect(userPatch(role: 'admin'), {'role': 'admin'});
      expect(toggledRole(page.items[0]), 'member');
      expect(toggledRole(page.items[1]), 'admin');
    });
  });
}
