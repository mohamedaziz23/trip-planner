import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api/api_exception.dart';
import '../../core/auth/auth_controller.dart';
import '../../core/models/user.dart';
import '../../core/ui/responsive.dart';
import '../../core/ui/theme.dart';
import '../../core/ui/toast.dart';
import '../../core/ui/widgets.dart';
import '../../core/util/constants.dart';
import '../../core/util/format.dart';
import '../../core/util/json.dart';
import '../profile/profile_logic.dart' show lastConnectionLabel;
import 'admin_models.dart';

final adminStatsProvider = FutureProvider.autoDispose<AdminStats>((ref) async => AdminStats.fromJson(asMap(await ref.read(apiClientProvider).get('/admin/stats'))));

final moderationProvider = FutureProvider.autoDispose<ModerationQueue>((ref) async => ModerationQueue.fromJson(asMap(await ref.read(apiClientProvider).get('/forum/moderation'))));

/// Administration: statistics, moderation queue and accounts.
/// Port of `trip-planner-web/src/app/admin/page.tsx`.
class AdminScreen extends ConsumerWidget {
  const AdminScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(authProvider).user;
    final web = isWebLayout(context);
    if (user == null || !user.isAdmin) {
      const locked = EmptyState(icon: Icons.lock_outline, title: 'This page is reserved for administrators');
      if (web) return const Scaffold(backgroundColor: Colors.transparent, body: locked);
      return Scaffold(appBar: AppBar(title: const Text('Administration')), body: locked);
    }
    if (web) return const _AdminWeb();
    return DefaultTabController(
      length: 3,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Administration'),
          bottom: const TabBar(tabs: [
            Tab(text: 'Stats'),
            Tab(text: 'Moderation'),
            Tab(text: 'Users'),
          ]),
        ),
        body: const TabBarView(children: [_StatsTab(), _ModerationTab(), _UsersTab()]),
      ),
    );
  }
}

/// Browser layout (PWA `admin/page.tsx`): page header, chip tabs, the selected panel in the page scroll.
class _AdminWeb extends StatefulWidget {
  const _AdminWeb();

  @override
  State<_AdminWeb> createState() => _AdminWebState();
}

class _AdminWebState extends State<_AdminWeb> {
  static const _labels = ['Statistics', 'Moderation', 'Users'];
  int _tab = 0;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: SingleChildScrollView(
        child: PageContainer(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const WebPageHeader(title: 'Administration', subtitle: 'Usage statistics, forum moderation and accounts.'),
            Padding(
              padding: const EdgeInsets.only(bottom: 24),
              child: Wrap(spacing: 8, runSpacing: 8, children: [
                for (var i = 0; i < _labels.length; i++)
                  ChoiceChip(
                    label: Text(_labels[i]),
                    selected: _tab == i,
                    showCheckmark: false,
                    labelStyle: TextStyle(fontSize: 13, color: _tab == i ? Colors.white : ink),
                    onSelected: (_) => setState(() => _tab = i),
                  ),
              ]),
            ),
            switch (_tab) {
              0 => const _StatsTab(web: true),
              1 => const _ModerationTab(web: true),
              _ => const _UsersTab(web: true),
            },
          ]),
        ),
      ),
    );
  }
}

/// Keeps content centered with a readable maximum width on tablets / web.
class _Centered extends StatelessWidget {
  const _Centered({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Align(alignment: Alignment.topCenter, child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 720), child: child));
}

// ---------------------------------------------------------------------------- stats
class _StatsTab extends ConsumerStatefulWidget {
  const _StatsTab({this.web = false});

  /// Browser layout: not a scrollable of its own (the page scrolls), tiles in a 2 / 4 column grid.
  final bool web;

  @override
  ConsumerState<_StatsTab> createState() => _StatsTabState();
}

