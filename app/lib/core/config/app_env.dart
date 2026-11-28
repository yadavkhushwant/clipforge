import 'package:flutter/foundation.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';

/// Application runtime environment values loaded from --dart-define or optional .env.
class AppEnv {
  const AppEnv({
    required this.apiBaseUrl,
    required this.supabaseUrl,
    required this.supabaseAnonKey,
    required this.googleWebClientId,
    required this.googleIosClientId,
    this.revenueCatAndroidApiKey = '',
    this.revenueCatIosApiKey = '',
  });

  final String apiBaseUrl;
  final String supabaseUrl;
  final String supabaseAnonKey;
  final String googleWebClientId;
  final String googleIosClientId;
  final String revenueCatAndroidApiKey;
  final String revenueCatIosApiKey;

  bool get hasSupabaseConfig =>
      supabaseUrl.isNotEmpty &&
      supabaseAnonKey.isNotEmpty &&
      !supabaseUrl.contains('your-project-ref') &&
      !supabaseAnonKey.contains('placeholder');

  String revenueCatKeyForPlatform(TargetPlatform platform) {
    if (platform == TargetPlatform.iOS || platform == TargetPlatform.macOS) {
      return revenueCatIosApiKey;
    }
    return revenueCatAndroidApiKey;
  }

  bool hasRevenueCatConfig(TargetPlatform platform) {
    final key = revenueCatKeyForPlatform(platform);
    return key.isNotEmpty && !key.contains('placeholder');
  }

  static String _read(String key, String compileTimeValue, String fallback) {
    var raw = compileTimeValue.isNotEmpty
        ? compileTimeValue
        : (dotenv.isInitialized ? (dotenv.maybeGet(key) ?? '') : '');
    raw = raw.trim();
    if (raw.length >= 2 &&
        ((raw.startsWith('"') && raw.endsWith('"')) ||
            (raw.startsWith("'") && raw.endsWith("'")))) {
      raw = raw.substring(1, raw.length - 1).trim();
    }
    return raw.isNotEmpty ? raw : fallback;
  }

  static AppEnv load() {
    return AppEnv(
      apiBaseUrl: _read(
        'API_BASE_URL',
        const String.fromEnvironment('API_BASE_URL'),
        'http://10.0.2.2:8000',
      ),
      supabaseUrl: _read(
        'SUPABASE_URL',
        const String.fromEnvironment('SUPABASE_URL'),
        '',
      ),
      supabaseAnonKey: _read(
        'SUPABASE_ANON_KEY',
        const String.fromEnvironment('SUPABASE_ANON_KEY'),
        '',
      ),
      googleWebClientId: _read(
        'GOOGLE_WEB_CLIENT_ID',
        const String.fromEnvironment('GOOGLE_WEB_CLIENT_ID'),
        '',
      ),
      googleIosClientId: _read(
        'GOOGLE_IOS_CLIENT_ID',
        const String.fromEnvironment('GOOGLE_IOS_CLIENT_ID'),
        '',
      ),
      revenueCatAndroidApiKey: _read(
        'REVENUECAT_ANDROID_API_KEY',
        const String.fromEnvironment('REVENUECAT_ANDROID_API_KEY'),
        '',
      ),
      revenueCatIosApiKey: _read(
        'REVENUECAT_IOS_API_KEY',
        const String.fromEnvironment('REVENUECAT_IOS_API_KEY'),
        '',
      ),
    );
  }
}
