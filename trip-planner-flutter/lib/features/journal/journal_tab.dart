import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api/api_exception.dart';
import '../../core/auth/auth_controller.dart';
import '../../core/data/data_providers.dart';
import '../../core/db/local_db.dart';
import '../../core/models/trip.dart';
import '../../core/models/trip_docs.dart';
import '../../core/sync/sync_engine.dart';
import '../../core/ui/responsive.dart';
import '../../core/ui/theme.dart';
import '../../core/ui/toast.dart';
import '../../core/ui/widgets.dart';
import '../../core/util/constants.dart';
import '../../core/util/format.dart';
import '../itinerary/web_tab_body.dart';
import 'entry_form.dart';
import 'journal_ai.dart';
import 'journal_logic.dart';

/// Journal tab of a trip: daily entries with mood, photos, place and location.
/// Port of `trip-planner-web/src/app/trips/[id]/journal/page.tsx`.
class JournalTab extends ConsumerWidget {
  const JournalTab({super.key, required this.trip});

  final Trip trip;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final entries = ref.watch(journalProvider(trip.id));
    final places = ref.watch(placesProvider(trip.id)).value ?? const <Place>[];
    final userId = ref.watch(authProvider.select((s) => s.user?.id));

    Future<void> openForm([JournalEntry? entry]) => showEntryForm(context, trip: trip, places: places, initial: entry);

    if (isWebLayout(context)) {
      return entries.when(
        loading: () => const LoadingBlock(),
        error: (e, _) => ErrorBlock(message: errorMessage(e), onRetry: () => ref.invalidate(journalProvider(trip.id))),
        data: (list) {
          final placeNames = {for (final p in places) p.id: p.name};
          Widget card(JournalEntry entry) => _EntryCard(
                entry: entry,
                placeName: placeNames[entry.placeId],
                mine: canEditEntry(entry, userId),
                onEdit: () => openForm(entry),
                onDelete: () => _delete(context, ref, entry),
              );
          // Two columns (`sm:grid-cols-2`): entries alternate between the columns, reading left to right.
          Widget column(int start) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                for (var i = start; i < list.length; i += 2) ...[
                  if (i > start) const SizedBox(height: 16),
                  card(list[i]),
                ],
              ]);
          return WebTabBody(
            children: [
              Row(children: [
                Expanded(child: Text('Travel journal', style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w600, color: ink))),
                Flexible(
                  flex: 3,
                  child: Wrap(alignment: WrapAlignment.end, crossAxisAlignment: WrapCrossAlignment.center, spacing: 8, runSpacing: 8, children: [
                    JournalAiActions(trip: trip, hasEntries: list.isNotEmpty),
                    FilledButton.icon(
                      style: FilledButton.styleFrom(minimumSize: webSmallButton, padding: const EdgeInsets.symmetric(horizontal: 14)),
                      onPressed: () => openForm(),
                      icon: const Icon(Icons.add, size: 18),
                      label: const Text('New entry'),
                    ),
                  ]),
                ),
              ]),
              const SizedBox(height: 24),
              if (list.isEmpty)
                Card(
                  child: EmptyState(
                    icon: Icons.menu_book_outlined,
                    title: 'No entries yet',
                    message: 'Keep memories of each day - entries can be written offline and sync later.',
                    action: FilledButton(onPressed: () => openForm(), child: const Text('Write the first entry')),
                  ),
                )
              else
                Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Expanded(child: column(0)),
                  const SizedBox(width: 16),
                  Expanded(child: column(1)),
                ]),
            ],
          );
        },
      );
    }

    return Scaffold(
      backgroundColor: Colors.transparent,
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => openForm(),
        icon: const Icon(Icons.edit_note),
        label: const Text('New entry'),
      ),
      body: entries.when(
        loading: () => const LoadingBlock(),
        error: (e, _) => ErrorBlock(message: errorMessage(e), onRetry: () => ref.invalidate(journalProvider(trip.id))),
        data: (list) {
          if (list.isEmpty) {
            return EmptyState(
              icon: Icons.menu_book_outlined,
              title: 'No entries yet',
              message: 'Keep memories of each day - entries can be written offline and sync later.',
              action: FilledButton(onPressed: () => openForm(), child: const Text('Write the first entry')),
            );
          }
          final placeNames = {for (final p in places) p.id: p.name};
          return Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 720),
              child: ListView.separated(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
                itemCount: list.length + 1,
                separatorBuilder: (_, _) => const SizedBox(height: 12),
                itemBuilder: (_, i) {
                  if (i == 0) return JournalAiActions(trip: trip, hasEntries: true);
                  final entry = list[i - 1];
                  return _EntryCard(
                    entry: entry,
                    placeName: placeNames[entry.placeId],
                    mine: canEditEntry(entry, userId),
                    onEdit: () => openForm(entry),
                    onDelete: () => _delete(context, ref, entry),
                  );
                },
              ),
            ),
          );
        },
      ),
    );
  }

  Future<void> _delete(BuildContext context, WidgetRef ref, JournalEntry entry) async {
    final ok = await confirmDialog(context, title: 'Delete entry', message: 'Delete this journal entry?', confirmLabel: 'Delete', destructive: true);
    if (!ok) return;
    try {
      await ref.read(syncProvider.notifier).deleteDoc(Entity.journal, trip.id, entry.id);
      toast('Entry deleted');
    } catch (e) {
      toast(errorMessage(e), error: true);
    }
  }
}

