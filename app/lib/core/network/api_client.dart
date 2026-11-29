import 'package:dio/dio.dart';

import '../logging/app_logger.dart';
import '../models/entitlement_dto.dart';
import '../models/quota_dto.dart';
import '../models/remote_config_dto.dart';
import '../storage/offline_cache_repository.dart';

typedef AccessTokenReader = Future<String?> Function();
typedef Clock = DateTime Function();

/// Result wrapper indicating whether data came from live backend or offline cache.
class CachedResult<T> {
  const CachedResult({
    required this.data,
    required this.fromCache,
    required this.isStale,
  });

  final T data;
  final bool fromCache;
  final bool isStale;
}

class ApiClientException implements Exception {
  const ApiClientException(this.message, {this.statusCode});

  final String message;
  final int? statusCode;

  @override
  String toString() => 'ApiClientException($statusCode): $message';
}

class QuotaExceededException extends ApiClientException {
  const QuotaExceededException(super.message) : super(statusCode: 429);
}

/// HTTP client for ClipForge /v1 endpoints with automatic JWT attachment and offline fallback.
class ClipForgeApiClient {
  ClipForgeApiClient({
    required Dio dio,
    required AccessTokenReader readAccessToken,
    required OfflineCacheRepository cache,
    Clock? clock,
  }) : _dio = dio,
       _cache = cache,
       _clock = clock ?? DateTime.now {
    _dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) async {
          final token = await readAccessToken();
          if (token != null && token.isNotEmpty) {
            options.headers['Authorization'] = 'Bearer $token';
          }
          handler.next(options);
        },
      ),
    );
  }

  final Dio _dio;
  final OfflineCacheRepository _cache;
  final Clock _clock;

  static Dio createDefaultDio(String baseUrl) {
    return Dio(
      BaseOptions(
        baseUrl: baseUrl,
        connectTimeout: const Duration(seconds: 8),
        receiveTimeout: const Duration(seconds: 12),
        headers: const {'Accept': 'application/json'},
      ),
    );
  }

  Future<CachedResult<RemoteConfigDto>> getConfig() async {
    try {
      final response = await _dio.get<Map<String, dynamic>>('/v1/config');
      final payload = response.data;
      if (payload == null) {
        throw const ApiClientException('Empty response from /v1/config');
      }
      final config = RemoteConfigDto.fromJson(payload);
      await _cache.saveConfig(config);
      return CachedResult(data: config, fromCache: false, isStale: false);
    } on DioException catch (e) {
      if (_isOfflineOrTimeout(e)) {
        final cached = await _cache.loadConfig();
        if (cached != null) {
          AppLogger.warn(
            'ApiClient',
            'Offline /v1/config; serving cached config.',
          );
          return CachedResult(data: cached, fromCache: true, isStale: false);
        }
      }
      throw _mapDioError(e, '/v1/config');
    }
  }

  Future<CachedResult<EntitlementDto>> getEntitlement(String userId) async {
    try {
      final response = await _dio.get<Map<String, dynamic>>('/v1/entitlement');
      final payload = response.data;
      if (payload == null) {
        throw const ApiClientException('Empty response from /v1/entitlement');
      }
      final entitlement = EntitlementDto.fromJson(payload);
      await _cache.saveEntitlement(entitlement);
      return CachedResult(data: entitlement, fromCache: false, isStale: false);
    } on DioException catch (e) {
      if (_isOfflineOrTimeout(e)) {
        final cached = await _cache.loadEntitlement(userId);
        if (cached != null) {
          final valid = cached.isTokenValidAt(_clock().toUtc());
          AppLogger.warn(
            'ApiClient',
            'Offline /v1/entitlement; serving cached entitlement (stale=${!valid}).',
          );
          return CachedResult(data: cached, fromCache: true, isStale: !valid);
        }
      }
      throw _mapDioError(e, '/v1/entitlement');
    }
  }

  Future<QuotaStatusDto?> getQuotaStatus() async {
    try {
      final response = await _dio.get<Map<String, dynamic>>('/v1/quota/status');
      final payload = response.data;
      if (payload == null) {
        return null;
      }
      return QuotaStatusDto.fromJson(payload);
    } on DioException catch (e) {
      if (_isOfflineOrTimeout(e) || e.response?.statusCode == 404) {
        return null;
      }
      AppLogger.warn(
        'ApiClient',
        'Quota status check failed (${e.response?.statusCode ?? e.type.name})',
      );
      return null;
    } catch (_) {
      return null;
    }
  }

  Future<QuotaReserveDto> reserveQuota({
    required String idempotencyKey,
    int clipCount = 1,
  }) async {
    try {
      final response = await _dio.post<Map<String, dynamic>>(
        '/v1/quota/reserve',
        data: {'idempotency_key': idempotencyKey, 'clip_count': clipCount},
      );
      final payload = response.data;
      if (payload == null) {
        throw const ApiClientException('Empty response from /v1/quota/reserve');
      }
      final dto = QuotaReserveDto.fromJson(payload);
      AppLogger.info(
        'ApiClient',
        'Reserved quota reservation=${dto.reservationId} remaining=${dto.remaining}',
      );
      return dto;
    } on DioException catch (e) {
      if (e.response?.statusCode == 429) {
        AppLogger.warn('ApiClient', 'Daily render quota exceeded (429).');
        throw const QuotaExceededException(
          'Daily render limit reached. Upgrade to Pro for higher daily limits and 1080p.',
        );
      }
      throw _mapDioError(e, '/v1/quota/reserve');
    }
  }

  Future<QuotaCommitDto> commitQuota(String reservationId) async {
    try {
      final response = await _dio.post<Map<String, dynamic>>(
        '/v1/quota/commit',
        data: {'reservation_id': reservationId},
      );
      final payload = response.data;
      if (payload == null) {
        throw const ApiClientException('Empty response from /v1/quota/commit');
      }
      final dto = QuotaCommitDto.fromJson(payload);
      AppLogger.info(
        'ApiClient',
        'Committed quota reservation=$reservationId remaining=${dto.remaining}',
      );
      return dto;
    } on DioException catch (e) {
      throw _mapDioError(e, '/v1/quota/commit');
    }
  }

  Future<QuotaReleaseDto> releaseQuota(String reservationId) async {
    try {
      final response = await _dio.post<Map<String, dynamic>>(
        '/v1/quota/release',
        data: {'reservation_id': reservationId},
      );
      final payload = response.data;
      if (payload == null) {
        throw const ApiClientException('Empty response from /v1/quota/release');
      }
      final dto = QuotaReleaseDto.fromJson(payload);
      AppLogger.info(
        'ApiClient',
        'Released quota reservation=$reservationId remaining=${dto.remaining}',
      );
      return dto;
    } on DioException catch (e) {
      throw _mapDioError(e, '/v1/quota/release');
    }
  }

  bool _isOfflineOrTimeout(DioException e) {
    return e.type == DioExceptionType.connectionError ||
        e.type == DioExceptionType.connectionTimeout ||
        e.type == DioExceptionType.receiveTimeout ||
        e.type == DioExceptionType.sendTimeout;
  }

  ApiClientException _mapDioError(DioException e, String path) {
    final code = e.response?.statusCode;
    final detail = e.response?.data is Map<String, dynamic>
        ? (e.response!.data as Map<String, dynamic>)['detail']?.toString()
        : null;
    AppLogger.error(
      'ApiClient',
      'HTTP error on $path status=$code type=${e.type.name}',
      detail ?? e.message,
    );
    if (detail != null && detail.isNotEmpty) {
      return ApiClientException(detail, statusCode: code);
    }
    if (code != null && code >= 500) {
      return ApiClientException(
        'Server error ($code) while calling $path. Check backend logs and database migration.',
        statusCode: code,
      );
    }
    return ApiClientException(
      'Request to $path failed (${code ?? e.type.name}).',
      statusCode: code,
    );
  }
}