class _StatsTabState extends ConsumerState<_StatsTab> with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  Future<void> _refresh() async {
    ref.invalidate(adminStatsProvider);
    try {
      await ref.read(adminStatsProvider.future);
    } catch (_) {
      // the error state is rendered by the tab itself
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final stats = ref.watch(adminStatsProvider);
    if (widget.web) {
      return stats.when(
        loading: () => const LoadingBlock(),
        error: (e, _) => ErrorBlock(message: errorMessage(e), onRetry: _refresh),
        data: (s) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          LayoutBuilder(builder: (context, c) {
            final columns = isDesktopLayout(context) ? 4 : 2; // grid-cols-2 lg:grid-cols-4
            final width = (c.maxWidth - (columns - 1) * 12) / columns;
            return Wrap(spacing: 12, runSpacing: 12, children: [
              for (final t in s.tiles) SizedBox(width: width, child: _StatTile(label: t.$1, value: t.$2, caption: t.$3, highlight: t.$1 == 'Open reports' && t.$2 > 0)),
            ]);
          }),
          const SizedBox(height: 24),
          _topDestinations(s),
        ]),
      );
    }
    return _Centered(
      child: RefreshIndicator(
        onRefresh: _refresh,
        child: stats.when(
          loading: () => ListView(children: const [SizedBox(height: 120), LoadingBlock()]),
          error: (e, _) => ListView(children: [SizedBox(height: 60), ErrorBlock(message: errorMessage(e), onRetry: _refresh)]),
          data: (s) => ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.all(16),
            children: [
              LayoutBuilder(builder: (context, c) {
                final columns = c.maxWidth >= 560 ? 3 : 2;
                final width = (c.maxWidth - (columns - 1) * 10) / columns;
                return Wrap(spacing: 10, runSpacing: 10, children: [
                  for (final t in s.tiles) SizedBox(width: width, child: _StatTile(label: t.$1, value: t.$2, caption: t.$3, highlight: t.$1 == 'Open reports' && t.$2 > 0)),
                ]);
              }),
              const SizedBox(height: 16),
              _topDestinations(s),
            ],
          ),
        ),
      ),
    );
  }

  Widget _topDestinations(AdminStats s) => SectionCard(
        title: 'Top destinations',
        child: s.topDestinations.isEmpty
            ? const Text('No trips yet', style: TextStyle(color: muted))
            : Column(children: [
                for (final d in s.topDestinations)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 5),
                    child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                      Flexible(child: Text(countryName(d.$1), overflow: TextOverflow.ellipsis)),
                      Text(tripCountLabel(d.$2), style: const TextStyle(fontWeight: FontWeight.w600)),
                    ]),
                  ),
              ]),
      );
}

class _StatTile extends StatelessWidget {
  const _StatTile({required this.label, required this.value, required this.caption, this.highlight = false});

  final String label;
  final int value;
  final String caption;
  final bool highlight;

  @override
  Widget build(BuildContext context) => Card(
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(label, style: const TextStyle(color: muted, fontSize: 13), maxLines: 1, overflow: TextOverflow.ellipsis),
            const SizedBox(height: 2),
            Text('$value', style: TextStyle(fontSize: 26, fontWeight: FontWeight.w800, color: highlight ? danger : ink)),
            Text(caption, style: const TextStyle(color: muted, fontSize: 12), maxLines: 1, overflow: TextOverflow.ellipsis),
          ]),
        ),
      );
}

// ---------------------------------------------------------------------------- moderation
class _ModerationTab extends ConsumerStatefulWidget {
  const _ModerationTab({this.web = false});

  /// Browser layout: the cards are laid out in the page scroll (no scrollable of its own).
  final bool web;

  @override
  ConsumerState<_ModerationTab> createState() => _ModerationTabState();
}

class _ModerationTabState extends ConsumerState<_ModerationTab> with AutomaticKeepAliveClientMixin {
  final Set<String> _busy = {};

  @override
  bool get wantKeepAlive => true;

  Future<void> _refresh() async {
    ref.invalidate(moderationProvider);
    try {
      await ref.read(moderationProvider.future);
    } catch (_) {
      // the error state is rendered by the tab itself
    }
  }

