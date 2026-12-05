import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../features/admin/admin_screen.dart';
import '../../features/auth/forgot_password_screen.dart';
import '../../features/auth/login_screen.dart';
import '../../features/auth/register_screen.dart';
import '../../features/auth/reset_password_screen.dart';
import '../../features/forum/forum_list_screen.dart';
import '../../features/forum/forum_new_screen.dart';
import '../../features/forum/forum_post_screen.dart';
import '../../features/home/home_shell.dart';
import '../../features/home/landing_screen.dart';
import '../../features/home/splash_screen.dart';
import '../../features/profile/profile_screen.dart';
import '../../features/trips/invite_screen.dart';
import '../../features/trips/new_trip_screen.dart';
import '../../features/trips/shared_trip_screen.dart';
import '../../features/trips/trip_screen.dart';
import '../../features/trips/trips_list_screen.dart';
import '../auth/auth_controller.dart';

bool _isPublic(String location) =>
    location == '/' ||
    location.startsWith('/login') ||
    location.startsWith('/register') ||
    location.startsWith('/forgot-password') ||
    location.startsWith('/reset-password') ||
    location.startsWith('/invite/') ||
    location.startsWith('/share/');

/// Where to go once logged in: the page the user wanted, or the trip list.
String _afterLogin(GoRouterState state) {
  final next = state.uri.queryParameters['next'];
  return next != null && next.startsWith('/') && !next.startsWith('//') ? next : '/trips';
}

final routerProvider = Provider<GoRouter>((ref) {
  // re-run `redirect` whenever the session changes
  final refresh = ValueNotifier<int>(0);
  ref.listen(authProvider, (_, _) => refresh.value++);
  ref.onDispose(refresh.dispose);

  return GoRouter(
    initialLocation: '/',
    refreshListenable: refresh,
    redirect: (context, state) {
      final auth = ref.read(authProvider);
      final location = state.matchedLocation;
      if (auth.status == AuthStatus.loading) return location == '/splash' ? null : '/splash';
      if (!auth.isAuthenticated) {
        // the browser shows the landing page (like the PWA); the mobile app goes straight to the login
        if (location == '/') return kIsWeb ? null : '/login';
        if (_isPublic(location)) return null;
        return '/login?next=${Uri.encodeComponent(state.uri.toString())}';
      }
      if (location == '/' || location == '/splash' || location == '/login' || location == '/register') return _afterLogin(state);
      return null;
    },
    routes: [
      GoRoute(path: '/', builder: (_, _) => const LandingScreen()),
      GoRoute(path: '/splash', builder: (_, _) => const SplashScreen()),
      GoRoute(path: '/login', builder: (_, state) => LoginScreen(next: state.uri.queryParameters['next'])),
      GoRoute(
        path: '/register',
        builder: (_, state) => RegisterScreen(next: state.uri.queryParameters['next'], email: state.uri.queryParameters['email']),
      ),
      GoRoute(path: '/forgot-password', builder: (_, _) => const ForgotPasswordScreen()),
      GoRoute(path: '/reset-password', builder: (_, state) => ResetPasswordScreen(token: state.uri.queryParameters['token'])),
      GoRoute(path: '/invite/:token', builder: (_, state) => InviteScreen(token: state.pathParameters['token']!)),
      GoRoute(path: '/share/:token', builder: (_, state) => SharedTripScreen(token: state.pathParameters['token']!)),
      // The signed-in app. Every page lives inside the shell: on the web it supplies the top bar,
      // on mobile the bottom navigation (shown on the four root pages only; deeper pages are full screen).
      StatefulShellRoute.indexedStack(
        builder: (_, _, navigationShell) => HomeShell(navigationShell: navigationShell),
        branches: [
          StatefulShellBranch(routes: [
            GoRoute(
              path: '/trips',
              builder: (_, _) => const TripsListScreen(),
              routes: [
                // "new" must come before ":id"
                GoRoute(path: 'new', builder: (_, _) => const NewTripScreen()),
                GoRoute(
                  path: ':id',
                  builder: (_, state) => TripScreen(
                    tripId: state.pathParameters['id']!,
                    initialTab: int.tryParse(state.uri.queryParameters['tab'] ?? '') ?? 0,
                    offerPlan: state.uri.queryParameters['plan'] == '1',
                  ),
                ),
              ],
            ),
          ]),
          StatefulShellBranch(routes: [
            GoRoute(
              path: '/forum',
              builder: (_, _) => const ForumListScreen(),
              routes: [
                GoRoute(path: 'new', builder: (_, _) => const ForumNewScreen()),
                GoRoute(path: ':id', builder: (_, state) => ForumPostScreen(postId: state.pathParameters['id']!)),
              ],
            ),
          ]),
          StatefulShellBranch(routes: [GoRoute(path: '/profile', builder: (_, _) => const ProfileScreen())]),
          StatefulShellBranch(routes: [GoRoute(path: '/admin', builder: (_, _) => const AdminScreen())]),
        ],
      ),
    ],
  );
});
