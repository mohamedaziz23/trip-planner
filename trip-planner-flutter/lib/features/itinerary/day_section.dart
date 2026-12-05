import 'package:material_ui/material_ui.dart';

import '../../core/models/trip_docs.dart';
import '../../core/ui/responsive.dart';
import '../../core/ui/theme.dart';
import '../../core/util/constants.dart';
import '../../core/util/format.dart';
import 'itinerary_logic.dart';

/// One day of the itinerary (or "Not scheduled"): header, drag-and-drop list of stops and
/// the travel info between consecutive stops.
class DaySection extends StatelessWidget {
  const DaySection({
    super.key,
    required this.day,
    required this.date,
    required this.places,
    required this.legs,
    required this.estimated,
    required this.onAdd,
    required this.onEdit,
    required this.onDelete,
    required this.onMove,
    required this.onFocus,
    required this.onReorder,
    this.days = 0,
    this.onMoveToDay,
  });

  /// Number of days of the trip and the direct "move to day" action (web layout: inline dropdown).
  final int days;
  final void Function(Place place, int? day)? onMoveToDay;

  /// Null = not scheduled.
  final int? day;
  final DateTime? date;
  final List<Place> places;
  final List<RouteLeg> legs;
  final bool estimated;
  final VoidCallback onAdd;
  final void Function(Place) onEdit;
  final void Function(Place) onDelete;
  final void Function(Place) onMove;
  final void Function(Place) onFocus;

  /// (oldIndex, newIndex after removal)
  final void Function(int oldIndex, int newIndex) onReorder;

  @override
  Widget build(BuildContext context) {
    final total = dayTotalMinutes(places, legs);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
          Container(width: 12, height: 12, decoration: BoxDecoration(color: dayColor(day), shape: BoxShape.circle)),
          const SizedBox(width: 8),
          Expanded(
            child: Text.rich(
              TextSpan(children: [
                TextSpan(text: day == null ? 'Not scheduled' : 'Day $day', style: const TextStyle(fontWeight: FontWeight.w700)),
                if (day != null && date != null) TextSpan(text: ' · ${formatDate(date, pattern: 'EEE d MMM')}', style: const TextStyle(color: muted)),
              ]),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 14),
            ),
          ),
          if (day != null && places.isNotEmpty) Text('≈ ${formatMinutes(total)}', style: const TextStyle(color: muted, fontSize: 12)),
        ]),
      ),
      if (places.isEmpty)
        OutlinedButton.icon(onPressed: onAdd, icon: const Icon(Icons.add, size: 18), label: const Text('Add a place to this day'))
      else
        ReorderableListView(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          buildDefaultDragHandles: false,
          onReorderItem: onReorder,
          children: [
            for (var i = 0; i < places.length; i++)
              Column(
                key: ValueKey(places[i].id),
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  PlaceRow(
                    place: places[i],
                    index: i,
                    onTap: () => onFocus(places[i]),
                    onEdit: () => onEdit(places[i]),
                    onMove: () => onMove(places[i]),
                    onDelete: () => onDelete(places[i]),
                    days: days,
                    onMoveToDay: onMoveToDay == null ? null : (d) => onMoveToDay!(places[i], d),
                  ),
                  if (i < legs.length) LegInfo(leg: legs[i], estimated: estimated) else const SizedBox(height: 8),
                ],
              ),
          ],
        ),
    ]);
  }
}

enum _PlaceAction { edit, move, delete }

class PlaceRow extends StatelessWidget {
  const PlaceRow({
    super.key,
    required this.place,
    required this.index,
    required this.onTap,
    required this.onEdit,
    required this.onMove,
    required this.onDelete,
    this.days = 0,
    this.onMoveToDay,
  });

  /// Web layout only: day dropdown + edit / delete buttons (like the PWA row) instead of the menu.
  final int days;
  final void Function(int? day)? onMoveToDay;