  Future<void> _act(ModerationItem item, String action) async {
    if (action == 'delete') {
      final ok = await confirmDialog(context, title: 'Delete ${item.kind.label.toLowerCase()}', message: 'Delete this content permanently?', confirmLabel: 'Delete', destructive: true);
      if (!ok) return;
    }
    setState(() => _busy.add(item.id));
    try {
      final res = await ref.read(apiClientProvider).request('POST', '/forum/moderation/${item.kind.segment}/${item.id}', body: {'action': action});
      toast(res.message.isEmpty ? 'Done' : res.message);
      await _refresh();
    } catch (e) {
      toast(errorMessage(e), error: true);
    } finally {
      if (mounted) setState(() => _busy.remove(item.id));
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final queue = ref.watch(moderationProvider);
    if (widget.web) {
      return queue.when(
        loading: () => const LoadingBlock(),
        error: (e, _) => ErrorBlock(message: errorMessage(e), onRetry: _refresh),
        data: (q) {
          if (q.isEmpty) return const EmptyState(icon: Icons.verified_outlined, title: 'Nothing to moderate', message: 'No open reports.');
          final items = q.all;
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            for (final item in items)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: _ModerationCard(item: item, busy: _busy.contains(item.id), onAction: (a) => _act(item, a)),
              ),
          ]);
        },
      );
    }
    return _Centered(
      child: RefreshIndicator(
        onRefresh: _refresh,
        child: queue.when(
          loading: () => ListView(children: const [SizedBox(height: 120), LoadingBlock()]),
          error: (e, _) => ListView(children: [SizedBox(height: 60), ErrorBlock(message: errorMessage(e), onRetry: _refresh)]),
          data: (q) {
            if (q.isEmpty) {
              return ListView(children: const [
                SizedBox(height: 80),
                EmptyState(icon: Icons.verified_outlined, title: 'Nothing to moderate', message: 'No open reports.'),
              ]);
            }
            final items = q.all;
            return ListView.separated(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.all(16),
              itemCount: items.length,
              separatorBuilder: (_, _) => const SizedBox(height: 12),
              itemBuilder: (_, i) => _ModerationCard(item: items[i], busy: _busy.contains(items[i].id), onAction: (a) => _act(items[i], a)),
            );
          },
        ),
      ),
    );
  }
}

class _ModerationCard extends StatelessWidget {
  const _ModerationCard({required this.item, required this.busy, required this.onAction});

  final ModerationItem item;
  final bool busy;
  final ValueChanged<String> onAction;

  @override
  Widget build(BuildContext context) {
    final n = item.reports.length;
    final threadId = item.threadId;
    final heading = item.kind == ModerationKind.post ? item.title : (item.postTitle == null ? null : 'On "${item.postTitle}"');
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Wrap(spacing: 6, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
            TagBadge('$n report${n == 1 ? '' : 's'}', color: danger),
            TagBadge(item.kind.label, color: muted),
            if (item.hidden) const TagBadge('hidden', color: warning),
            if (item.locked) const TagBadge('locked', color: warning),
            Text('by ${item.authorName}${item.createdAt == null ? '' : ' - ${relativeTime(item.createdAt!)}'}', style: const TextStyle(color: muted, fontSize: 12)),
          ]),
          if (heading != null && heading.isNotEmpty) ...[
            const SizedBox(height: 8),
            InkWell(
              onTap: threadId == null ? null : () => context.push('/forum/$threadId'),
              child: Text(heading, style: TextStyle(fontWeight: item.kind == ModerationKind.post ? FontWeight.w700 : FontWeight.w500, color: item.kind == ModerationKind.post ? ink : muted)),
            ),
          ],
          const SizedBox(height: 4),
          Text(item.body, maxLines: 4, overflow: TextOverflow.ellipsis),
          const SizedBox(height: 10),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(color: canvas, borderRadius: BorderRadius.circular(8), border: Border.all(color: line)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              for (final r in item.reports)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 2),
                  child: Text.rich(
                    TextSpan(children: [
                      TextSpan(text: '${r.reporterName}: ', style: const TextStyle(fontWeight: FontWeight.w600)),
                      TextSpan(text: r.reason),
                      if (r.createdAt != null) TextSpan(text: '  (${formatDate(r.createdAt)})', style: const TextStyle(color: muted)),
                    ]),
                    style: const TextStyle(fontSize: 12.5),
                  ),
                ),
            ]),
          ),
          const SizedBox(height: 10),
          if (busy)
            const Padding(padding: EdgeInsets.symmetric(vertical: 6), child: LinearProgressIndicator())
          else
            Wrap(spacing: 8, runSpacing: 4, children: [
              for (final a in item.actions)
                a == 'delete'
                    ? FilledButton(
                        style: FilledButton.styleFrom(backgroundColor: danger, minimumSize: const Size(0, 36)),
                        onPressed: () => onAction(a),
                        child: Text(moderationActionLabel(a)),
                      )
                    : (a == 'dismiss'
                        ? TextButton(onPressed: () => onAction(a), child: Text(moderationActionLabel(a)))
                        : OutlinedButton(style: OutlinedButton.styleFrom(minimumSize: const Size(0, 36)), onPressed: () => onAction(a), child: Text(moderationActionLabel(a)))),
            ]),
        ]),
      ),
    );
  }
}

