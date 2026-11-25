import 'dart:convert';

import '../models/entitlement_dto.dart';
import '../models/remote_config_dto.dart';
import '../models/user_preferences.dart';
import 'key_value_store.dart';

/// Persists remote config, signed entitlement token, and per-user preferences offline.
class OfflineCacheRepository {
  OfflineCacheRepository({
    required KeyValueStore keyValueStore,
    required SecureTokenStore secureTokenStore,
  }) : _kv = keyValueStore,
       _secure = secureTokenStore;

  static const _configKey = 'clipforge.remote_config.v1';
  static const _entitlementPrefix = 'clipforge.entitlement.v1.';
  static const _prefsPrefix = 'clipforge.prefs.v1.';

  final KeyValueStore _kv;
  final SecureTokenStore _secure;

  Future<void> saveConfig(RemoteConfigDto config) async {
    await _kv.setString(_configKey, jsonEncode(config.toJson()));
  }

  Future<RemoteConfigDto?> loadConfig() async {
    final raw = await _kv.getString(_configKey);
    if (raw == null || raw.isEmpty) {
      return null;
    }
    try {
      return RemoteConfigDto.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } catch (_) {
      return null;
    }
  }

  Future<void> saveEntitlement(EntitlementDto entitlement) async {
    await _secure.write(
      '$_entitlementPrefix${entitlement.userId}',
      jsonEncode(entitlement.toJson()),
    );
  }

  Future<EntitlementDto?> loadEntitlement(String userId) async {
    final raw = await _secure.read('$_entitlementPrefix$userId');
    if (raw == null || raw.isEmpty) {
      return null;
    }
    try {
      return EntitlementDto.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } catch (_) {
      return null;
    }
  }

  Future<void> clearEntitlement(String userId) async {
    await _secure.delete('$_entitlementPrefix$userId');
  }

  Future<void> savePreferences(String userId, UserPreferences prefs) async {
    await _kv.setString('$_prefsPrefix$userId', jsonEncode(prefs.toJson()));
  }

  Future<UserPreferences> loadPreferences(String userId) async {
    final raw = await _kv.getString('$_prefsPrefix$userId');
    if (raw == null || raw.isEmpty) {
      return const UserPreferences();
    }
    try {
      return UserPreferences.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } catch (_) {
      return const UserPreferences();
    }
  }
}
