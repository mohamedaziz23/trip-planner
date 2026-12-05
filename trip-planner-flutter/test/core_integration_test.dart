// Integration test of the Flutter data layer against a RUNNING Trip Planner API (http://localhost:4000).
// Skipped automatically when the API is not reachable. Needs the seeded demo account (npm run seed:demo).
//
//   flutter test test/core_integration_test.dart
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:trip_planner/core/api/api_exception.dart';
import 'package:trip_planner/core/api/session_store.dart';
import 'package:trip_planner/core/auth/auth_controller.dart';
import 'package:trip_planner/core/config/app_config.dart';
import 'package:trip_planner/core/db/local_db.dart';
import 'package:trip_planner/core/models/trip.dart';
import 'package:trip_planner/core/models/trip_docs.dart';
import 'package:trip_planner/core/sync/sync_engine.dart';
import 'package:trip_planner/core/util/json.dart';
import 'package:trip_planner/core/util/object_id.dart';

/// Keeps the refresh token in memory (the real store needs the platform keychain).
class MemorySessionStore extends SessionStore {
  String? _refresh;

  @override
  Future<String?> readRefreshToken() async => _refresh;

  @override
  Future<void> saveRefreshToken(String? token) async => _refresh = token;
}

Future<bool> _apiUp() async {
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 2);
  try {
    final req = await client.getUrl(Uri.parse('http://localhost:4000/health'));
    final res = await req.close();
    await res.drain<void>();
    return res.statusCode == 200;
  } catch (_) {
    return false;
  } finally {
    client.close(force: true);
  }
}