// ---------------------------------------------------------------------------- users
enum _UserAction { toggleActive, toggleRole }

class _UsersTab extends ConsumerStatefulWidget {
  const _UsersTab({this.web = false});

  /// Browser layout: a table-like list in the page scroll (no scrollable of its own).
  final bool web;

  @override
  ConsumerState<_UsersTab> createState() => _UsersTabState();
}

class _UsersTabState extends ConsumerState<_UsersTab> with AutomaticKeepAliveClientMixin {
  final _search = TextEditingController();
  List<AppUser> _users = [];
  String _query = '';
  int _page = 0;
  int _pages = 1;
  int _total = 0;
  bool _loading = true;
  bool _loadingMore = false;
  Object? _error;
  int _requestId = 0;
  final Set<String> _busy = {};

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  /// Loads the first page (reset) or the next one.
  Future<void> _load({bool reset = true}) async {
    final id = ++_requestId;
    final page = reset ? 1 : _page + 1;
    setState(() {
      if (reset) {
        _loading = _users.isEmpty;
      } else {
        _loadingMore = true;
      }
      _error = null;
    });
    try {
      final data = await ref.read(apiClientProvider).get('/admin/users', query: {'page': page, 'limit': 20, if (_query.isNotEmpty) 'q': _query});
      if (!mounted || id != _requestId) return;
      final res = AdminUserPage.fromJson(asMap(data));
      setState(() {
        _users = reset ? res.items : mergeUsers(_users, res.items);
        _page = res.page;
        _pages = res.pages;
        _total = res.total;
      });
    } catch (e) {
      if (!mounted || id != _requestId) return;
      if (reset) {
        setState(() => _error = e);
      } else {
        toast(errorMessage(e), error: true);
      }
    } finally {
      if (mounted && id == _requestId) {
        setState(() {
          _loading = false;
          _loadingMore = false;
        });
      }
    }
  }

  void _submitSearch([String? _]) {
    _query = _search.text.trim();
    _load();
  }

  void _clearSearch() {
    _search.clear();
    if (_query.isNotEmpty) {
      _query = '';
      _load();
    }
    setState(() {});
  }

