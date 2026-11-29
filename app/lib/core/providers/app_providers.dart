import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart' as sb;

import '../../features/auth/auth_repository.dart';
import '../../features/auth/supabase_auth_repository.dart';
import '../config/app_env.dart';
import '../models/entitlement_dto.dart';
import '../models/remote_config_dto.dart';
import '../models/user_preferences.dart';
import '../network/api_client.dart';
import '../storage/key_value_store.dart';
import '../storage/offline_cache_repository.dart';

final appEnvProvider = Provider<AppEnv>((ref) => AppEnv.load());

final keyValueStoreProvider = Provider<KeyValueStore>(
  (ref) => SharedPreferencesKeyValueStore(),
);

final secureTokenStoreProvider = Provider<SecureTokenStore>(
  (ref) => const FlutterSecureTokenStore(),
);

final offlineCacheRepositoryProvider = Provider<OfflineCacheRepository>((ref) {
  return OfflineCacheRepository(
    keyValueStore: ref.watch(keyValueStoreProvider),
    secureTokenStore: ref.watch(secureTokenStoreProvider),
  );
});

final authRepositoryProvider = Provider<AuthRepository>((ref) {
  final env = ref.watch(appEnvProvider);
  if (!env.hasSupabaseConfig) {
    return UnconfiguredAuthRepository();
  }
  return SupabaseAuthRepository(
    client: sb.Supabase.instance.client,
    googleWebClientId: env.googleWebClientId,
    googleIosClientId: env.googleIosClientId,
  );
});

final apiClientProvider = Provider<ClipForgeApiClient>((ref) {
  final env = ref.watch(appEnvProvider);
  final authRepo = ref.watch(authRepositoryProvider);
  final cache = ref.watch(offlineCacheRepositoryProvider);
  return ClipForgeApiClient(
    dio: ClipForgeApiClient.createDefaultDio(env.apiBaseUrl),
    readAccessToken: authRepo.getAccessToken,
    cache: cache,
  );
});

/// Reactive authentication state backed by [AuthRepository].
final authUserProvider = StreamProvider<AuthUser?>((ref) {
  final repo = ref.watch(authRepositoryProvider);
  return Stream<AuthUser?>.multi((controller) {
    controller.add(repo.currentUser);
    final sub = repo.authStateChanges.listen(
      controller.add,
      onError: controller.addError,
    );
    controller.onCancel = sub.cancel;
  });
});

class UserPreferencesNotifier extends AsyncNotifier<UserPreferences> {
  @override
  Future<UserPreferences> build() async {
    final user = await ref.watch(authUserProvider.future);
    if (user == null) {
      return const UserPreferences();
    }
    return ref.read(offlineCacheRepositoryProvider).loadPreferences(user.id);
  }

  Future<void> confirmRights() async {
    final user = ref.read(authRepositoryProvider).currentUser;
    if (user == null) {
      return;
    }
    final current = state.value ?? const UserPreferences();
    final updated = current.copyWith(
      rightsConfirmed: true,
      rightsConfirmedAt: DateTime.now().toUtc(),
    );
    state = AsyncData(updated);
    await ref
        .read(offlineCacheRepositoryProvider)
        .savePreferences(user.id, updated);
  }

  Future<void> setCreativeCommonsOnlyDefault(bool value) async {
    final user = ref.read(authRepositoryProvider).currentUser;
    if (user == null) {
      return;
    }
    final current = state.value ?? const UserPreferences();
    final updated = current.copyWith(creativeCommonsOnlyDefault: value);
    state = AsyncData(updated);
    await ref
        .read(offlineCacheRepositoryProvider)
        .savePreferences(user.id, updated);
  }

  Future<void> setSelectedSlmModelId(String modelId) async {
    final user = ref.read(authRepositoryProvider).currentUser;
    if (user == null) {
      return;
    }
    final current = state.value ?? const UserPreferences();
    final updated = current.copyWith(selectedSlmModelId: modelId);
    state = AsyncData(updated);
    await ref
        .read(offlineCacheRepositoryProvider)
        .savePreferences(user.id, updated);
  }

