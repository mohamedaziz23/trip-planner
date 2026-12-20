import 'package:material_ui/material_ui.dart';

import '../../core/models/trip.dart';
import '../../core/ui/responsive.dart';
import 'flights_section.dart';
import 'ideas_section.dart';
import 'stays_section.dart';

/// "Explore" tab: everything about the destination that is not trip data yet — how to get there,
/// where to sleep, and what to do each day. All of it is online-only suggestions; the traveller
/// decides what becomes part of the trip.
class DiscoverTab extends StatelessWidget {
  const DiscoverTab({super.key, required this.trip});

  final Trip trip;

  @override
  Widget build(BuildContext context) {
    final flights = FlightsSection(trip: trip);
    final stays = StaysSection(trip: trip);
    final ideas = IdeasSection(trip: trip);

    if (isWebLayout(context)) {
      // wide browser: the two searches side by side, the day-by-day ideas underneath
      final twoColumns = isDesktopLayout(context);
      return SingleChildScrollView(
        padding: const EdgeInsets.only(top: 16, bottom: 32),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (twoColumns)
            IntrinsicHeight(
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Expanded(child: flights),
                const SizedBox(width: 16),
                Expanded(child: stays),
              ]),
            )
          else ...[
            flights,
            const SizedBox(height: 16),
            stays,
          ],
          const SizedBox(height: 16),
          ideas,
        ]),
      );
    }

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
      children: [flights, const SizedBox(height: 16), stays, const SizedBox(height: 16), ideas],
    );
  }
}