enum _EntryAction { edit, delete }

class _EntryCard extends StatelessWidget {
  const _EntryCard({required this.entry, required this.placeName, required this.mine, required this.onEdit, required this.onDelete});

  final JournalEntry entry;
  final String? placeName;
  final bool mine;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final hasLocation = entry.lat != null && entry.lng != null;
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 8, 16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Semantics(label: 'Mood ${entry.mood}', child: Text(moodEmoji(entry.mood), style: const TextStyle(fontSize: 28))),
            const SizedBox(width: 10),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(entryHeading(entry), style: textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
                  const SizedBox(height: 4),
                  Wrap(spacing: 10, runSpacing: 2, crossAxisAlignment: WrapCrossAlignment.center, children: [
                    Text(formatDate(entry.date), style: const TextStyle(color: muted, fontSize: 12)),
                    Row(mainAxisSize: MainAxisSize.min, children: [
                      UserAvatar(name: entry.author.name, url: entry.author.avatarUrl, radius: 9),
                      const SizedBox(width: 5),
                      Text(entry.author.name, style: const TextStyle(color: muted, fontSize: 12)),
                    ]),
                  ]),
                ]),
              ),
            ),
            if (mine && isWebLayout(context)) ...[
              IconButton(tooltip: 'Edit entry', onPressed: onEdit, visualDensity: VisualDensity.compact, icon: const Icon(Icons.edit_outlined, size: 18, color: muted)),
              IconButton(tooltip: 'Delete entry', onPressed: onDelete, visualDensity: VisualDensity.compact, icon: const Icon(Icons.delete_outline, size: 18, color: muted)),
            ] else if (mine)
              PopupMenuButton<_EntryAction>(
                tooltip: 'Entry actions',
                onSelected: (a) => a == _EntryAction.edit ? onEdit() : onDelete(),
                itemBuilder: (_) => const [
                  PopupMenuItem(value: _EntryAction.edit, child: ListTile(dense: true, contentPadding: EdgeInsets.zero, leading: Icon(Icons.edit_outlined), title: Text('Edit'))),
                  PopupMenuItem(value: _EntryAction.delete, child: ListTile(dense: true, contentPadding: EdgeInsets.zero, leading: Icon(Icons.delete_outline, color: danger), title: Text('Delete', style: TextStyle(color: danger)))),
                ],
              )
            else
              const SizedBox(width: 8),
          ]),
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const SizedBox(height: 10),
              Text(entry.body, style: const TextStyle(height: 1.4)),
              if (placeName != null || hasLocation) ...[
                const SizedBox(height: 10),
                Wrap(spacing: 14, runSpacing: 4, children: [
                  if (placeName != null) _MetaLine(icon: Icons.place_outlined, text: placeName!),
                  if (hasLocation) _MetaLine(icon: Icons.my_location, text: coordsLabel(entry.lat!, entry.lng!)),
                ]),
              ],
              if (entry.photos.isNotEmpty) ...[
                const SizedBox(height: 12),
                GridView.count(
                  crossAxisCount: 3,
                  mainAxisSpacing: 6,
                  crossAxisSpacing: 6,
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  children: [
                    for (var i = 0; i < entry.photos.length; i++)
                      Semantics(
                        button: true,
                        label: 'Photo ${i + 1} of the entry',
                        child: GestureDetector(
                          onTap: () => _openViewer(context, entry.photos, i),
                          child: NetImage(entry.photos[i], width: 300, height: 300, radius: 8),
                        ),
                      ),
                  ],
                ),
              ],
            ]),
          ),
        ]),
      ),
    );
  }

  void _openViewer(BuildContext context, List<String> urls, int index) {
    Navigator.of(context).push(MaterialPageRoute<void>(fullscreenDialog: true, builder: (_) => PhotoViewer(urls: urls, initialIndex: index)));
  }
}

class _MetaLine extends StatelessWidget {
  const _MetaLine({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) => Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(icon, size: 15, color: muted),
        const SizedBox(width: 4),
        Flexible(child: Text(text, style: const TextStyle(color: muted, fontSize: 12.5))),
      ]);
}

/// Full-screen swipeable, zoomable photo viewer.
class PhotoViewer extends StatefulWidget {
  const PhotoViewer({super.key, required this.urls, this.initialIndex = 0});

  final List<String> urls;
  final int initialIndex;

  @override
  State<PhotoViewer> createState() => _PhotoViewerState();
}

class _PhotoViewerState extends State<PhotoViewer> {
  late final PageController _controller = PageController(initialPage: widget.initialIndex);
  late int _index = widget.initialIndex;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: Colors.black,
        appBar: AppBar(
          backgroundColor: Colors.black,
          foregroundColor: Colors.white,
          title: Text('${_index + 1} / ${widget.urls.length}', style: const TextStyle(fontSize: 15)),
        ),
        body: PageView.builder(
          controller: _controller,
          itemCount: widget.urls.length,
          onPageChanged: (i) => setState(() => _index = i),
          itemBuilder: (_, i) => InteractiveViewer(
            minScale: 1,
            maxScale: 5,
            child: Center(child: NetImage(widget.urls[i], width: MediaQuery.sizeOf(context).width, fit: BoxFit.contain)),
          ),
        ),
      );
}
