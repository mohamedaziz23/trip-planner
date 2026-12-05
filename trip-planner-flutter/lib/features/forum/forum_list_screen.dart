import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api/api_exception.dart';
import '../../core/auth/auth_controller.dart';
import '../../core/data/data_providers.dart';
import '../../core/ui/responsive.dart';
import '../../core/ui/theme.dart';
import '../../core/ui/toast.dart';
import '../../core/ui/widgets.dart';
import '../../core/util/constants.dart';
import '../../core/util/format.dart';
import 'forum_filters.dart';
import 'forum_models.dart';
import 'forum_repository.dart';
import 'forum_widgets.dart';
import 'post_card.dart';

/// Community forum: search, filters, popular destinations and the posts (tab of the bottom navigation).
class ForumListScreen extends ConsumerStatefulWidget {
  const ForumListScreen({super.key});

  @override
  ConsumerState<ForumListScreen> createState() => _ForumListScreenState();
}

class _ForumListScreenState extends ConsumerState<ForumListScreen> {
  static const _sortLabels = {'relevance': 'Most relevant', 'recent': 'Newest', 'active': 'Recently active', 'top': 'Most upvoted'};

  final _search = TextEditingController();
  ForumFilters _filters = const ForumFilters();

  List<ForumPost> _items = [];
  ForumPostPage? _meta;
  List<ForumTag> _tags = [];
  bool _loading = true;
  bool _loadingMore = false;
  bool _offline = false;
  String? _error;
  int _token = 0; // answers of an older request are ignored

  ForumRepository get _repo => ref.read(forumRepositoryProvider);

