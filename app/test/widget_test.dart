import 'package:clipforge/core/config/app_env.dart';
import 'package:clipforge/core/models/entitlement_dto.dart';
import 'package:clipforge/core/models/health_ping.dart';
import 'package:clipforge/core/models/remote_config_dto.dart';
import 'package:clipforge/core/network/api_client.dart';
import 'package:clipforge/core/providers/app_providers.dart';
import 'package:clipforge/core/storage/offline_cache_repository.dart';
import 'package:clipforge/features/auth/auth_repository.dart';
import 'package:clipforge/features/highlights/mode_b/slm_providers.dart';
import 'package:clipforge/features/ingest/ingest_controller.dart';
import 'package:clipforge/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fakes.dart';

void main() {
  const testEnv = AppEnv(
    apiBaseUrl: 'http://localhost:8000',
    supabaseUrl: 'https://test.supabase.co',
    supabaseAnonKey: 'test-anon-key',
    googleWebClientId: '',
    googleIosClientId: '',
  );

  ProviderScope buildTestApp({
    required FakeAuthRepository authRepo,
    required OfflineCacheRepository cache,
    EntitlementDto? entitlement,
  }) {
    return ProviderScope(
      overrides: [
        appEnvProvider.overrideWithValue(testEnv),
        authRepositoryProvider.overrideWithValue(authRepo),
        offlineCacheRepositoryProvider.overrideWithValue(cache),
        ingestDirectoryResolverProvider.overrideWithValue(
          () async => '/tmp/clipforge_widget_test',
        ),
        slmModelsDirectoryProvider.overrideWithValue(
          () async => '/tmp/clipforge_widget_models',
        ),
        remoteConfigProvider.overrideWithBuild((_, _) async => null),
        entitlementProvider.overrideWithBuild(
          (_, _) async => entitlement == null
              ? null
              : CachedResult(
                  data: entitlement,
                  fromCache: false,
                  isStale: false,
                ),
        ),
      ],
      child: const ClipForgeApp(),
    );
  }

  test('HealthPing freezed model round-trips JSON', () {
    const ping = HealthPing(status: 'ok', service: 'clipforge-backend');
    final decoded = HealthPing.fromJson(ping.toJson());
    expect(decoded, ping);
  });

  testWidgets(
    'unauthenticated user sees AuthScreen and can sign in to Onboarding',
    (tester) async {
      final authRepo = FakeAuthRepository();
      addTearDown(authRepo.dispose);

      final cache = OfflineCacheRepository(
        keyValueStore: InMemoryKeyValueStore(),
        secureTokenStore: InMemorySecureTokenStore(),
      );

      await tester.pumpWidget(buildTestApp(authRepo: authRepo, cache: cache));
      await tester.pumpAndSettle();

      expect(find.text('Sign In'), findsOneWidget);
      expect(find.text('Continue with Google'), findsOneWidget);

      await tester.enterText(
        find.widgetWithText(TextFormField, 'Email'),
        'creator@example.com',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Password'),
        'secret123',
      );
      await tester.tap(find.text('Sign In'));
      await tester.pumpAndSettle();

      expect(find.text('Creator Rights & Attribution'), findsOneWidget);

      final continueFinder = find.widgetWithText(
        FilledButton,
        'Confirm & Continue',
      );
      expect(tester.widget<FilledButton>(continueFinder).onPressed, isNull);

      await tester.tap(find.byType(CheckboxListTile));
      await tester.pump();
      expect(tester.widget<FilledButton>(continueFinder).onPressed, isNotNull);

      await tester.tap(continueFinder);
      await tester.pumpAndSettle();

      expect(find.text('Turn any video into vertical reels'), findsOneWidget);
      final savedPrefs = await cache.loadPreferences('user-1');
      expect(savedPrefs.rightsConfirmed, isTrue);
    },
  );

  testWidgets('sign up can verify email using OTP and proceed to Onboarding', (
    tester,
  ) async {
    final authRepo = FakeAuthRepository(requireOtpOnSignUp: true);
    addTearDown(authRepo.dispose);

    final cache = OfflineCacheRepository(
      keyValueStore: InMemoryKeyValueStore(),
      secureTokenStore: InMemorySecureTokenStore(),
    );

    await tester.pumpWidget(buildTestApp(authRepo: authRepo, cache: cache));
    await tester.pumpAndSettle();

    await tester.tap(find.text('New to ClipForge AI? Create an account'));
    await tester.pump();

    await tester.enterText(
      find.widgetWithText(TextFormField, 'Email'),
      'otpuser@example.com',
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Password'),
      'secret123',
    );
    await tester.tap(find.text('Create Account'));
    await tester.pumpAndSettle();

    expect(find.text('Verify Email OTP'), findsOneWidget);

    await tester.tap(find.text('Resend OTP Code'));
    await tester.pumpAndSettle();
    expect(authRepo.resendCalls, 1);

    await tester.enterText(
      find.widgetWithText(TextFormField, 'Verification Code (OTP)'),
      '123456',
    );
    await tester.tap(find.text('Verify & Continue'));
    await tester.pumpAndSettle();

    expect(find.text('Creator Rights & Attribution'), findsOneWidget);
  });

  testWidgets(
    'settings screen shows tier, updates CC preference, and signs out',
    (tester) async {
      const user = AuthUser(
        id: 'user-pro',
        email: 'pro@example.com',
        displayName: 'Pro Creator',
      );
      final authRepo = FakeAuthRepository(
        initialUser: user,
        accessToken: 'jwt',
      );
      addTearDown(authRepo.dispose);

      final cache = OfflineCacheRepository(
        keyValueStore: InMemoryKeyValueStore(),
        secureTokenStore: InMemorySecureTokenStore(),
      );

      await tester.pumpWidget(
        buildTestApp(
          authRepo: authRepo,
          cache: cache,
          entitlement: EntitlementDto(
            userId: user.id,
            tier: 'pro',
            status: 'active',
            limits: const TierLimitsDto(
              tier: 'pro',
              dailyRenderLimit: 50,
              maxResolution: 1080,
              slmUnlocked: true,
            ),
            entitlementToken: 'token',
            tokenExpiresAt: DateTime.utc(2026, 11, 26),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Complete onboarding first
      await tester.tap(find.byType(CheckboxListTile));
      await tester.pump();
      await tester.tap(find.text('Confirm & Continue'));
      await tester.pumpAndSettle();

      expect(find.text('PRO • 1080p'), findsOneWidget);
      expect(find.text('50/50 left'), findsOneWidget);
      expect(find.text('Pro Plan'), findsOneWidget);
      expect(find.text('On-Device AI Models'), findsOneWidget);

      await tester.tap(find.byIcon(Icons.settings_outlined));
      await tester.pumpAndSettle();

      expect(find.text('Pro Creator'), findsOneWidget);
      expect(find.text('pro@example.com'), findsOneWidget);
      expect(find.text('On-Device AI Models'), findsNothing);
      expect(find.text('Plan: PRO'), findsOneWidget);
      expect(find.text('AI Deep Scan: Included'), findsOneWidget);
      expect(find.textContaining('Creative Commons'), findsNothing);

      await tester.ensureVisible(find.text('Light'));
      await tester.tap(find.text('Light'));
      await tester.pumpAndSettle();
      expect((await cache.loadPreferences(user.id)).themeMode, 'light');

      final signOutFinder = find.text('Sign Out');
      await tester.scrollUntilVisible(signOutFinder, 150);
      await tester.pumpAndSettle();
      await tester.tap(signOutFinder);
      await tester.pumpAndSettle();
      expect(authRepo.signOutCalled, isTrue);
      expect(find.text('Sign In'), findsOneWidget);
    },
  );
}