  Future<void> _perform(AppUser u, _UserAction action) async {
    final Map<String, dynamic> patch;
    final String title;
    final String message;
    switch (action) {
      case _UserAction.toggleActive:
        patch = userPatch(isActive: !u.isActive);
        title = u.isActive ? 'Deactivate account' : 'Reactivate account';
        message = u.isActive ? '${u.name} will be signed out and will not be able to log in.' : '${u.name} will be able to log in again.';
      case _UserAction.toggleRole:
        patch = userPatch(role: toggledRole(u));
        title = u.isAdmin ? 'Make member' : 'Make admin';
        message = u.isAdmin ? '${u.name} will lose administrator rights.' : '${u.name} will get access to this administration area.';
    }
    final ok = await confirmDialog(context, title: title, message: message, confirmLabel: 'Confirm', destructive: action == _UserAction.toggleActive && u.isActive);
    if (!ok) return;
    setState(() => _busy.add(u.id));
    try {
      final data = await ref.read(apiClientProvider).patch('/admin/users/${u.id}', body: patch);
      final updated = AppUser.fromJson(asMap(data));
      if (mounted) setState(() => _users = [for (final x in _users) x.id == u.id ? updated : x]);
      toast('User updated');
    } catch (e) {
      toast(errorMessage(e), error: true);
    } finally {
      if (mounted) setState(() => _busy.remove(u.id));
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final me = ref.watch(authProvider.select((s) => s.user?.id));
    if (widget.web) return _webBody(me);
    return _Centered(
      child: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
          child: TextField(
            controller: _search,
            textInputAction: TextInputAction.search,
            onSubmitted: _submitSearch,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              hintText: 'Search by name or email',
              prefixIcon: const Icon(Icons.search),
              suffixIcon: _search.text.isEmpty ? null : IconButton(tooltip: 'Clear search', onPressed: _clearSearch, icon: const Icon(Icons.close)),
            ),
          ),
        ),
        Expanded(child: _body(me)),
      ]),
    );
  }

  // ------------------------------------------------------------------ web layout (PWA users table)
  Widget _webBody(String? me) {
    final Widget content;
    if (_loading) {
      content = const LoadingBlock();
    } else if (_error != null) {
      content = ErrorBlock(message: errorMessage(_error), onRetry: _load);
    } else if (_users.isEmpty) {
      content = const EmptyState(icon: Icons.person_search_outlined, title: 'No users found');
    } else {
      content = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        _UsersTable(users: _users, me: me, busy: _busy, onAction: _perform),
        const SizedBox(height: 12),
        Center(child: Text('${_users.length} of $_total user${_total == 1 ? '' : 's'}', style: const TextStyle(color: muted, fontSize: 12.5))),
        if (_page < _pages)
          Center(
            child: TextButton(
              onPressed: _loadingMore ? null : () => _load(reset: false),
              child: _loadingMore ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)) : const Text('Load more'),
            ),
          ),
      ]);
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        Expanded(
          child: TextField(
            controller: _search,
            textInputAction: TextInputAction.search,
            onSubmitted: _submitSearch,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              hintText: 'Name or email',
              prefixIcon: const Icon(Icons.search),
              suffixIcon: _search.text.isEmpty ? null : IconButton(tooltip: 'Clear search', onPressed: _clearSearch, icon: const Icon(Icons.close)),
            ),
          ),
        ),
        const SizedBox(width: 8),
        FilledButton(onPressed: _submitSearch, child: const Text('Search')),
      ]),
      const SizedBox(height: 12),
      content,
    ]);
  }

  Widget _body(String? me) {
    if (_loading) return const LoadingBlock();
    if (_error != null) return ErrorBlock(message: errorMessage(_error), onRetry: _load);
    return RefreshIndicator(
      onRefresh: _load,
      child: _users.isEmpty
          ? ListView(children: const [SizedBox(height: 60), EmptyState(icon: Icons.person_search_outlined, title: 'No users found')])
          : ListView.separated(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
              itemCount: _users.length + 1,
              separatorBuilder: (_, _) => const SizedBox(height: 8),
              itemBuilder: (_, i) {
                if (i == _users.length) {
                  return Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Column(children: [
                      Text('${_users.length} of $_total user${_total == 1 ? '' : 's'}', style: const TextStyle(color: muted, fontSize: 12.5)),
                      if (_page < _pages)
                        TextButton(
                          onPressed: _loadingMore ? null : () => _load(reset: false),
                          child: _loadingMore ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)) : const Text('Load more'),
                        ),
                    ]),
                  );
                }
                final u = _users[i];
                return _UserTile(user: u, isMe: u.id == me, busy: _busy.contains(u.id), onAction: (a) => _perform(u, a));
              },
            ),
    );
  }
}

