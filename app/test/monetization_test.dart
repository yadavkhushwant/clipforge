import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:clipforge/core/interfaces/video_renderer.dart';
import 'package:clipforge/core/interfaces/youtube_source.dart';
import 'package:clipforge/core/models/entitlement_dto.dart';
import 'package:clipforge/core/models/quota_dto.dart';
import 'package:clipforge/core/models/remote_config_dto.dart';
import 'package:clipforge/core/models/user_preferences.dart';
import 'package:clipforge/core/network/api_client.dart';
import 'package:clipforge/core/providers/app_providers.dart';
import 'package:clipforge/core/storage/offline_cache_repository.dart';
import 'package:clipforge/features/auth/auth_repository.dart';
import 'package:clipforge/features/ingest/ingest_controller.dart';
import 'package:clipforge/features/paywall/paywall_controller.dart';
import 'package:clipforge/features/paywall/paywall_screen.dart';
import 'package:clipforge/features/paywall/subscription_repository.dart';
import 'package:clipforge/features/render/trim_render_controller.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fakes.dart';

class _MockAdapter implements HttpClientAdapter {
  _MockAdapter(this.handler);
  final Future<ResponseBody> Function(RequestOptions options) handler;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) => handler(options);

  @override
  void close({bool force = false}) {}
}

class FakeSubscriptionRepository implements SubscriptionRepository {
  List<SubscriptionPackage> offerings = const [
    SubscriptionPackage(
      id: r'$rc_monthly',
      title: 'ClipForge Pro Monthly',
      description: '50 reels/day, 1080p, Mode B GGUF',
      priceString: r'$9.99/mo',
    ),
  ];

  bool purchaseResult = true;
  bool restoreResult = true;
  String? syncedUserId;
  int purchaseCalls = 0;
  int restoreCalls = 0;

  @override
  Future<void> syncUser(String appUserId) async {
    syncedUserId = appUserId;
  }

  @override
  Future<List<SubscriptionPackage>> fetchOfferings() async => offerings;

  @override
  Future<bool> purchasePackage(SubscriptionPackage pkg) async {
    purchaseCalls += 1;
    return purchaseResult;
  }

  @override
  Future<bool> restorePurchases() async {
    restoreCalls += 1;
    return restoreResult;
  }

  @override
  Future<bool> hasActivePro() async => purchaseResult;

  @override
  Future<void> logOut() async {}
}

class _CountingQuotaApiClient extends ClipForgeApiClient {
  _CountingQuotaApiClient({this.throwQuotaExceeded = false})
    : super(
        dio: Dio(),
        readAccessToken: () async => 'jwt',
        cache: OfflineCacheRepository(
          keyValueStore: InMemoryKeyValueStore(),
          secureTokenStore: InMemorySecureTokenStore(),
        ),
      );

  bool throwQuotaExceeded;
  int reserveCalls = 0;
  int commitCalls = 0;
  int releaseCalls = 0;
  int entitlementRefreshes = 0;

  @override
  Future<QuotaReserveDto> reserveQuota({
    required String idempotencyKey,
    int clipCount = 1,
  }) async {
    reserveCalls += 1;
    if (throwQuotaExceeded) {
      throw const QuotaExceededException('Daily render limit reached.');
    }
    return QuotaReserveDto(
      reservationId: 'res-99',
      status: 'reserved',
      dailyLimit: 3,
      usedCount: 1,
      reservedCount: 1,
      remaining: 1,
      expiresAt: DateTime.utc(2026, 11, 26),
    );
  }

  @override
  Future<QuotaCommitDto> commitQuota(String reservationId) async {
    commitCalls += 1;
    return QuotaCommitDto(
      reservationId: reservationId,
      status: 'committed',
      dailyLimit: 3,
      usedCount: 2,
      remaining: 1,
      committedAt: DateTime.utc(2026, 11, 25),
    );
  }

  @override
  Future<QuotaReleaseDto> releaseQuota(String reservationId) async {
    releaseCalls += 1;
    return QuotaReleaseDto(
      reservationId: reservationId,
      status: 'released',
      dailyLimit: 3,
      usedCount: 1,
      reservedCount: 0,
      remaining: 2,
    );
  }

