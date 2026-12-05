import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/auth/auth_controller.dart';
import '../../core/ui/responsive.dart';
import '../../core/ui/theme.dart';
import '../../core/ui/widgets.dart';
import '../auth/auth_widgets.dart';
import 'sync_indicator.dart';

/// Top bar of the website (the browser design of the old PWA): logo, main links, sync state, account menu.
class WebHeader extends ConsumerWidget {
  const WebHeader({super.key, required this.shell});

  final StatefulNavigationShell shell;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(authProvider).user;
    final showNav = MediaQuery.sizeOf(context).width >= 760;

    Widget link(String label, IconData icon, int branch) {
      final active = shell.currentIndex == branch;
      return Padding(
        padding: const EdgeInsets.only(right: 4),
        child: Material(
          color: active ? brandLight : Colors.transparent,
          borderRadius: BorderRadius.circular(10),
          child: InkWell(
            borderRadius: BorderRadius.circular(10),
            onTap: () => shell.goBranch(branch, initialLocation: true),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Icon(icon, size: 18, color: active ? brandDark : muted),
                const SizedBox(width: 8),
                Text(label, style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14, color: active ? brandDark : muted)),
              ]),
            ),
          ),
        ),
      );
    }

    return Container(
      height: 56,
      decoration: const BoxDecoration(color: Colors.white, border: Border(bottom: BorderSide(color: line))),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: pageMaxWidth),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(children: [
              InkWell(
                borderRadius: BorderRadius.circular(8),
                onTap: () => shell.goBranch(0, initialLocation: true),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 2),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    const AppLogo(size: 30),
                    const SizedBox(width: 10),
                    Text('Trip Planner', style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800, color: brandDark)),
                  ]),
                ),
              ),
              if (showNav) ...[
                const SizedBox(width: 24),
                link('Trips', Icons.map_outlined, 0),
                link('Forum', Icons.forum_outlined, 1),
                if (user?.isAdmin ?? false) link('Admin', Icons.shield_outlined, 3),
              ],
              const Spacer(),
              const SyncIndicator(),
              const SizedBox(width: 12),
              if (user != null)
                PopupMenuButton<String>(
                  tooltip: 'Account menu',
                  offset: const Offset(0, 44),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: const BorderSide(color: line)),
                  color: Colors.white,
                  surfaceTintColor: Colors.transparent,
                  onSelected: (value) async {
                    if (value == 'profile') {
                      shell.goBranch(2, initialLocation: true);
                    } else if (value == 'trips') {
                      shell.goBranch(0, initialLocation: true);
                    } else if (value == 'forum') {
                      shell.goBranch(1, initialLocation: true);
                    } else if (value == 'admin') {
                      shell.goBranch(3, initialLocation: true);
                    } else if (value == 'logout') {
                      final ok = await confirmDialog(context, title: 'Log out?', message: 'Changes that are not synced yet will stay on this device until you log in again.', confirmLabel: 'Log out');
                      if (ok) await ref.read(authProvider.notifier).logout();
                    }
                  },
                  itemBuilder: (_) => [
                    PopupMenuItem<String>(
                      enabled: false,
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(user.name, style: const TextStyle(fontWeight: FontWeight.w700, color: ink)),
                        Text(user.email, style: const TextStyle(fontSize: 12, color: muted)),
                      ]),
                    ),
                    const PopupMenuDivider(),
                    if (!showNav) ...[
                      const PopupMenuItem(value: 'trips', child: ListTile(dense: true, contentPadding: EdgeInsets.zero, leading: Icon(Icons.map_outlined), title: Text('Trips'))),
                      const PopupMenuItem(value: 'forum', child: ListTile(dense: true, contentPadding: EdgeInsets.zero, leading: Icon(Icons.forum_outlined), title: Text('Forum'))),
                      if (user.isAdmin) const PopupMenuItem(value: 'admin', child: ListTile(dense: true, contentPadding: EdgeInsets.zero, leading: Icon(Icons.shield_outlined), title: Text('Admin'))),
                    ],
                    const PopupMenuItem(value: 'profile', child: ListTile(dense: true, contentPadding: EdgeInsets.zero, leading: Icon(Icons.person_outline), title: Text('Profile & settings'))),
                    const PopupMenuItem(value: 'logout', child: ListTile(dense: true, contentPadding: EdgeInsets.zero, leading: Icon(Icons.logout), title: Text('Log out'))),
                  ],
                  child: Padding(padding: const EdgeInsets.all(2), child: UserAvatar(name: user.name, url: user.avatarUrl, radius: 17)),
                ),
            ]),
          ),
        ),
      ),
    );
  }
}
