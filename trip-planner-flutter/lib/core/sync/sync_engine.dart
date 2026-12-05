import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../api/api_client.dart';
import '../api/api_exception.dart';
import '../auth/auth_controller.dart';
import '../db/local_db.dart';
import '../util/json.dart';

/// Visible sync state: offline / pending changes / syncing / synced.
class SyncStatus {
  const SyncStatus({
    this.online = true,
    this.syncing = false,
    this.pending = 0,
    this.lastSyncedAt,
    this.lastError,
    this.needsLogin = false,
  });

  final bool online;
  final bool syncing;
  final int pending;
  final DateTime? lastSyncedAt;
  final String? lastError;
  final bool needsLogin;

  SyncStatus copyWith({
    bool? online,
    bool? syncing,
    int? pending,
    DateTime? lastSyncedAt,
    String? lastError,
    bool clearError = false,
    bool? needsLogin,
  }) =>
      SyncStatus(
        online: online ?? this.online,
        syncing: syncing ?? this.syncing,
        pending: pending ?? this.pending,
        lastSyncedAt: lastSyncedAt ?? this.lastSyncedAt,
        lastError: clearError ? null : (lastError ?? this.lastError),
        needsLogin: needsLogin ?? this.needsLogin,
      );
}

enum NoticeKind { info, error, conflict }

/// A message the UI should show (a write was rejected, a conflict was resolved...).
class SyncNotice {
  const SyncNotice(this.kind, this.message);
  final NoticeKind kind;
  final String message;
}

/// Result of an offline currency estimate.
class RateEstimate {
  const RateEstimate(this.amountInBase, this.rateUsed, this.estimated);
  final double amountInBase;
  final double rateUsed;
  final bool estimated;
}

final syncProvider = NotifierProvider<SyncEngine, SyncStatus>(SyncEngine.new);

/// Offline-first synchronisation. Counterpart of `trip-planner-web/src/lib/sync.ts`.
///
/// - writes are applied to the local database first, then queued in the outbox;
/// - the outbox is replayed in order when the connection is back (connectivity event,
///   a reachability check every 15 s, the app coming back to the foreground, or the sync button);
/// - conflicts are last-write-wins: the API answers `409` with its copy, which is kept.
class SyncEngine extends Notifier<SyncStatus> {
  final _notices = StreamController<SyncNotice>.broadcast();
  Timer? _timer;
  StreamSubscription<List<ConnectivityResult>>? _connectivity;
  Future<void>? _flushing;
  bool _started = false;

  ApiClient get _api => ref.read(apiClientProvider);

  Stream<SyncNotice> get notices => _notices.stream;

  @override
  SyncStatus build() {
    ref.onDispose(() {
      _timer?.cancel();
      _connectivity?.cancel();
      _notices.close();
    });
    return SyncStatus(pending: LocalDb.pendingCount());
  }

  void _notify(NoticeKind kind, String message) {
    if (!_notices.isClosed) _notices.add(SyncNotice(kind, message));
  }

  void _refreshPending() => state = state.copyWith(pending: LocalDb.pendingCount());

  // ------------------------------------------------------------------ lifecycle
  /// Wires connectivity events and periodic retries. Call once after the first frame.
  Future<void> start() async {
    if (_started) return;
    _started = true;
    final initial = await Connectivity().checkConnectivity();
    state = state.copyWith(online: _hasNetwork(initial), pending: LocalDb.pendingCount());
    _connectivity = Connectivity().onConnectivityChanged.listen((results) {
      if (_hasNetwork(results)) {
        state = state.copyWith(online: true);
        unawaited(flushOutbox());
      } else {
        state = state.copyWith(online: false);
      }
    });
    _timer = Timer.periodic(const Duration(seconds: 15), (_) {
      if (!state.online) {
        unawaited(_checkReachable());
      } else if (state.pending > 0) {
        unawaited(flushOutbox());
      }
    });
    unawaited(flushOutbox());
  }

  /// Call when the app returns to the foreground.
  void onResume() => unawaited(flushOutbox());

  bool _hasNetwork(List<ConnectivityResult> r) => r.any((c) => c != ConnectivityResult.none);

  /// Cheap request that tells whether the API is reachable.
  Future<void> _checkReachable() async {
    try {
      await _api.get('/push/public-key', auth: false);
      state = state.copyWith(online: true);
      unawaited(flushOutbox());
    } catch (_) {
      // still offline
    }
  }