  final Place place;
  final int index;
  final VoidCallback onTap;
  final VoidCallback onEdit;
  final VoidCallback onMove;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final subtitle = [
      ?place.startTime,
      if (place.durationMin > 0) formatMinutes(place.durationMin),
      capitalize(place.category),
    ].join(' · ');
    final web = isWebLayout(context) && onMoveToDay != null;
    return Container(
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(10), border: Border.all(color: line)),
      padding: const EdgeInsets.fromLTRB(2, 4, 0, 4),
      child: Row(children: [
        ReorderableDragStartListener(
          index: index,
          child: Semantics(
            label: 'Reorder ${place.name}',
            child: const Padding(padding: EdgeInsets.symmetric(horizontal: 8, vertical: 10), child: Icon(Icons.drag_indicator, color: muted, size: 22)),
          ),
        ),
        Container(
          width: 26,
          height: 26,
          alignment: Alignment.center,
          decoration: BoxDecoration(color: dayColor(place.day), shape: BoxShape.circle),
          child: Text(place.day == null ? '•' : '${index + 1}', style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w700)),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: InkWell(
            borderRadius: BorderRadius.circular(8),
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(place.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14)),
                if (subtitle.isNotEmpty) Text(subtitle, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: muted, fontSize: 12)),
              ]),
            ),
          ),
        ),
        if (web) ..._webActions() else _menu(),
      ]),
    );
  }

  Widget _menu() => PopupMenuButton<_PlaceAction>(
        tooltip: 'Actions for ${place.name}',
        icon: const Icon(Icons.more_vert, color: muted),
        onSelected: (a) {
          switch (a) {
            case _PlaceAction.edit:
              onEdit();
            case _PlaceAction.move:
              onMove();
            case _PlaceAction.delete:
              onDelete();
          }
        },
        itemBuilder: (_) => const [
          PopupMenuItem(value: _PlaceAction.edit, child: ListTile(dense: true, contentPadding: EdgeInsets.zero, leading: Icon(Icons.edit_outlined), title: Text('Edit'))),
          PopupMenuItem(value: _PlaceAction.move, child: ListTile(dense: true, contentPadding: EdgeInsets.zero, leading: Icon(Icons.event_outlined), title: Text('Move to day...'))),
          PopupMenuItem(value: _PlaceAction.delete, child: ListTile(dense: true, contentPadding: EdgeInsets.zero, leading: Icon(Icons.delete_outline, color: danger), title: Text('Delete', style: TextStyle(color: danger)))),
        ],
      );

  List<Widget> _webActions() => [
        Semantics(
          label: 'Move ${place.name} to another day',
          child: Container(
            height: 32,
            padding: const EdgeInsets.symmetric(horizontal: 6),
            decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(6), border: Border.all(color: line)),
            child: DropdownButtonHideUnderline(
              child: DropdownButton<int>(
                value: (place.day ?? 0) <= days ? (place.day ?? 0) : 0,
                isDense: true,
                style: const TextStyle(fontSize: 12, color: ink),
                items: [
                  const DropdownMenuItem(value: 0, child: Text('Unscheduled')),
                  for (var d = 1; d <= days; d++) DropdownMenuItem(value: d, child: Text('Day $d')),
                ],
                onChanged: (v) {
                  if (v != null && v != (place.day ?? 0)) onMoveToDay!(v == 0 ? null : v);
                },
              ),
            ),
          ),
        ),
        const SizedBox(width: 2),
        IconButton(tooltip: 'Edit ${place.name}', onPressed: onEdit, visualDensity: VisualDensity.compact, icon: const Icon(Icons.edit_outlined, size: 18, color: muted)),
        IconButton(tooltip: 'Delete ${place.name}', onPressed: onDelete, visualDensity: VisualDensity.compact, icon: const Icon(Icons.delete_outline, size: 18, color: muted)),
        const SizedBox(width: 2),
      ];
}

/// Travel time between two consecutive stops.
class LegInfo extends StatelessWidget {
  const LegInfo({super.key, required this.leg, required this.estimated});

  final RouteLeg leg;
  final bool estimated;

  Widget _item(IconData icon, String semantics, String text) => Row(mainAxisSize: MainAxisSize.min, children: [
        Semantics(label: semantics, child: Icon(icon, size: 15, color: muted)),
        const SizedBox(width: 4),
        Text(text),
      ]);

  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.only(left: 30),
        padding: const EdgeInsets.fromLTRB(14, 4, 0, 4),
        decoration: const BoxDecoration(border: Border(left: BorderSide(color: line, width: 2))),
        child: DefaultTextStyle.merge(
          style: const TextStyle(color: muted, fontSize: 12),
          child: Wrap(spacing: 12, runSpacing: 2, crossAxisAlignment: WrapCrossAlignment.center, children: [
            _item(Icons.directions_car_outlined, 'By car', formatMinutes(leg.driveMin)),
            _item(Icons.directions_walk, 'On foot', formatMinutes(leg.walkMin)),
            Text('${formatKm(leg.distanceKm)} km'),
            if (estimated) const Text('estimate', style: TextStyle(fontStyle: FontStyle.italic)),
          ]),
        ),
      );
}