  @override
  void initState() {
    super.initState();
    Future.microtask(() {
      unawaited(_load());
      unawaited(_loadTags());
    });
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  /// Loads the first page. [silent] keeps the current list on screen (refresh, reconnection).
  Future<void> _load({bool silent = false}) async {
    final token = ++_token;
    if (!mounted) return;
    setState(() {
      if (!silent) {
        _loading = true;
        _items = [];
        _meta = null;
      }
      _error = null;
    });
    try {
      final result = await _repo.fetchPosts(_filters);
      if (!mounted || token != _token) return;
      setState(() {
        _items = result.page.items;
        _meta = result.page;
        _offline = result.offline;
        _loading = false;
      });
    } catch (e) {
      if (!mounted || token != _token) return;
      setState(() {
        _offline = e is NetworkException;
        _error = errorMessage(e);
        _loading = false;
      });
    }
  }

  Future<void> _loadMore() async {
    final meta = _meta;
    if (meta == null || !meta.hasMore || _loadingMore || _offline) return;
    final token = _token;
    setState(() => _loadingMore = true);
    try {
      final result = await _repo.fetchPosts(_filters, page: meta.page + 1);
      if (!mounted || token != _token) return;
      final known = _items.map((p) => p.id).toSet();
      setState(() {
        _items = [..._items, ...result.page.items.where((p) => !known.contains(p.id))];
        _meta = result.page;
      });
    } catch (e) {
      if (mounted) toast(errorMessage(e), error: true);
    }
    if (mounted) setState(() => _loadingMore = false);
  }

  Future<void> _loadTags() async {
    try {
      final tags = await _repo.fetchTags();
      if (mounted) setState(() => _tags = tags);
    } catch (_) {
      // popular destinations are optional (offline: keep the previous ones)
    }
  }

  void _apply(ForumFilters next) {
    if (next == _filters) return;
    setState(() => _filters = next);
    unawaited(_load());
  }

  void _clearAll() {
    _search.clear();
    _apply(const ForumFilters());
  }

  @override
  Widget build(BuildContext context) {
    final online = ref.watch(onlineProvider);
    ref.listen(onlineProvider, (prev, next) {
      if (next && prev == false) {
        unawaited(_load(silent: true));
        unawaited(_loadTags());
      }
    });
    ref.listen(authProvider.select((a) => a.user?.id), (_, _) => unawaited(_load(silent: true)));
    ref.listen(forumVersionProvider, (_, _) {
      unawaited(_load(silent: true));
      unawaited(_loadTags());
    });

    if (isWebLayout(context)) return _webLayout(online, isDesktopLayout(context));

    return Scaffold(
      appBar: AppBar(title: const Text('Forum')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: online ? () => context.push('/forum/new') : null,
        tooltip: online ? 'Write a new post' : 'Posting needs a connection',
        backgroundColor: online ? brand : line,
        foregroundColor: online ? Colors.white : muted,
        icon: const Icon(Icons.edit_outlined),
        label: const Text('New post'),
      ),
      body: RefreshIndicator(
        onRefresh: () async {
          await Future.wait([_load(silent: true), _loadTags()]);
        },
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: CustomScrollView(
              physics: const AlwaysScrollableScrollPhysics(),
              slivers: [
                SliverToBoxAdapter(child: _header(context)),
                ..._content(),
                const SliverToBoxAdapter(child: SizedBox(height: 88)),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // ------------------------------------------------------------------ header
  Widget _header(BuildContext context) {
    final f = _filters;
    final sorts = ['recent', 'active', 'top', if (f.q.isNotEmpty) 'relevance'];
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        TextField(
          controller: _search,
          textInputAction: TextInputAction.search,
          decoration: InputDecoration(
            hintText: 'Search titles and posts...',
            prefixIcon: const Icon(Icons.search),
            suffixIcon: _search.text.isEmpty
                ? null
                : IconButton(
                    tooltip: 'Clear search',
                    icon: const Icon(Icons.close),
                    onPressed: () {
                      _search.clear();
                      _apply(f.withQuery(''));
                    },
                  ),
          ),
          onChanged: (_) => setState(() {}),
          onSubmitted: (text) => _apply(f.withQuery(text)),
        ),
        if (_offline && (_items.isNotEmpty || _meta != null)) ...[const SizedBox(height: 10), const OfflineBanner()],
        const SizedBox(height: 10),
        SizedBox(
          height: 38,
          child: ListView(scrollDirection: Axis.horizontal, children: [
            _Pill(label: 'All', selected: f.category == null, onTap: () => _apply(f.withCategory(null))),
            for (final c in forumCategories) _Pill(label: capitalize(c), selected: f.category == c, onTap: () => _apply(f.withCategory(f.category == c ? null : c))),
          ]),
        ),
        if (_tags.isNotEmpty) ...[
          const SizedBox(height: 12),
          const Text('Popular destinations', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
          const SizedBox(height: 6),
          SizedBox(
            height: 38,
            child: ListView(scrollDirection: Axis.horizontal, children: [
              for (final t in _tags) _Pill(label: '#${t.tag}  ${t.count}', selected: f.tag == t.tag, onTap: () => _apply(f.withTag(f.tag == t.tag ? null : t.tag))),
            ]),
          ),
        ],
        const SizedBox(height: 8),
        Row(children: [
          const Text('Sort by', style: TextStyle(color: muted, fontSize: 13)),
          const SizedBox(width: 8),
          DropdownButton<String>(
            value: sorts.contains(f.effectiveSort) ? f.effectiveSort : 'recent',
            isDense: true,
            underline: const SizedBox.shrink(),
            items: [for (final s in sorts) DropdownMenuItem(value: s, child: Text(_sortLabels[s]!, style: const TextStyle(fontSize: 14)))],
            onChanged: (v) => v == null ? null : _apply(f.withSort(v)),
          ),
          const Spacer(),
          FilterChip(
            label: const Text('My posts'),
            selected: f.mine,
            showCheckmark: false,
            avatar: Icon(Icons.person_outline, size: 16, color: f.mine ? Colors.white : muted),
            labelStyle: TextStyle(fontSize: 13, color: f.mine ? Colors.white : ink),
            onSelected: (v) => _apply(f.withMine(v)),
          ),
        ]),
        if (f.hasFilters) Padding(padding: const EdgeInsets.only(top: 4), child: _activeFilters(f)),
        if (!_loading && _items.isNotEmpty && _meta != null)
          Padding(
            padding: const EdgeInsets.only(top: 6, bottom: 2),
            child: Text('${_meta!.total} post${_meta!.total == 1 ? '' : 's'}', style: const TextStyle(color: muted, fontSize: 12)),
          ),
      ]),
    );
  }

  // ------------------------------------------------------------------ shared pieces
  /// Removable chips of the active filters + "Clear filters".
  Widget _activeFilters(ForumFilters f) => Wrap(spacing: 6, runSpacing: 0, crossAxisAlignment: WrapCrossAlignment.center, children: [
        if (f.q.isNotEmpty)
          InputChip(
            label: Text('"${f.q}"'),
            onDeleted: () {
              _search.clear();
              _apply(f.withQuery(''));
            },
            deleteButtonTooltipMessage: 'Clear search',
          ),
        if (f.tag != null) InputChip(label: Text('#${f.tag}'), onDeleted: () => _apply(f.withTag(null)), deleteButtonTooltipMessage: 'Remove tag filter'),
        if (f.category != null) InputChip(label: Text(capitalize(f.category!)), onDeleted: () => _apply(f.withCategory(null)), deleteButtonTooltipMessage: 'Remove category filter'),
        if (f.mine) InputChip(label: const Text('My posts'), onDeleted: () => _apply(f.withMine(false)), deleteButtonTooltipMessage: 'Remove filter'),
        TextButton(onPressed: _clearAll, child: const Text('Clear filters')),
      ]);

  /// Loading / error / empty state of the list, or null when there are posts to show.
  Widget? _stateBlock() {
    if (_loading) return const LoadingBlock();
    if (_error != null && _items.isEmpty) {
      return _offline
          ? const EmptyState(
              icon: Icons.cloud_off_outlined,
              title: 'Nothing saved offline',
              message: 'Open the forum while online: the latest posts you see are kept for offline reading.',
            )
          : ErrorBlock(message: _error!, onRetry: _load);
    }
    if (_items.isEmpty) {
      return EmptyState(
        icon: Icons.forum_outlined,
        title: 'No posts found',
        message: _filters.hasFilters ? 'Try another search or clear the filters.' : 'Be the first to ask a question.',
        action: _filters.hasFilters ? OutlinedButton(onPressed: _clearAll, child: const Text('Clear filters')) : null,
      );
    }
    return null;
  }

  Widget _loadMoreButton() => OutlinedButton.icon(
        onPressed: _loadingMore || _offline ? null : _loadMore,
        icon: _loadingMore ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.expand_more),
        label: Text(_loadingMore ? 'Loading...' : 'Load more'),
      );

  // ------------------------------------------------------------------ web layout (PWA)
  Widget _webLayout(bool online, bool desktop) {
    final tagsCard = _popularCard();
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: SingleChildScrollView(
        child: PageContainer(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            WebPageHeader(
              title: 'Forum',
              subtitle: 'Ask about destinations, share tips and trip reports.',
              actions: [
                Tooltip(
                  message: online ? 'Write a new post' : 'Posting needs a connection',
                  child: FilledButton.icon(
                    onPressed: online ? () => context.push('/forum/new') : null,
                    icon: const Icon(Icons.edit_outlined, size: 18),
                    label: const Text('New post'),
                  ),
                ),
              ],
            ),
            if (desktop)
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Expanded(child: _webMain()),
                const SizedBox(width: 24),
                SizedBox(width: 260, child: tagsCard),
              ])
            else ...[
              tagsCard,
              const SizedBox(height: 16),
              _webMain(),
            ],
          ]),
        ),
      ),
    );
  }

  /// "Popular destinations" card (right column of the PWA grid).
  Widget _popularCard() => Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('Popular destinations', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
            const SizedBox(height: 12),
            if (_tags.isEmpty)
              const Text('No destinations yet', style: TextStyle(color: muted, fontSize: 13))
            else
              Wrap(spacing: 8, runSpacing: 8, children: [
                for (final t in _tags)
                  _Pill(
                    label: '#${t.tag}  ${t.count}',
                    selected: _filters.tag == t.tag,
                    gap: 0,
                    onTap: () => _apply(_filters.withTag(_filters.tag == t.tag ? null : t.tag)),
                  ),
              ]),
          ]),
        ),
      );

  /// Search, filters and posts (left column of the PWA grid).
  Widget _webMain() {
    final f = _filters;
    final sorts = ['recent', 'active', 'top', if (f.q.isNotEmpty) 'relevance'];
    final state = _stateBlock();
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        Expanded(
          child: TextField(
            controller: _search,
            textInputAction: TextInputAction.search,
            decoration: InputDecoration(
              hintText: 'Search titles and posts...',
              prefixIcon: const Icon(Icons.search),
              suffixIcon: _search.text.isEmpty
                  ? null
                  : IconButton(
                      tooltip: 'Clear search',
                      icon: const Icon(Icons.close),
                      onPressed: () {
                        _search.clear();
                        _apply(f.withQuery(''));
                      },
                    ),
            ),
            onChanged: (_) => setState(() {}),
            onSubmitted: (text) => _apply(f.withQuery(text)),
          ),
        ),
        const SizedBox(width: 8),
        FilledButton.icon(onPressed: () => _apply(f.withQuery(_search.text)), icon: const Icon(Icons.search, size: 18), label: const Text('Search')),
      ]),
      const SizedBox(height: 16),
      Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
        _Pill(label: 'All', selected: f.category == null, gap: 0, onTap: () => _apply(f.withCategory(null))),
        for (final c in forumCategories) _Pill(label: capitalize(c), selected: f.category == c, gap: 0, onTap: () => _apply(f.withCategory(f.category == c ? null : c))),
      ]),
      const SizedBox(height: 12),
      Wrap(spacing: 12, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
        Row(mainAxisSize: MainAxisSize.min, children: [
          const Text('Sort by', style: TextStyle(color: muted, fontSize: 13)),
          const SizedBox(width: 8),
          DropdownButton<String>(
            value: sorts.contains(f.effectiveSort) ? f.effectiveSort : 'recent',
            isDense: true,
            underline: const SizedBox.shrink(),
            items: [for (final s in sorts) DropdownMenuItem(value: s, child: Text(_sortLabels[s]!, style: const TextStyle(fontSize: 14)))],
            onChanged: (v) => v == null ? null : _apply(f.withSort(v)),
          ),
        ]),
        FilterChip(
          label: const Text('My posts'),
          selected: f.mine,
          showCheckmark: false,
          avatar: Icon(Icons.person_outline, size: 16, color: f.mine ? Colors.white : muted),
          labelStyle: TextStyle(fontSize: 13, color: f.mine ? Colors.white : ink),
          onSelected: (v) => _apply(f.withMine(v)),
        ),
        if (f.hasFilters) _activeFilters(f),
      ]),
      if (_offline && (_items.isNotEmpty || _meta != null)) ...[const SizedBox(height: 12), const OfflineBanner()],
      const SizedBox(height: 12),
      if (state != null)
        state
      else ...[
        if (_meta != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text('${_meta!.total} post${_meta!.total == 1 ? '' : 's'}', style: const TextStyle(color: muted, fontSize: 12)),
          ),
        for (final p in _items)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: PostCard(post: p, onTap: () => context.push('/forum/${p.id}'), onTagTap: (t) => _apply(_filters.withTag(t))),
          ),
        if (_meta?.hasMore ?? false) Padding(padding: const EdgeInsets.only(top: 4), child: Center(child: _loadMoreButton())),
      ],
    ]);
  }

  // ------------------------------------------------------------------ content
  List<Widget> _content() {
    final state = _stateBlock();
    if (state != null) return [SliverFillRemaining(hasScrollBody: false, child: state)];
    final more = _meta?.hasMore ?? false;
    return [
      SliverPadding(
        padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
        sliver: SliverList.separated(
          itemCount: _items.length,
          separatorBuilder: (_, _) => const SizedBox(height: 10),
          itemBuilder: (context, i) {
            final p = _items[i];
            return PostCard(
              post: p,
              onTap: () => context.push('/forum/${p.id}'),
              onTagTap: (t) => _apply(_filters.withTag(t)),
            );
          },
        ),
      ),
      if (more)
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
            child: Center(child: _loadMoreButton()),
          ),
        ),
    ];
  }
}

/// Selectable round chip used for categories and destinations.
class _Pill extends StatelessWidget {
  const _Pill({required this.label, required this.selected, required this.onTap, this.gap = 6});

  final String label;
  final bool selected;
  final VoidCallback onTap;

  /// Space on the right (0 inside a `Wrap`, which has its own spacing).
  final double gap;

  @override
  Widget build(BuildContext context) => Padding(
        padding: EdgeInsets.only(right: gap),
        child: ChoiceChip(
          label: Text(label),
          selected: selected,
          showCheckmark: false,
          labelStyle: TextStyle(fontSize: 13, color: selected ? Colors.white : ink),
          onSelected: (_) => onTap(),
        ),
      );
}
