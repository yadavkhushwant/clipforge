import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../features/auth/auth_screen.dart';
import '../../features/highlights/highlights_screen.dart';
import '../../features/home/home_screen.dart';
import '../../features/ingest/ingest_screen.dart';
import '../../features/onboarding/onboarding_screen.dart';
import '../../features/paywall/paywall_screen.dart';
import '../../features/render/trim_render_screen.dart';
import '../../features/settings/settings_screen.dart';
import '../providers/app_providers.dart';

class RouterRefreshNotifier extends ChangeNotifier {
  RouterRefreshNotifier(Ref ref) {
    ref.listen(authUserProvider, (_, _) => notifyListeners());
    ref.listen(userPreferencesProvider, (_, _) => notifyListeners());
  }
}

final routerRefreshNotifierProvider = Provider<RouterRefreshNotifier>((ref) {
  final notifier = RouterRefreshNotifier(ref);
  ref.onDispose(notifier.dispose);
  return notifier;
});

final appRouterProvider = Provider<GoRouter>((ref) {
  final refreshNotifier = ref.watch(routerRefreshNotifierProvider);

  return GoRouter(
    initialLocation: '/splash',
    refreshListenable: refreshNotifier,
    redirect: (context, state) {
      final authState = ref.read(authUserProvider);
      final prefsState = ref.read(userPreferencesProvider);
      final location = state.matchedLocation;

      if (authState.isLoading) {
        return location == '/splash' ? null : '/splash';
      }

      final user = authState.value;
      if (user == null) {
        return location == '/auth' ? null : '/auth';
      }

      if (prefsState.isLoading) {
        return location == '/splash' ? null : '/splash';
      }

      final rightsConfirmed = prefsState.value?.rightsConfirmed ?? false;
      if (!rightsConfirmed) {
        return location == '/onboarding' ? null : '/onboarding';
      }

      if (location == '/splash' ||
          location == '/auth' ||
          location == '/onboarding') {
        return '/home';
      }
      return null;
    },
    routes: [
      GoRoute(
        path: '/',
        redirect: (_, _) => '/home',
      ),
      GoRoute(
        path: '/splash',
        builder: (context, state) => const Scaffold(
          body: Center(child: CircularProgressIndicator()),
        ),
      ),
      GoRoute(
        path: '/auth',
        name: 'auth',
        builder: (context, state) => const AuthScreen(),
      ),
      GoRoute(
        path: '/onboarding',
        name: 'onboarding',
        builder: (context, state) => const OnboardingScreen(),
      ),
      GoRoute(
        path: '/home',
        name: 'home',
        builder: (context, state) => const HomeScreen(),
      ),
      GoRoute(
        path: '/ingest',
        name: 'ingest',
        builder: (context, state) => const IngestScreen(),
      ),
      GoRoute(
        path: '/highlights',
        name: 'highlights',
        builder: (context, state) => const HighlightsScreen(),
      ),
      GoRoute(
        path: '/trim-render',
        name: 'trim-render',
        builder: (context, state) => const TrimRenderScreen(),
      ),
      GoRoute(
        path: '/paywall',
        name: 'paywall',
        builder: (context, state) => const PaywallScreen(),
      ),
      GoRoute(
        path: '/settings',
        name: 'settings',
        builder: (context, state) => const SettingsScreen(),
      ),
    ],
    errorBuilder: (context, state) => const HomeScreen(),
  );
});
