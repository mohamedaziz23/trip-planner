import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'core/auth/auth_controller.dart';
import 'core/router/app_router.dart';
import 'core/sync/sync_engine.dart';
import 'core/ui/theme.dart';
import 'core/ui/toast.dart';

class TripPlannerApp extends ConsumerStatefulWidget {
  const TripPlannerApp({super.key});

  @override
  ConsumerState<TripPlannerApp> createState() => _TripPlannerAppState();
}

class _TripPlannerAppState extends ConsumerState<TripPlannerApp> with WidgetsBindingObserver {
  StreamSubscription<SyncNotice>? _notices;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final sync = ref.read(syncProvider.notifier);
      unawaited(sync.start());
      _notices = sync.notices.listen((n) => toast(n.message, error: n.kind == NoticeKind.error));
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _notices?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) ref.read(syncProvider.notifier).onResume();
  }

  @override
  Widget build(BuildContext context) {
    // replay queued writes as soon as a session exists
    ref.listen(authProvider, (prev, next) {
      if (next.isAuthenticated && !(prev?.isAuthenticated ?? false)) unawaited(ref.read(syncProvider.notifier).flushOutbox());
    });
    return MaterialApp.router(
      title: 'Trip Planner',
      debugShowCheckedModeBanner: false,
      theme: buildTheme(),
      scaffoldMessengerKey: messengerKey,
      routerConfig: ref.watch(routerProvider),
    );
  }
}
