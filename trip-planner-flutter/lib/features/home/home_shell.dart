import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/auth/auth_controller.dart';
import '../../core/sync/sync_engine.dart';
import '../../core/ui/responsive.dart';
import '../../core/ui/theme.dart';
import 'web_header.dart';

/// Frame of the signed-in app. Two designs:
/// - the browser (wide): top bar like the old PWA, pages below it;
/// - mobile: bottom navigation on the four root pages only, deeper pages are full screen.
class HomeShell extends ConsumerWidget {
  const HomeShell({super.key, required this.navigationShell});

  final StatefulNavigationShell navigationShell;

  static const _rootPaths = {'/trips', '/forum', '/profile', '/admin'};

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final online = ref.watch(syncProvider.select((s) => s.online));
    final offlineSession = ref.watch(authProvider.select((a) => a.offlineSession));
    final showBanner = !online || offlineSession;
    final web = isWebLayout(context);

    final banner = Material(
      color: const Color(0xFFFEF3C7),
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
          child: Row(mainAxisAlignment: web ? MainAxisAlignment.center : MainAxisAlignment.start, children: const [
            Icon(Icons.wifi_off, size: 16, color: Color(0xFF78350F)),
            SizedBox(width: 8),
            Flexible(
              child: Text(
                'You are offline. Trips you opened stay available; your changes will sync when you reconnect.',
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Color(0xFF78350F)),
              ),
            ),
          ]),
        ),
      ),
    );

    if (web) {
      return Scaffold(
        backgroundColor: canvas,
        body: Column(children: [
          WebHeader(shell: navigationShell),
          if (showBanner) banner,
          Expanded(child: navigationShell),
        ]),
      );
    }

    // mobile: the bottom bar is only for the root pages (trips, forum, profile)
    final path = GoRouterState.of(context).uri.path;
    final showBar = _rootPaths.contains(path) && path != '/admin';
    return Scaffold(
      body: Column(children: [
        if (showBanner) banner,
        Expanded(child: MediaQuery.removePadding(context: context, removeTop: showBanner, child: navigationShell)),
      ]),
      bottomNavigationBar: showBar
          ? NavigationBar(
              selectedIndex: navigationShell.currentIndex.clamp(0, 2),
              onDestinationSelected: (i) => navigationShell.goBranch(i, initialLocation: i == navigationShell.currentIndex),
              destinations: const [
                NavigationDestination(icon: Icon(Icons.map_outlined), selectedIcon: Icon(Icons.map), label: 'Trips'),
                NavigationDestination(icon: Icon(Icons.forum_outlined), selectedIcon: Icon(Icons.forum), label: 'Forum'),
                NavigationDestination(icon: Icon(Icons.person_outline), selectedIcon: Icon(Icons.person), label: 'Profile'),
              ],
            )
          : null,
    );
  }
}