  @override
  Future<CachedResult<EntitlementDto>> getEntitlement(String userId) async {
    entitlementRefreshes += 1;
    return CachedResult(
      data: EntitlementDto(
        userId: userId,
        tier: 'pro',
        status: 'active',
        limits: const TierLimitsDto(
          tier: 'pro',
          dailyRenderLimit: 50,
          maxResolution: 1080,
          slmUnlocked: true,
        ),
        entitlementToken: 'refreshed-tok',
        tokenExpiresAt: DateTime.utc(2026, 11, 26),
      ),
      fromCache: false,
      isStale: false,
    );
  }
}

class _StubCancelRenderer implements VideoRenderer {
  int renderCalls = 0;
  bool shouldFail = false;

  @override
  Stream<RenderProgress> renderClip(RenderClipRequest request) async* {
    renderCalls += 1;
    yield RenderProgress(
      fraction: 0.4,
      stage: RenderStage.rendering,
      outputPath: request.outputPath,
    );
    if (shouldFail) {
      throw const RenderFailure(
        userMessage: 'Render cancelled.',
        isCancelled: true,
      );
    }
    yield RenderProgress(
      fraction: 1.0,
      stage: RenderStage.completed,
      outputPath: request.outputPath,
      isComplete: true,
    );
  }

  @override
  Future<void> cancelActiveRender() async {}
}

class _StubUserPrefs extends UserPreferencesNotifier {
  @override
  Future<UserPreferences> build() async =>
      const UserPreferences(rightsConfirmed: true);
}

class _StubIngest extends IngestController {
  @override
  IngestState build() => const IngestState(
    selectedVideo: SourceVideoMetadata(
      videoId: 'vid-quota',
      title: 'Quota Video',
      channelName: 'ChannelX',
      duration: Duration(seconds: 40),
      license: VideoLicense.creativeCommons,
    ),
    downloadedFilePath: '/tmp/vid-quota.mp4',
    downloadStage: DownloadStage.completed,
  );
}

