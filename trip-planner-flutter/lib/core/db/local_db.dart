import 'dart:convert';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:hive_ce/hive_ce.dart';
import 'package:path_provider/path_provider.dart';

import '../util/json.dart';

/// The kinds of documents kept offline (one box each, JSON documents keyed by `_id`).
enum Entity {
  trips,
  places,
  expenses,
  checklist,
  journal;

  /// URL segment under `/trips/:tripId/` (trips live at `/trips`).
  String get segment => name;
}

/// A write made by the user, waiting to be replayed against the API.
class OutboxOp {
  OutboxOp({
    this.key,
    required this.entity,
    required this.op,
    required this.tripId,
    required this.docId,
    this.payload,
    required this.at,
    this.attempts = 0,
    this.lastError,
  });

  /// Hive key (insertion order = replay order). Null until stored.
  int? key;
  final Entity entity;

  /// `create`, `update` or `delete`
  final String op;
  final String tripId;
  final String docId;
  final Map<String, dynamic>? payload;

  /// Time of the user's change: sent as `clientUpdatedAt` for last-write-wins.
  final DateTime at;
  int attempts;
  String? lastError;

  Map<String, dynamic> toJson() => {
        'entity': entity.name,
        'op': op,
        'tripId': tripId,
        'docId': docId,
        'payload': payload,
        'at': at.toUtc().toIso8601String(),
        'attempts': attempts,
        'lastError': lastError,
      };

  factory OutboxOp.fromJson(int key, Map<String, dynamic> j) => OutboxOp(
        key: key,
        entity: Entity.values.firstWhere((e) => e.name == j['entity']),
        op: str(j['op']),
        tripId: str(j['tripId']),
        docId: str(j['docId']),
        payload: j['payload'] is Map ? asMap(j['payload']) : null,
        at: utcDate(j['at']),
        attempts: integer(j['attempts']),
        lastError: strOrNull(j['lastError']),
      );
}

/// Local copy of every trip the user opened, plus the outbox queue.
///
/// Flutter counterpart of `trip-planner-web/src/lib/db.ts` (Dexie / IndexedDB).
/// Documents are stored as JSON strings, so the same code works on mobile and on the web.
class LocalDb {
  LocalDb._();

  static late Box<String> _trips, _places, _expenses, _checklist, _journal, _outbox, _meta;

  /// Opens every box. Call once before `runApp`. [path] is only for tests (a temp folder).
  static Future<void> init({String? path}) async {
    if (path != null) {
      Hive.init(path);
    } else if (kIsWeb) {
      Hive.init(null); // IndexedDB
    } else {
      final dir = await getApplicationDocumentsDirectory();
      Hive.init('${dir.path}/hive');
    }
    _trips = await Hive.openBox<String>('trips');
    _places = await Hive.openBox<String>('places');
    _expenses = await Hive.openBox<String>('expenses');
    _checklist = await Hive.openBox<String>('checklist');
    _journal = await Hive.openBox<String>('journal');
    _outbox = await Hive.openBox<String>('outbox');
    _meta = await Hive.openBox<String>('meta');
  }

  static Box<String> _box(Entity e) => switch (e) {
        Entity.trips => _trips,
        Entity.places => _places,
        Entity.expenses => _expenses,
        Entity.checklist => _checklist,
        Entity.journal => _journal,
      };

  // ------------------------------------------------------------------ documents
  static Map<String, dynamic>? get(Entity e, String id) {
    final raw = _box(e).get(id);
    return raw == null ? null : asMap(jsonDecode(raw));
  }

  static Future<void> put(Entity e, Map<String, dynamic> doc) => _box(e).put(str(doc['_id']), jsonEncode(doc));

  static Future<void> putAll(Entity e, Iterable<Map<String, dynamic>> docs) =>
      _box(e).putAll({for (final d in docs) str(d['_id']): jsonEncode(d)});

  /// Merges `changes` into the stored document (no-op when it does not exist).
  static Future<void> merge(Entity e, String id, Map<String, dynamic> changes) async {
    final current = get(e, id);
    if (current == null) return;
    await put(e, {...current, ...changes});
  }

  static Future<void> delete(Entity e, String id) => _box(e).delete(id);

  static Future<void> deleteAll(Entity e, Iterable<String> ids) => _box(e).deleteAll(ids);

  /// Every document of an entity, or only those of one trip (`doc['trip'] == tripId`).
  static List<Map<String, dynamic>> list(Entity e, {String? tripId}) {
    final docs = _box(e).values.map((raw) => asMap(jsonDecode(raw)));
    if (tripId == null || e == Entity.trips) return docs.toList();
    return docs.where((d) => str(d['trip']) == tripId).toList();
  }

  static List<String> idsOfTrip(Entity e, String tripId) => list(e, tripId: tripId).map((d) => str(d['_id'])).toList();

  /// Live list: emits now and after every change of the box.
  static Stream<List<Map<String, dynamic>>> watchList(Entity e, {String? tripId}) async* {
    yield list(e, tripId: tripId);
    await for (final _ in _box(e).watch()) {
      yield list(e, tripId: tripId);
    }
  }

  static Stream<Map<String, dynamic>?> watchOne(Entity e, String id) async* {
    yield get(e, id);
    await for (final _ in _box(e).watch()) {
      yield get(e, id);
    }
  }

  /// Removes a trip's children (and the trip itself unless [includeTrip] is false).
  static Future<void> removeTripLocally(String tripId, {bool includeTrip = true}) async {
    if (includeTrip) await delete(Entity.trips, tripId);
    for (final e in [Entity.places, Entity.expenses, Entity.checklist, Entity.journal]) {
      await deleteAll(e, idsOfTrip(e, tripId));
    }
  }

  // ------------------------------------------------------------------ outbox
  static Future<void> addOp(OutboxOp op) async {
    op.key = await _outbox.add(jsonEncode(op.toJson()));
  }

  /// Pending writes, in the order they were made.
  static List<OutboxOp> ops({String? tripId}) {
    final keys = _outbox.keys.whereType<int>().toList()..sort();
    final all = [
      for (final k in keys)
        if (_outbox.get(k) != null) OutboxOp.fromJson(k, asMap(jsonDecode(_outbox.get(k)!))),
    ];
    return tripId == null ? all : all.where((o) => o.tripId == tripId).toList();
  }

  static Future<void> updateOp(OutboxOp op) => _outbox.put(op.key, jsonEncode(op.toJson()));

  static Future<void> deleteOp(int key) => _outbox.delete(key);

  static int pendingCount({String? tripId}) => tripId == null ? _outbox.length : ops(tripId: tripId).length;

  static Stream<int> watchPendingCount({String? tripId}) async* {
    yield pendingCount(tripId: tripId);
    await for (final _ in _outbox.watch()) {
      yield pendingCount(tripId: tripId);
    }
  }

  /// Ids of documents that have unsynced changes (a pull must not overwrite them).
  static Set<String> pendingDocIds({String? tripId}) => ops(tripId: tripId).map((o) => o.docId).toSet();

  // ------------------------------------------------------------------ meta (rates, cached user, last pulls)
  static dynamic getMeta(String key) {
    final raw = _meta.get(key);
    return raw == null ? null : jsonDecode(raw);
  }

  static Future<void> setMeta(String key, Object? value) => _meta.put(key, jsonEncode(value));

  static Future<void> deleteMeta(String key) => _meta.delete(key);

  /// Wipes everything local (logout / account switch).
  static Future<void> clearAll() async {
    for (final box in [_trips, _places, _expenses, _checklist, _journal, _outbox, _meta]) {
      await box.clear();
    }
  }
}