  Future<void> updateStudioDefaults({
    String? selectedSlmModelId,
    String? defaultHighlightMode,
    int? defaultClipLengthSeconds,
    bool updateClipLength = false,
    bool? defaultCaptionsEnabled,
    String? defaultCaptionStyle,
    String? defaultCaptionColor,
    String? defaultCaptionBg,
  }) async {
    final user = ref.read(authRepositoryProvider).currentUser;
    final current = state.value ?? const UserPreferences();
    final updated = current.copyWith(
      selectedSlmModelId: selectedSlmModelId ?? current.selectedSlmModelId,
      defaultHighlightMode:
          defaultHighlightMode ?? current.defaultHighlightMode,
      defaultClipLengthSeconds: updateClipLength
          ? defaultClipLengthSeconds
          : current.defaultClipLengthSeconds,
      defaultCaptionsEnabled:
          defaultCaptionsEnabled ?? current.defaultCaptionsEnabled,
      defaultCaptionStyle: defaultCaptionStyle ?? current.defaultCaptionStyle,
      defaultCaptionColor: defaultCaptionColor ?? current.defaultCaptionColor,
      defaultCaptionBg: defaultCaptionBg ?? current.defaultCaptionBg,
    );
    state = AsyncData(updated);
    if (user != null) {
      await ref
          .read(offlineCacheRepositoryProvider)
          .savePreferences(user.id, updated);
    }
  }

  Future<void> setThemeMode(String mode) async {
    final user = ref.read(authRepositoryProvider).currentUser;
    final current = state.value ?? const UserPreferences();
    final updated = current.copyWith(themeMode: mode);
    state = AsyncData(updated);
    if (user != null) {
      await ref
          .read(offlineCacheRepositoryProvider)
          .savePreferences(user.id, updated);
    }
  }
}

final userPreferencesProvider =
    AsyncNotifierProvider<UserPreferencesNotifier, UserPreferences>(
      UserPreferencesNotifier.new,
    );

class RemoteConfigNotifier
    extends AsyncNotifier<CachedResult<RemoteConfigDto>?> {
  @override
  Future<CachedResult<RemoteConfigDto>?> build() async {
    final user = await ref.watch(authUserProvider.future);
    if (user == null) {
      return null;
    }
    return ref.read(apiClientProvider).getConfig();
  }

  Future<void> refresh() async {
    state = const AsyncLoading();
    state = await AsyncValue.guard(
      () => ref.read(apiClientProvider).getConfig(),
    );
  }
}

final remoteConfigProvider =
    AsyncNotifierProvider<RemoteConfigNotifier, CachedResult<RemoteConfigDto>?>(
      RemoteConfigNotifier.new,
    );

class EntitlementNotifier extends AsyncNotifier<CachedResult<EntitlementDto>?> {
  @override
  Future<CachedResult<EntitlementDto>?> build() async {
    final user = await ref.watch(authUserProvider.future);
    if (user == null) {
      return null;
    }
    return ref.read(apiClientProvider).getEntitlement(user.id);
  }

  Future<void> refresh() async {
    final user = ref.read(authRepositoryProvider).currentUser;
    if (user == null) {
      return;
    }
    state = const AsyncLoading();
    state = await AsyncValue.guard(
      () => ref.read(apiClientProvider).getEntitlement(user.id),
    );
  }
}

final entitlementProvider =
    AsyncNotifierProvider<EntitlementNotifier, CachedResult<EntitlementDto>?>(
      EntitlementNotifier.new,
    );

class QuotaSummary {
  const QuotaSummary({required this.remaining, required this.dailyLimit});

  final int remaining;
  final int dailyLimit;
}

class RemainingQuotaNotifier extends AsyncNotifier<QuotaSummary?> {
  @override
  Future<QuotaSummary?> build() async {
    final user = await ref.watch(authUserProvider.future);
    if (user == null) {
      return null;
    }
    final status = await ref.read(apiClientProvider).getQuotaStatus();
    if (status != null) {
      return QuotaSummary(
        remaining: status.remaining,
        dailyLimit: status.dailyLimit,
      );
    }
    final ent = ref.watch(entitlementProvider).value?.data;
    if (ent != null) {
      return QuotaSummary(
        remaining: ent.limits.dailyRenderLimit,
        dailyLimit: ent.limits.dailyRenderLimit,
      );
    }
    return null;
  }

  void setRemaining(int remaining, {int? dailyLimit}) {
    final currentLimit =
        dailyLimit ??
        state.value?.dailyLimit ??
        ref.read(entitlementProvider).value?.data.limits.dailyRenderLimit ??
        remaining;
    state = AsyncData(
      QuotaSummary(remaining: remaining, dailyLimit: currentLimit),
    );
  }

  Future<void> refresh() async {
    final user = ref.read(authRepositoryProvider).currentUser;
    if (user == null) {
      state = const AsyncData(null);
      return;
    }
    final status = await ref.read(apiClientProvider).getQuotaStatus();
    if (status != null) {
      state = AsyncData(
        QuotaSummary(
          remaining: status.remaining,
          dailyLimit: status.dailyLimit,
        ),
      );
    }
  }
}

final remainingQuotaProvider =
    AsyncNotifierProvider<RemainingQuotaNotifier, QuotaSummary?>(
      RemainingQuotaNotifier.new,
    );