/// Table-like list of users for the browser layout: User / Role / Joined / Status / actions.
/// Actions are buttons when there is room (like the PWA) and a menu otherwise.
class _UsersTable extends StatelessWidget {
  const _UsersTable({required this.users, required this.me, required this.busy, required this.onAction});

  final List<AppUser> users;
  final String? me;
  final Set<String> busy;
  final void Function(AppUser user, _UserAction action) onAction;

  static const _head = TextStyle(color: muted, fontSize: 12, fontWeight: FontWeight.w600, letterSpacing: 0.4);

  Widget _row({
    required bool wide,
    required Widget user,
    required Widget role,
    required Widget joined,
    Widget? lastConnection,
    required Widget status,
    required Widget actions,
    Color? background,
  }) =>
      Container(
        color: background,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        child: Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
          Expanded(child: user),
          SizedBox(width: 90, child: role),
          SizedBox(width: 110, child: joined),
          if (lastConnection != null) SizedBox(width: 160, child: lastConnection),
          SizedBox(width: 120, child: status),
          SizedBox(width: wide ? 250 : 48, child: actions),
        ]),
      );

  @override
  Widget build(BuildContext context) => Card(
        clipBehavior: Clip.antiAlias,
        child: LayoutBuilder(builder: (context, c) {
          final wide = c.maxWidth >= 1040;
          // below that the last connection moves under the email (the row has no room for one more column)
          final showLast = c.maxWidth >= 820;
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            _row(
              wide: wide,
              background: canvas,
              user: const Text('USER', style: _head),
              role: const Text('ROLE', style: _head),
              joined: const Text('JOINED', style: _head),
              lastConnection: showLast ? const Text('LAST CONNECTION', style: _head) : null,
              status: const Text('STATUS', style: _head),
              actions: const SizedBox.shrink(),
            ),
            for (final u in users) ...[
              const Divider(),
              _userRow(u, wide, showLast),
            ],
          ]);
        }),
      );

  Widget _userRow(AppUser u, bool wide, bool showLast) {
    final isMe = u.id == me;
    final Widget actions;
    if (busy.contains(u.id)) {
      actions = const Align(alignment: Alignment.centerRight, child: SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)));
    } else if (isMe) {
      actions = const SizedBox.shrink();
    } else if (wide) {
      final small = TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: u.isActive ? null : Colors.white);
      actions = Row(mainAxisAlignment: MainAxisAlignment.end, children: [
        u.isActive
            ? OutlinedButton(
                style: OutlinedButton.styleFrom(minimumSize: const Size(0, 34), padding: const EdgeInsets.symmetric(horizontal: 12), textStyle: small),
                onPressed: () => onAction(u, _UserAction.toggleActive),
                child: const Text('Deactivate'),
              )
            : FilledButton(
                style: FilledButton.styleFrom(minimumSize: const Size(0, 34), padding: const EdgeInsets.symmetric(horizontal: 12), textStyle: small),
                onPressed: () => onAction(u, _UserAction.toggleActive),
                child: const Text('Reactivate'),
              ),
        const SizedBox(width: 6),
        TextButton(
          style: TextButton.styleFrom(minimumSize: const Size(0, 34), padding: const EdgeInsets.symmetric(horizontal: 10), foregroundColor: ink, textStyle: const TextStyle(fontSize: 13)),
          onPressed: () => onAction(u, _UserAction.toggleRole),
          child: Text(u.isAdmin ? 'Make member' : 'Make admin'),
        ),
      ]);
    } else {
      actions = Align(
        alignment: Alignment.centerRight,
        child: PopupMenuButton<_UserAction>(
          tooltip: 'User actions',
          padding: EdgeInsets.zero,
          onSelected: (a) => onAction(u, a),
          itemBuilder: (_) => [
            PopupMenuItem(value: _UserAction.toggleActive, child: Text(u.isActive ? 'Deactivate' : 'Reactivate')),
            PopupMenuItem(value: _UserAction.toggleRole, child: Text(u.isAdmin ? 'Make member' : 'Make admin')),
          ],
        ),
      );
    }
    return _row(
      wide: wide,
      user: Row(children: [
        UserAvatar(name: u.name, url: u.avatarUrl, radius: 14),
        const SizedBox(width: 10),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(isMe ? '${u.name} (you)' : u.name, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14), overflow: TextOverflow.ellipsis),
            Text(u.email, style: const TextStyle(color: muted, fontSize: 12), overflow: TextOverflow.ellipsis),
            if (!showLast) Text('Last connection: ${lastConnectionLabel(u)}', style: const TextStyle(color: muted, fontSize: 12), overflow: TextOverflow.ellipsis),
          ]),
        ),
      ]),
      role: Text(u.isAdmin ? 'Admin' : 'Member', style: const TextStyle(fontSize: 14)),
      joined: Text(u.createdAt == null ? '-' : formatDate(u.createdAt), style: const TextStyle(color: muted, fontSize: 14)),
      lastConnection: !showLast
          ? null
          : u.lastLoginAt == null
          ? const Text('Never', style: TextStyle(color: muted, fontSize: 14))
          : Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
              Text(u.lastLoginIp ?? '-', style: const TextStyle(color: muted, fontFamily: 'monospace', fontSize: 12.5), overflow: TextOverflow.ellipsis),
              Text(formatDate(u.lastLoginAt), style: const TextStyle(color: muted, fontSize: 12)),
            ]),
      status: Align(alignment: Alignment.centerLeft, child: TagBadge(u.isActive ? 'Active' : 'Deactivated', color: u.isActive ? const Color(0xFF15803D) : danger)),
      actions: actions,
    );
  }
}

