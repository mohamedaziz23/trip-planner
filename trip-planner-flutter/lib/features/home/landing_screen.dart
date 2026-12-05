import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/ui/responsive.dart';
import '../../core/ui/theme.dart';
import '../auth/auth_widgets.dart';

const _features = [
  (Icons.map_outlined, 'Itinerary on a map', 'Add places, drag them into days, and see each day’s route with travel times.'),
  (Icons.account_balance_wallet_outlined, 'Shared budget', 'Log expenses in any currency, converted automatically, with alerts at 80% of the budget.'),
  (Icons.checklist, 'Smart packing list', 'A checklist generated from your trip type, activities, season and travellers.'),
  (Icons.menu_book_outlined, 'Travel journal', 'Write dated entries with photos and moods, even with no connection.'),
  (Icons.cloud_off_outlined, 'Works offline', 'Every trip you opened stays readable; changes sync when you reconnect.'),
  (Icons.forum_outlined, 'Community forum', 'Ask other travellers and get a notification when someone answers.'),
];

/// Home page of the website for visitors (the browser design of the old PWA).
/// Signed-in users are redirected to their trips; the mobile app goes straight to the login.
class LandingScreen extends StatelessWidget {
  const LandingScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width >= webBreakpoint;
    return Scaffold(
      backgroundColor: canvas,
      body: Column(children: [
        // header: logo and the two account links
        Container(
          height: 56,
          decoration: const BoxDecoration(color: Colors.white, border: Border(bottom: BorderSide(color: line))),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: pageMaxWidth),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Row(children: [
                  const AppLogo(size: 30),
                  const SizedBox(width: 10),
                  Text('Trip Planner', style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800, color: brandDark)),
                  const Spacer(),
                  TextButton(onPressed: () => context.go('/login'), child: const Text('Log in', style: TextStyle(color: ink, fontWeight: FontWeight.w600))),
                  const SizedBox(width: 4),
                  FilledButton(onPressed: () => context.go('/register'), style: FilledButton.styleFrom(minimumSize: const Size(0, 38)), child: const Text('Sign up')),
                ]),
              ),
            ),
          ),
        ),
        Expanded(
          child: SingleChildScrollView(
            child: Column(children: [
              PageContainer(
                padding: EdgeInsets.fromLTRB(16, wide ? 32 : 20, 16, 24),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  // hero
                  Container(
                    padding: EdgeInsets.symmetric(horizontal: wide ? 48 : 24, vertical: wide ? 56 : 36),
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(colors: [brand, brandDark], begin: Alignment.topLeft, end: Alignment.bottomRight),
                      borderRadius: BorderRadius.circular(24),
                    ),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      const Text('TRIP PLANNER', style: TextStyle(color: brandLight, fontSize: 13, fontWeight: FontWeight.w700, letterSpacing: 1.4)),
                      const SizedBox(height: 12),
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 680),
                        child: Text(
                          'Plan the whole trip together, in one app that works offline.',
                          style: TextStyle(color: Colors.white, fontSize: wide ? 44 : 28, fontWeight: FontWeight.w800, height: 1.12),
                        ),
                      ),
                      const SizedBox(height: 16),
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 560),
                        child: Text(
                          'Itinerary, budget, packing list and memories for your group — installable on your phone and available even when roaming is not.',
                          style: TextStyle(color: const Color(0xFFF0FDFA), fontSize: wide ? 18 : 16, height: 1.4),
                        ),
                      ),
                      const SizedBox(height: 28),
                      Wrap(spacing: 12, runSpacing: 12, children: [
                        FilledButton(
                          onPressed: () => context.go('/register'),
                          style: FilledButton.styleFrom(backgroundColor: Colors.white, foregroundColor: brandDark, minimumSize: const Size(0, 48), padding: const EdgeInsets.symmetric(horizontal: 24)),
                          child: const Text('Create an account', style: TextStyle(fontWeight: FontWeight.w700)),
                        ),
                        OutlinedButton(
                          onPressed: () => context.go('/login'),
                          style: OutlinedButton.styleFrom(foregroundColor: Colors.white, side: const BorderSide(color: Colors.white54), minimumSize: const Size(0, 48), padding: const EdgeInsets.symmetric(horizontal: 24)),
                          child: const Text('Log in', style: TextStyle(fontWeight: FontWeight.w700)),
                        ),
                      ]),
                    ]),
                  ),
                  const SizedBox(height: 48),
                  Text('Everything for one trip, in one place', style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
                  const SizedBox(height: 20),
                  LayoutBuilder(builder: (context, c) {
                    final columns = c.maxWidth >= 900 ? 3 : (c.maxWidth >= 560 ? 2 : 1);
                    const gap = 16.0;
                    final width = (c.maxWidth - gap * (columns - 1)) / columns;
                    return Wrap(spacing: gap, runSpacing: gap, children: [
                      for (final f in _features)
                        SizedBox(
                          width: width,
                          child: Container(
                            padding: const EdgeInsets.all(20),
                            decoration: BoxDecoration(color: Colors.white, border: Border.all(color: line), borderRadius: BorderRadius.circular(12)),
                            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              Icon(f.$1, color: brand, size: 26),
                              const SizedBox(height: 12),
                              Text(f.$2, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
                              const SizedBox(height: 4),
                              Text(f.$3, style: const TextStyle(color: muted, height: 1.4)),
                            ]),
                          ),
                        ),
                    ]);
                  }),
                ]),
              ),
              Container(
                width: double.infinity,
                margin: const EdgeInsets.only(top: 24),
                padding: const EdgeInsets.symmetric(vertical: 24),
                decoration: const BoxDecoration(color: Colors.white, border: Border(top: BorderSide(color: line))),
                child: const Text('Trip Planner · works offline · installable', textAlign: TextAlign.center, style: TextStyle(color: muted, fontSize: 12)),
              ),
            ]),
          ),
        ),
      ]),
    );
  }
}