  void markOffline() {
    if (state.online) state = state.copyWith(online: false);
  }

  void markOnline() {
    if (!state.online) state = state.copyWith(online: true);
  }

  // ------------------------------------------------------------------ local writes
  String get _now => DateTime.now().toUtc().toIso8601String();

  Future<void> _enqueue(OutboxOp op) async {
    await LocalDb.addOp(op);
    _refreshPending();
    unawaited(flushOutbox());
  }

  /// Creates a document locally and queues it for the API. `doc` must contain `_id` (see `objectId()`).
  Future<void> createDoc(Entity entity, String tripId, Map<String, dynamic> doc, Map<String, dynamic> payload) async {
    final id = str(doc['_id']);
    await LocalDb.put(entity, {'createdAt': _now, 'updatedAt': _now, ...doc});
    await _enqueue(OutboxOp(entity: entity, op: 'create', tripId: tripId, docId: id, payload: {'_id': id, ...payload}, at: DateTime.now().toUtc()));
  }

  /// Applies `changes` locally and queues a PATCH with the last-write-wins timestamp.
  /// `localExtra` is only stored locally (display values such as a populated author).
  Future<void> updateDoc(Entity entity, String tripId, String id, Map<String, dynamic> changes, {Map<String, dynamic> localExtra = const {}}) async {
    await LocalDb.merge(entity, id, {...changes, ...localExtra, 'updatedAt': _now});
    await _enqueue(OutboxOp(entity: entity, op: 'update', tripId: tripId, docId: id, payload: changes, at: DateTime.now().toUtc()));
  }

  Future<void> deleteDoc(Entity entity, String tripId, String id) async {
    await LocalDb.delete(entity, id);
    if (entity == Entity.trips) await LocalDb.removeTripLocally(id, includeTrip: false);
    await _enqueue(OutboxOp(entity: entity, op: 'delete', tripId: tripId, docId: id, at: DateTime.now().toUtc()));
  }

  // ------------------------------------------------------------------ replay
  String _endpoint(OutboxOp op) {
    if (op.entity == Entity.trips) return op.op == 'create' ? '/trips' : '/trips/${op.docId}';
    final base = '/trips/${op.tripId}/${op.entity.segment}';
    return op.op == 'create' ? base : '$base/${op.docId}';
  }

  /// Replays queued writes in order. Stops at the first network failure (retried later);
  /// drops writes the API rejects; on 409 keeps the server version (last-write-wins).
  Future<void> flushOutbox() => _flushing ??= _flush().whenComplete(() {
        _flushing = null;
        state = state.copyWith(syncing: false);
      });

  Future<void> _flush() async {
    if (ref.read(authProvider).status != AuthStatus.authenticated) return;
    final ops = LocalDb.ops();
    if (ops.isEmpty) return;
    state = state.copyWith(syncing: true, clearError: true);
    final createdTrips = <String>[];

    for (final op in ops) {
      try {
        final method = op.op == 'create' ? 'POST' : (op.op == 'update' ? 'PATCH' : 'DELETE');
        final Object? body = op.op == 'update'
            ? {...?op.payload, 'clientUpdatedAt': op.at.toIso8601String()}
            : (op.op == 'create' ? op.payload : null);
        final res = await _api.request(method, _endpoint(op), body: body);
        await LocalDb.deleteOp(op.key!);
        final stillPending = LocalDb.ops().any((o) => o.docId == op.docId);
        if (op.op != 'delete' && res.data is Map && !stillPending) await LocalDb.put(op.entity, asMap(res.data));
        if (op.entity == Entity.trips && op.op == 'create') createdTrips.add(op.docId);
        state = state.copyWith(online: true, needsLogin: false);
      } on NetworkException catch (err) {
        op.attempts++;
        op.lastError = err.message;
        await LocalDb.updateOp(op);
        state = state.copyWith(online: false, lastError: err.message);
        break;
      } on ApiException catch (err) {
        if (err.status == 401) {
          state = state.copyWith(needsLogin: true, lastError: 'Session expired - log in again to sync');
          break;
        }
        if (err.status >= 500 || err.status == 429) {
          op.attempts++;
          op.lastError = err.message;
          await LocalDb.updateOp(op);
          state = state.copyWith(lastError: err.message);
          break;
        }
        await LocalDb.deleteOp(op.key!);
        if (err.status == 409 && err.data is Map) {
          await LocalDb.put(op.entity, asMap(err.data));
          _notify(NoticeKind.conflict, 'Someone changed this item more recently - their version was kept');
        } else if (err.status == 404) {
          await LocalDb.delete(op.entity, op.docId);
        } else {
          if (op.op == 'create') await LocalDb.delete(op.entity, op.docId);
          _notify(NoticeKind.error, 'A change could not be saved: ${err.message}');
        }
      }
    }

    // the server generates the checklist of a new trip: fetch it
    for (final id in createdTrips) {
      try {
        await pullTrip(id);
      } catch (_) {
        // retried the next time the trip is opened
      }
    }
    final remaining = LocalDb.pendingCount();
    state = state.copyWith(syncing: false, pending: remaining, lastSyncedAt: remaining == 0 ? DateTime.now() : null);
  }