class _UserTile extends StatelessWidget {
  const _UserTile({required this.user, required this.isMe, required this.busy, required this.onAction});

  final AppUser user;
  final bool isMe;
  final bool busy;
  final ValueChanged<_UserAction> onAction;

  @override
  Widget build(BuildContext context) => Card(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 4, 10),
          child: Row(children: [
            UserAvatar(name: user.name, url: user.avatarUrl, radius: 20),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(isMe ? '${user.name} (you)' : user.name, style: const TextStyle(fontWeight: FontWeight.w600), overflow: TextOverflow.ellipsis),
                Text(user.email, style: const TextStyle(color: muted, fontSize: 12.5), overflow: TextOverflow.ellipsis),
                const SizedBox(height: 4),
                Wrap(spacing: 6, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
                  TagBadge(user.isAdmin ? 'Admin' : 'Member', color: user.isAdmin ? brand : muted),
                  TagBadge(user.isActive ? 'Active' : 'Deactivated', color: user.isActive ? const Color(0xFF15803D) : danger),
                ]),
                const SizedBox(height: 4),
                Text(
                  user.lastLoginAt == null ? 'Last connection: never' : 'Last connection: ${lastConnectionLabel(user)} (${relativeTime(user.lastLoginAt!)})',
                  style: const TextStyle(color: muted, fontSize: 12),
                ),
              ]),
            ),
            if (busy)
              const Padding(padding: EdgeInsets.all(12), child: SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)))
            else if (isMe)
              const SizedBox(width: 12)
            else
              PopupMenuButton<_UserAction>(
                tooltip: 'User actions',
                onSelected: onAction,
                itemBuilder: (_) => [
                  PopupMenuItem(value: _UserAction.toggleActive, child: Text(user.isActive ? 'Deactivate' : 'Reactivate')),
                  PopupMenuItem(value: _UserAction.toggleRole, child: Text(user.isAdmin ? 'Make member' : 'Make admin')),
                ],
              ),
          ]),
        ),
      );
}
