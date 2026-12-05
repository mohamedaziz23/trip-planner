import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/sync/sync_engine.dart';
import '../../core/util/format.dart';

/// Visible sync state: offline / pending changes / syncing / synced. Tap to sync now.
class SyncIndicator extends ConsumerWidget {
  const SyncIndicator({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(syncProvider);

    Color fg = const Color(0xFF166534);
    Color bg = const Color(0xFFDCFCE7);
    IconData icon = Icons.check_circle_outline;
    String label = 'Synced';
    String detail = s.lastSyncedAt != null ? 'Last sync ${relativeTime(s.lastSyncedAt!)}' : 'All changes saved';

    if (!s.online) {
      fg = const Color(0xFF78350F);
      bg = const Color(0xFFFEF3C7);
      icon = Icons.cloud_off_outlined;
      label = s.pending > 0 ? 'Offline · ${s.pending}' : 'Offline';
      detail = 'Changes are saved on this device and will sync when you reconnect';
    } else if (s.needsLogin) {
      fg = const Color(0xFF991B1B);
      bg = const Color(0xFFFEE2E2);
      icon = Icons.warning_amber_rounded;
      label = 'Log in to sync';
      detail = s.lastError ?? '';
    } else if (s.syncing) {
      fg = const Color(0xFF0C4A6E);
      bg = const Color(0xFFE0F2FE);
      icon = Icons.sync;
      label = 'Syncing…';
    } else if (s.pending > 0) {
      fg = const Color(0xFF78350F);
      bg = const Color(0xFFFEF3C7);
      icon = Icons.sync;
      label = '${s.pending} pending';
      detail = s.lastError != null ? 'Will retry: ${s.lastError}' : 'Waiting to sync';
    }

    return Tooltip(
      message: detail,
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: () => unawaited(ref.read(syncProvider.notifier).flushOutbox()),
        child: Semantics(
          button: true,
          label: '$label. $detail. Activate to sync now.',
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(20)),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(icon, size: 16, color: fg),
              const SizedBox(width: 6),
              Text(label, style: TextStyle(color: fg, fontSize: 12, fontWeight: FontWeight.w600)),
            ]),
          ),
        ),
      ),
    );
  }
}