  // ------------------------------------------------------------------ pull from the API
  /// Downloads a trip with all its children so it stays fully readable offline.
  /// Throws [NetworkException] when offline, [ApiException] (403/404...) otherwise.
  Future<Map<String, dynamic>> pullTrip(String tripId) async {
    final Map<String, dynamic> bundle;
    try {
      bundle = asMap(await _api.get('/trips/$tripId/full'));
    } on NetworkException {
      markOffline();
      rethrow;
    }
    markOnline();
    final pending = LocalDb.pendingDocIds(tripId: tripId);
    final trip = asMap(bundle['trip']);
    if (!pending.contains(tripId)) await LocalDb.put(Entity.trips, trip);
    final pairs = <(Entity, String)>[
      (Entity.places, 'places'),
      (Entity.expenses, 'expenses'),
      (Entity.checklist, 'checklist'),
      (Entity.journal, 'journal'),
    ];
    for (final (entity, key) in pairs) {
      final docs = asMapList(bundle[key]);
      final serverIds = docs.map((d) => str(d['_id'])).toSet();
      final local = LocalDb.idsOfTrip(entity, tripId);
      await LocalDb.deleteAll(entity, local.where((id) => !serverIds.contains(id) && !pending.contains(id)));
      await LocalDb.putAll(entity, docs.where((d) => !pending.contains(str(d['_id']))));
    }
    await LocalDb.setMeta('trip:$tripId:pulledAt', _now);
    return bundle;
  }

  /// Refreshes the list of trips the user belongs to.
  Future<List<Map<String, dynamic>>> pullTrips() async {
    final Map<String, dynamic> page;
    try {
      page = asMap(await _api.get('/trips', query: {'limit': 100, 'sort': '-startDate'}));
    } on NetworkException {
      markOffline();
      rethrow;
    }
    final items = asMapList(page['items']);
    final pending = LocalDb.pendingDocIds();
    final serverIds = items.map((t) => str(t['_id'])).toSet();
    for (final doc in LocalDb.list(Entity.trips)) {
      final id = str(doc['_id']);
      if (!serverIds.contains(id) && !pending.contains(id)) await LocalDb.removeTripLocally(id);
    }
    await LocalDb.putAll(Entity.trips, items.where((t) => !pending.contains(str(t['_id']))));
    markOnline();
    return items;
  }

  // ------------------------------------------------------------------ exchange rates (offline estimates)
  /// Latest rates for `base` (cached for offline use). Returns null when never loaded.
  Future<Map<String, dynamic>?> loadRates(String base) async {
    try {
      final table = asMap(await _api.get('/rates', query: {'base': base}, auth: false));
      await LocalDb.setMeta('rates:$base', table);
      return table;
    } catch (_) {
      final cached = LocalDb.getMeta('rates:$base');
      return cached is Map ? asMap(cached) : null;
    }
  }

  /// Offline estimate of a conversion, using the last cached rates.
  RateEstimate estimateInBase(num amount, String currency, String base) {
    if (currency == base) return RateEstimate(amount.toDouble(), 1, false);
    final cached = LocalDb.getMeta('rates:$base');
    final per = cached is Map ? dblOrNull(asMap(asMap(cached)['rates'])[currency]) : null;
    if (per == null || per == 0) return RateEstimate(amount.toDouble(), 1, true);
    final rate = 1 / per;
    return RateEstimate((amount * rate * 100).round() / 100, rate, true);
  }
}
