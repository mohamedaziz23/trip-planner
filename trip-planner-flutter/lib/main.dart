import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app.dart';
import 'core/config/app_config.dart';
import 'core/db/local_db.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await AppConfig.load();
  await LocalDb.init();
  runApp(
    // no automatic retry of failed providers: the sync engine and the UI handle offline themselves
    ProviderScope(retry: (_, _) => null, child: const TripPlannerApp()),
  );
}
