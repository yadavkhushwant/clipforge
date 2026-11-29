import 'package:google_sign_in/google_sign_in.dart';
import 'package:supabase_flutter/supabase_flutter.dart' as sb;

import '../../core/logging/app_logger.dart';
import 'auth_repository.dart';

class SupabaseAuthRepository implements AuthRepository {
  SupabaseAuthRepository({
    required sb.SupabaseClient client,
    String? googleWebClientId,
    String? googleIosClientId,
  }) : _client = client,
       _googleWebClientId = googleWebClientId,
       _googleIosClientId = googleIosClientId;

  final sb.SupabaseClient _client;
  final String? _googleWebClientId;
  final String? _googleIosClientId;
  bool _googleInitialized = false;
  String? _cachedGooglePhotoUrl;
  String? _cachedGoogleDisplayName;

  @override
  AuthUser? get currentUser => _mapUser(_client.auth.currentUser);

  @override
  Stream<AuthUser?> get authStateChanges => _client.auth.onAuthStateChange.map(
    (event) => _mapUser(event.session?.user),
  );

  @override
  Future<String?> getAccessToken() async =>
      _client.auth.currentSession?.accessToken;

  @override
  Future<AuthUser> signInWithEmail({
    required String email,
    required String password,
  }) async {
    final trimmedEmail = email.trim();
    try {
      final response = await _client.auth.signInWithPassword(
        email: trimmedEmail,
        password: password,
      );
      final user = _mapUser(response.user);
      if (user == null) {
        throw const AuthFailure('Sign-in did not return an active user.');
      }
      return user;
    } on sb.AuthException catch (e) {
      AppLogger.warn('Auth', 'Email sign-in failed', e.message);
      if (e.message.toLowerCase().contains('email not confirmed')) {
        throw EmailVerificationRequired(
          email: trimmedEmail,
          message:
              'Your email is not verified yet. Enter the OTP sent to $trimmedEmail or tap Resend Code.',
        );
      }
      throw AuthFailure(e.message);
    }
  }

  @override
  Future<AuthUser> signUpWithEmail({
    required String email,
    required String password,
  }) async {
    final trimmedEmail = email.trim();
    try {
      final response = await _client.auth.signUp(
        email: trimmedEmail,
        password: password,
      );
      final user = _mapUser(response.user);
      if (user == null || response.session == null) {
        throw EmailVerificationRequired(
          email: trimmedEmail,
          message: 'Enter the verification OTP sent to $trimmedEmail.',
        );
      }
      return user;
    } on sb.AuthException catch (e) {
      throw AuthFailure(e.message);
    }
  }

  @override
  Future<AuthUser> verifyEmailOtp({
    required String email,
    required String token,
  }) async {
    try {
      final response = await _client.auth.verifyOTP(
        email: email.trim(),
        token: token.trim(),
        type: sb.OtpType.signup,
      );
      final user = _mapUser(response.user);
      if (user == null) {
        throw const AuthFailure('OTP verification did not return a user.');
      }
      return user;
    } on sb.AuthException catch (e) {
      throw AuthFailure(e.message);
    }
  }

  @override
  Future<void> resendSignupOtp({required String email}) async {
    try {
      await _client.auth.resend(email: email.trim(), type: sb.OtpType.signup);
    } on sb.AuthException catch (e) {
      throw AuthFailure(e.message);
    }
  }

  @override
  Future<AuthUser> signInWithGoogle() async {
    try {
      if (!_googleInitialized) {
        await GoogleSignIn.instance.initialize(
          clientId: _nonEmpty(_googleIosClientId),
          serverClientId: _nonEmpty(_googleWebClientId),
        );
        _googleInitialized = true;
      }

      final account = await GoogleSignIn.instance.authenticate();
      _cachedGooglePhotoUrl = _nonEmpty(account.photoUrl);
      _cachedGoogleDisplayName = _nonEmpty(account.displayName);
      final idToken = account.authentication.idToken;
      if (idToken == null || idToken.isEmpty) {
        throw const AuthFailure('Google Sign-In did not return an ID token.');
      }

      final response = await _client.auth.signInWithIdToken(
        provider: sb.OAuthProvider.google,
        idToken: idToken,
      );
      final user = _mapUser(response.user);
      if (user == null) {
        throw const AuthFailure('Supabase Google sign-in failed.');
      }
      return user;
    } on GoogleSignInException catch (e) {
      AppLogger.warn(
        'Auth',
        'Google Sign-In exception code=${e.code.name}',
        e.description,
      );
      if (e.code == GoogleSignInExceptionCode.canceled) {
        final detail = e.description?.trim();
        throw AuthFailure(
          detail != null && detail.isNotEmpty
              ? 'Google Sign-In was canceled: $detail'
              : 'Google Sign-In was canceled.',
        );
      }
      throw AuthFailure(
        e.description ?? 'Google Sign-In failed (${e.code.name}).',
      );
    } on sb.AuthException catch (e) {
      throw AuthFailure(e.message);
    }
  }

  @override
  Future<void> signOut() async {
    if (_googleInitialized) {
      try {
        await GoogleSignIn.instance.signOut();
      } catch (_) {
        // Ignore if user signed in via email/password only.
      }
    }
    await _client.auth.signOut();
  }

  AuthUser? _mapUser(sb.User? user) {
    if (user == null) {
      return null;
    }
    final meta = user.userMetadata;
    final avatarRaw = (meta?['avatar_url'] ?? meta?['picture'])
        ?.toString()
        .trim();
    final nameRaw = (meta?['full_name'] ?? meta?['name'])?.toString().trim();
    return AuthUser(
      id: user.id,
      email: user.email,
      displayName: (nameRaw != null && nameRaw.isNotEmpty)
          ? nameRaw
          : _cachedGoogleDisplayName,
      photoUrl: (avatarRaw != null && avatarRaw.isNotEmpty)
          ? avatarRaw
          : _cachedGooglePhotoUrl,
    );
  }

  String? _nonEmpty(String? value) =>
      value != null && value.isNotEmpty && !value.contains('placeholder')
      ? value
      : null;
}

/// Fallback repository when Supabase environment keys are not configured yet.
class UnconfiguredAuthRepository implements AuthRepository {
  @override
  AuthUser? get currentUser => null;

  @override
  Stream<AuthUser?> get authStateChanges => const Stream<AuthUser?>.empty();

  @override
  Future<String?> getAccessToken() async => null;

  @override
  Future<AuthUser> signInWithEmail({
    required String email,
    required String password,
  }) async {
    throw const AuthFailure(
      'Supabase is not configured. Copy app/.env.example to app/.env or pass --dart-define values.',
    );
  }

  @override
  Future<AuthUser> signUpWithEmail({
    required String email,
    required String password,
  }) async {
    throw const AuthFailure(
      'Supabase is not configured. Copy app/.env.example to app/.env or pass --dart-define values.',
    );
  }

  @override
  Future<AuthUser> verifyEmailOtp({
    required String email,
    required String token,
  }) async {
    throw const AuthFailure(
      'Supabase is not configured. Copy app/.env.example to app/.env or pass --dart-define values.',
    );
  }

  @override
  Future<void> resendSignupOtp({required String email}) async {
    throw const AuthFailure(
      'Supabase is not configured. Copy app/.env.example to app/.env or pass --dart-define values.',
    );
  }

  @override
  Future<AuthUser> signInWithGoogle() async {
    throw const AuthFailure(
      'Supabase & Google Sign-In are not configured in environment variables.',
    );
  }

  @override
  Future<void> signOut() async {}
}
