import 'dart:math';

final Random _random = Random.secure();
int _counter = _random.nextInt(0xffffff);
final String _processId = List.generate(5, (_) => _random.nextInt(256).toRadixString(16).padLeft(2, '0')).join();

/// MongoDB-style ObjectId generated on the device.
///
/// Records created offline get their final id immediately, so queued writes can
/// reference each other and the API treats a replayed create as idempotent.
String objectId() {
  final time = (DateTime.now().millisecondsSinceEpoch ~/ 1000).toRadixString(16).padLeft(8, '0');
  _counter = (_counter + 1) % 0xffffff;
  return time + _processId + _counter.toRadixString(16).padLeft(6, '0');
}