void main() {
  test(
    'ClipForgeApiClient reserveQuota handles 200 and 429, commitQuota handles 200',
    () async {
      final dio = Dio(BaseOptions(baseUrl: 'https://api.example.test'));
      var return429 = false;
      dio.httpClientAdapter = _MockAdapter((options) async {
        if (options.path == '/v1/quota/reserve') {
          if (return429) {
            return ResponseBody.fromString(
              jsonEncode({'detail': 'Daily render quota exceeded.'}),
              429,
              headers: {
                Headers.contentTypeHeader: ['application/json'],
              },
            );
          }
          return ResponseBody.fromString(
            jsonEncode({
              'reservation_id': 'res-123',
              'status': 'reserved',
              'daily_limit': 3,
              'used_count': 0,
              'reserved_count': 1,
              'remaining': 2,
              'expires_at': '2026-11-26T00:00:00Z',
            }),
            200,
            headers: {
              Headers.contentTypeHeader: ['application/json'],
            },
          );
        }

        return ResponseBody.fromString(
          jsonEncode({
            'reservation_id': 'res-123',
            'status': 'committed',
            'daily_limit': 3,
            'used_count': 1,
            'remaining': 2,
            'committed_at': '2026-11-25T10:00:00Z',
          }),
          200,
          headers: {
            Headers.contentTypeHeader: ['application/json'],
          },
        );
      });

      final client = ClipForgeApiClient(
        dio: dio,
        readAccessToken: () async => 'jwt',
        cache: OfflineCacheRepository(
          keyValueStore: InMemoryKeyValueStore(),
          secureTokenStore: InMemorySecureTokenStore(),
        ),
      );

      final reserved = await client.reserveQuota(idempotencyKey: 'job-1');
      expect(reserved.reservationId, 'res-123');
      expect(reserved.remaining, 2);

      final committed = await client.commitQuota('res-123');
      expect(committed.status, 'committed');
      expect(committed.usedCount, 1);

      return429 = true;
      expect(
        () => client.reserveQuota(idempotencyKey: 'job-4'),
        throwsA(isA<QuotaExceededException>()),
      );
    },
  );

  test(
    'TrimRenderController blocks render on 429 and skips commit on cancel/fail',
    () async {
      final api = _CountingQuotaApiClient(throwQuotaExceeded: true);
      final renderer = _StubCancelRenderer();
      final container = ProviderContainer(
        overrides: [
          apiClientProvider.overrideWithValue(api),
          videoRendererProvider.overrideWithValue(renderer),
          ingestDirectoryResolverProvider.overrideWithValue(() async => '/tmp'),
          userPreferencesProvider.overrideWith(_StubUserPrefs.new),
          ingestControllerProvider.overrideWith(_StubIngest.new),
          entitlementProvider.overrideWithBuild((_, _) async => null),
        ],
      );
      addTearDown(container.dispose);

      final controller = container.read(trimRenderControllerProvider.notifier);

      // 1. 429 blocks render before VideoRenderer is invoked
      await controller.startRender();
      var state = container.read(trimRenderControllerProvider);
      expect(state.quotaExceeded, isTrue);
      expect(renderer.renderCalls, 0);
      expect(api.commitCalls, 0);

      // 2. Allowed reserve + cancelled render -> reserve called, commit NOT called, release IS called
      api.throwQuotaExceeded = false;
      renderer.shouldFail = true;
      await controller.startRender();
      await Future<void>.delayed(const Duration(milliseconds: 20));
      state = container.read(trimRenderControllerProvider);
      expect(api.reserveCalls, 2);
      expect(renderer.renderCalls, 1);
      expect(api.commitCalls, 0);
      expect(api.releaseCalls, 1);
      expect(state.remainingQuota, 2);
      expect(state.status, TrimRenderStatus.cancelled);

      // 3. Allowed reserve + complete render -> commit IS called
      renderer.shouldFail = false;
      await controller.startRender();
      await Future<void>.delayed(const Duration(milliseconds: 20));
      state = container.read(trimRenderControllerProvider);
      expect(api.commitCalls, 1);
      expect(state.status, TrimRenderStatus.completed);
      expect(state.remainingQuota, 1);
    },
  );

  testWidgets(
    'PaywallScreen displays config limits, purchases Pro, and refreshes entitlement',
    (tester) async {
      final subRepo = FakeSubscriptionRepository();
      final api = _CountingQuotaApiClient();
      const user = AuthUser(id: 'user-paywall', email: 'creator@example.com');
      final authRepo = FakeAuthRepository(
        initialUser: user,
        accessToken: 'jwt',
      );
      addTearDown(authRepo.dispose);

      const config = RemoteConfigDto(
        tiers: {
          'free': TierLimitsDto(
            tier: 'free',
            dailyRenderLimit: 3,
            maxResolution: 720,
            slmUnlocked: false,
          ),
          'pro': TierLimitsDto(
            tier: 'pro',
            dailyRenderLimit: 50,
            maxResolution: 1080,
            slmUnlocked: true,
          ),
        },
        slmModel: SlmModelConfigDto(
          version: 'v1',
          url: 'https://example.com/model.gguf',
          sha256: 'abc',
          sizeBytes: 100,
          minRamMb: 4096,
        ),
        quotaReservationTtlSeconds: 900,
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authRepositoryProvider.overrideWithValue(authRepo),
            apiClientProvider.overrideWithValue(api),
            subscriptionRepositoryProvider.overrideWithValue(subRepo),
            remoteConfigProvider.overrideWithBuild(
              (_, _) async => const CachedResult(
                data: config,
                fromCache: false,
                isStale: false,
              ),
            ),
            entitlementProvider.overrideWithBuild(
              (_, _) async => CachedResult(
                data: EntitlementDto(
                  userId: user.id,
                  tier: 'free',
                  status: 'active',
                  limits: config.tiers['free']!,
                  entitlementToken: 'free-tok',
                  tokenExpiresAt: DateTime.utc(2026, 11, 26),
                ),
                fromCache: false,
                isStale: false,
              ),
            ),
          ],
          child: const MaterialApp(home: PaywallScreen()),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Free: 3/day'), findsOneWidget);
      expect(find.text('Pro: 50/day'), findsOneWidget);
      final planFinder = find.text('ClipForge Pro Monthly');
      await tester.scrollUntilVisible(planFinder, 120);
      await tester.pumpAndSettle();
      expect(planFinder, findsOneWidget);
      expect(subRepo.syncedUserId, 'user-paywall');

      final continueBtn = find.text('Continue with Pro');
      await tester.scrollUntilVisible(continueBtn, 120);
      await tester.pumpAndSettle();
      await tester.tap(continueBtn);
      await tester.pumpAndSettle();

      expect(subRepo.purchaseCalls, 1);
      expect(api.entitlementRefreshes, greaterThanOrEqualTo(1));
      expect(
        find.text('Pro unlocked! Synced with your account.'),
        findsOneWidget,
      );

      final restoreBtn = find.text('Restore Purchases');
      await tester.scrollUntilVisible(restoreBtn, 100);
      await tester.pumpAndSettle();
      await tester.tap(restoreBtn);
      await tester.pumpAndSettle();
      expect(subRepo.restoreCalls, 1);
    },
  );
}
