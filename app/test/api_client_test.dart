import 'dart:convert';
import 'dart:typed_data';

import 'package:clipforge/core/network/api_client.dart';
import 'package:clipforge/core/storage/offline_cache_repository.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fakes.dart';

typedef AdapterHandler = Future<ResponseBody> Function(RequestOptions options);

class StubHttpClientAdapter implements HttpClientAdapter {
  StubHttpClientAdapter(this.handler);

  AdapterHandler handler;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) => handler(options);

  @override
  void close({bool force = false}) {}
}

void main() {
  test(
    'attaches JWT header and falls back to offline cache with TTL check',
    () async {
      final cache = OfflineCacheRepository(
        keyValueStore: InMemoryKeyValueStore(),
        secureTokenStore: InMemorySecureTokenStore(),
      );

      var now = DateTime.utc(2026, 11, 25, 10, 0, 0);
      String? capturedAuthHeader;

      final dio = Dio(BaseOptions(baseUrl: 'https://api.example.test'));
      final adapter = StubHttpClientAdapter((options) async {
        capturedAuthHeader = options.headers['Authorization'] as String?;
        if (options.path == '/v1/config') {
          return ResponseBody.fromString(
            jsonEncode({
              'tiers': {
                'free': {
                  'tier': 'free',
                  'daily_render_limit': 3,
                  'max_resolution': 720,
                  'slm_unlocked': false,
                },
                'pro': {
                  'tier': 'pro',
                  'daily_render_limit': 50,
                  'max_resolution': 1080,
                  'slm_unlocked': true,
                },
              },
              'slm_model': {
                'version': 'v1',
                'url': 'https://example.com/model.gguf',
                'sha256': 'abc',
                'size_bytes': 100,
                'min_ram_mb': 4096,
              },
              'quota_reservation_ttl_seconds': 900,
            }),
            200,
            headers: {
              Headers.contentTypeHeader: ['application/json'],
            },
          );
        }

        return ResponseBody.fromString(
          jsonEncode({
            'user_id': 'user-1',
            'tier': 'pro',
            'status': 'active',
            'limits': {
              'tier': 'pro',
              'daily_render_limit': 50,
              'max_resolution': 1080,
              'slm_unlocked': true,
            },
            'expires_at': null,
            'entitlement_token': 'signed.jwt.token',
            'token_expires_at': now
                .add(const Duration(minutes: 15))
                .toIso8601String(),
          }),
          200,
          headers: {
            Headers.contentTypeHeader: ['application/json'],
          },
        );
      });
      dio.httpClientAdapter = adapter;

      final client = ClipForgeApiClient(
        dio: dio,
        readAccessToken: () async => 'supabase-jwt-123',
        cache: cache,
        clock: () => now,
      );

      final configLive = await client.getConfig();
      expect(capturedAuthHeader, 'Bearer supabase-jwt-123');
      expect(configLive.fromCache, isFalse);
      expect(configLive.data.tiers['free']?.dailyRenderLimit, 3);

      final entLive = await client.getEntitlement('user-1');
      expect(entLive.fromCache, isFalse);
      expect(entLive.data.tier, 'pro');
      expect(entLive.data.limits.maxResolution, 1080);

      // Simulate offline failure within token TTL -> cached, fresh
      adapter.handler = (options) async {
        throw DioException(
          requestOptions: options,
          type: DioExceptionType.connectionError,
          message: 'Offline',
        );
      };

      final configCached = await client.getConfig();
      expect(configCached.fromCache, isTrue);
      expect(configCached.data.tiers['pro']?.slmUnlocked, isTrue);

      final entCachedFresh = await client.getEntitlement('user-1');
      expect(entCachedFresh.fromCache, isTrue);
      expect(entCachedFresh.isStale, isFalse);

      // Advance clock past token_expires_at -> cached, stale
      now = now.add(const Duration(minutes: 20));
      final entCachedStale = await client.getEntitlement('user-1');
      expect(entCachedStale.fromCache, isTrue);
      expect(entCachedStale.isStale, isTrue);
    },
  );
}