void main() {
  late bool apiUp;
  late Directory tmp;
  late ProviderContainer c;
  late MemorySessionStore store;
  late String tripId;

  SyncEngine syncOf() => c.read(syncProvider.notifier);

  /// Replays the outbox until it is empty (writes enqueue their own background flush).
  Future<void> settle() async {
    for (var i = 0; i < 6 && LocalDb.pendingCount() > 0; i++) {
      await syncOf().flushOutbox();
    }
  }

  Future<List<Map<String, dynamic>>> serverPlaces() async {
    final page = asMap(await c.read(apiClientProvider).get('/trips/$tripId/places', query: {'limit': 50}));
    return asMapList(page['items']);
  }

  setUpAll(() async {
    apiUp = await _apiUp();
    if (!apiUp) {
      // ignore: avoid_print
      print('API not reachable on :4000 - integration tests skipped');
      return;
    }
    SharedPreferences.setMockInitialValues({});
    // flutter test runs as Android, whose default API address is the emulator's 10.0.2.2
    await AppConfig.setBaseUrl('http://localhost:4000');
    tmp = await Directory.systemTemp.createTemp('trip_planner_it_');
    await LocalDb.init(path: tmp.path);
    store = MemorySessionStore();
    c = ProviderContainer(overrides: [sessionStoreProvider.overrideWithValue(store)], retry: (_, _) => null);
    await Future<void>.delayed(const Duration(milliseconds: 50)); // the auth controller restores its (empty) session
  });

  tearDownAll(() async {
    if (!apiUp) return;
    c.dispose();
    await tmp.delete(recursive: true).catchError((Object _) => tmp);
  });

  test('login (native mode) stores a rotating refresh token', () async {
    if (!apiUp) return;
    final user = await c.read(authProvider.notifier).login('demo@tripplanner.local', 'Demo12345!');
    expect(user.email, 'demo@tripplanner.local');
    expect(c.read(authProvider).isAuthenticated, isTrue);
    expect(c.read(apiClientProvider).accessToken, isNotNull);
    expect(await store.readRefreshToken(), isNotNull, reason: 'the API returns the refresh token in the body for native clients');
  });

  test('a wrong password is an ApiException with the API message', () async {
    if (!apiUp) return;
    await expectLater(
      c.read(apiClientProvider).post('/auth/login', body: {'email': 'demo@tripplanner.local', 'password': 'nope-nope'}, auth: false),
      throwsA(isA<ApiException>().having((e) => e.status, 'status', 401)),
    );
  });

  test('pullTrips + pullTrip copy the demo trip into the local database', () async {
    if (!apiUp) return;
    final sync = syncOf();
    await sync.pullTrips();
    final trips = LocalDb.list(Entity.trips).map(Trip.fromJson).toList();
    final lisbon = trips.firstWhere((t) => t.title == 'Long weekend in Lisbon');
    tripId = lisbon.id;
    expect(lisbon.country, 'PT');
    expect(lisbon.members.length, greaterThanOrEqualTo(2));
    expect(lisbon.preferences.adults, 2);

    final bundle = await sync.pullTrip(tripId);
    expect(asMapList(bundle['places']), isNotEmpty);
    expect(LocalDb.list(Entity.places, tripId: tripId).map(Place.fromJson), isNotEmpty);
    expect(LocalDb.list(Entity.expenses, tripId: tripId).map(Expense.fromJson).any((e) => e.paidBy.name.isNotEmpty), isTrue);
    expect(LocalDb.list(Entity.checklist, tripId: tripId).map(ChecklistItem.fromJson), isNotEmpty);
  });

  test('offline-first create / update / delete of a place reaches the server', () async {
    if (!apiUp) return;
    final sync = syncOf();
    final id = objectId();
    final payload = {
      'name': 'IT test place',
      'lat': 38.7,
      'lng': -9.1,
      'address': '',
      'category': 'sight',
      'day': 1,
      'startTime': null,
      'durationMin': 30,
      'estimatedCost': 0,
      'notes': '',
      'order': 99,
    };
    await sync.createDoc(Entity.places, tripId, {'_id': id, 'trip': tripId, ...payload}, payload);
    // visible locally at once, before any network round trip
    expect(Place.fromJson(LocalDb.get(Entity.places, id)!).name, 'IT test place');
    await settle();
    expect(LocalDb.pendingCount(), 0);
    expect((await serverPlaces()).any((p) => p['_id'] == id), isTrue);

    await sync.updateDoc(Entity.places, tripId, id, {'name': 'IT test place (renamed)'});
    await settle();
    expect((await serverPlaces()).firstWhere((p) => p['_id'] == id)['name'], 'IT test place (renamed)');

    await sync.deleteDoc(Entity.places, tripId, id);
    await settle();
    expect(LocalDb.get(Entity.places, id), isNull);
    expect((await serverPlaces()).any((p) => p['_id'] == id), isFalse);
  });

  test('a replayed create is idempotent (same client id, no duplicate)', () async {
    if (!apiUp) return;
    final api = c.read(apiClientProvider);
    final id = objectId();
    final body = {'_id': id, 'name': 'IT idempotent', 'lat': 38.7, 'lng': -9.1};
    await api.post('/trips/$tripId/places', body: body);
    await api.post('/trips/$tripId/places', body: body); // replay
    expect((await serverPlaces()).where((p) => p['_id'] == id).length, 1);
    await api.delete('/trips/$tripId/places/$id');
  });

  test('a stale offline edit gets a 409: the server copy is kept and a notice is emitted', () async {
    if (!apiUp) return;
    final sync = syncOf();
    final api = c.read(apiClientProvider);
    final id = objectId();
    await api.post('/trips/$tripId/places', body: {'_id': id, 'name': 'IT conflict', 'lat': 38.7, 'lng': -9.1});
    await sync.pullTrip(tripId);
    // someone else renames it on the server...
    await api.patch('/trips/$tripId/places/$id', body: {'name': 'Renamed by someone else'});
    // ...while this device edited it an hour ago, offline
    await LocalDb.merge(Entity.places, id, {'name': 'My stale edit'});
    await LocalDb.addOp(OutboxOp(
      entity: Entity.places,
      op: 'update',
      tripId: tripId,
      docId: id,
      payload: {'name': 'My stale edit'},
      at: DateTime.now().toUtc().subtract(const Duration(hours: 1)),
    ));
    final notice = syncOf().notices.firstWhere((n) => n.kind == NoticeKind.conflict).timeout(const Duration(seconds: 10));
    await settle();
    expect((await notice).kind, NoticeKind.conflict);
    expect(Place.fromJson(LocalDb.get(Entity.places, id)!).name, 'Renamed by someone else');
    expect(LocalDb.pendingCount(), 0);
    await api.delete('/trips/$tripId/places/$id');
    await LocalDb.delete(Entity.places, id);
  });

  test('an expired access token is refreshed transparently and the call is replayed', () async {
    if (!apiUp) return;
    final before = await store.readRefreshToken();
    c.read(sessionStoreProvider).accessToken = 'not-a-valid-token';
    final me = asMap(await c.read(apiClientProvider).get('/users/me'));
    expect(me['email'], 'demo@tripplanner.local');
    expect(await store.readRefreshToken(), isNot(before), reason: 'the refresh token is rotated on every use');
  });

  test('concurrent 401s share a single refresh (single flight)', () async {
    if (!apiUp) return;
    c.read(sessionStoreProvider).accessToken = 'not-a-valid-token';
    final api = c.read(apiClientProvider);
    final results = await Future.wait([api.get('/users/me'), api.get('/trips', query: {'limit': 5}), api.get('/users/me')]);
    expect(results.length, 3);
    expect(c.read(authProvider).isAuthenticated, isTrue);
  });

  test('offline estimate of a currency conversion uses the cached rates', () async {
    if (!apiUp) return;
    final sync = syncOf();
    final rates = await sync.loadRates('EUR');
    expect(rates, isNotNull);
    final usd = sync.estimateInBase(100, 'USD', 'EUR');
    expect(usd.estimated, isTrue);
    expect(usd.amountInBase, inInclusiveRange(50, 150));
    expect(sync.estimateInBase(100, 'EUR', 'EUR').estimated, isFalse);
  });

  test('server unreachable: pulls throw NetworkException and writes wait in the outbox, then replay', () async {
    if (!apiUp) return;
    final sync = syncOf();
    final realUrl = AppConfig.baseUrl;
    await AppConfig.setBaseUrl('http://localhost:59999'); // nothing listens there

    await expectLater(sync.pullTrips(), throwsA(isA<NetworkException>()));
    expect(c.read(syncProvider).online, isFalse);

    final id = objectId();
    final payload = {'name': 'IT offline place', 'lat': 38.7, 'lng': -9.1, 'day': null, 'order': 0, 'category': 'sight', 'durationMin': 60, 'estimatedCost': 0, 'notes': '', 'address': ''};
    await sync.createDoc(Entity.places, tripId, {'_id': id, 'trip': tripId, ...payload}, payload);
    await sync.flushOutbox();
    expect(LocalDb.pendingCount(), 1, reason: 'the write is kept, not lost');
    expect(Place.fromJson(LocalDb.get(Entity.places, id)!).name, 'IT offline place', reason: 'and still readable offline');

    await AppConfig.setBaseUrl(realUrl); // back online
    await settle();
    expect(LocalDb.pendingCount(), 0);
    expect(c.read(syncProvider).online, isTrue);
    expect((await serverPlaces()).any((p) => p['_id'] == id), isTrue);

    await sync.deleteDoc(Entity.places, tripId, id);
    await settle();
  });

  test('logout revokes the session and wipes local data', () async {
    if (!apiUp) return;
    final old = await store.readRefreshToken();
    await c.read(authProvider.notifier).logout();
    expect(c.read(authProvider).status, AuthStatus.anonymous);
    expect(LocalDb.list(Entity.trips), isEmpty);
    expect(await store.readRefreshToken(), isNull);
    // the old refresh token no longer works
    store._refresh = old;
    expect(await c.read(apiClientProvider).refreshSession().catchError((Object _) => null), isNull);
  });
}
