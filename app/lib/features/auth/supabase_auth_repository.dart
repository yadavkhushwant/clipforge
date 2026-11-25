import 'package:google_sign_in/google_sign_in.dart';
import 'package:supabase_flutter/supabase_flutter.dart' as sb;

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

  @override
  AuthUser? get currentUser => _mapUser(_client.auth.currentUser);

  @override
  Stream<AuthUser?> get authStateChanges =>
      _client.auth.onAuthStateChange.map((event) => _mapUser(event.session?.user));

  @override
  Future<String?> getAccessToken() async =>
      _client.auth.currentSession?.accessToken;

  @override
  Future<AuthUser> signInWithEmail({
    required String email,
    required String password,
  }) async {
    try {
      final response = await _client.auth.signInWithPassword(
        email: email.trim(),
        password: password,
      );
      final user = _mapUser(response.user);
      if (user == null) {
        throw const AuthFailure('Sign-in did not return an active user.');
      }
      return user;
    } on sb.AuthException catch (e) {
      throw AuthFailure(e.message);
    }
  }

  @override
  Future<AuthUser> signUpWithEmail({
    required String email,
    required String password,
  }) async {
    try {
      final response = await _client.auth.signUp(
        email: email.trim(),
        password: password,
      );
      final user = _mapUser(response.user);
      if (user == null) {
        throw const AuthFailure(
          'Account created. Check your email to confirm before signing in.',
        );
      }
      if (response.session == null) {
        throw const AuthFailure(
          'Confirmation email sent. Please verify your email and sign in.',
        );
      }
      return user;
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
      final idToken = account.authentication.idToken;
      if (idToken == null || idToken.isEmpty) {
        throw const AuthFailure('Google Sign-In did not return an ID token.');
      }

      final authz = await account.authorizationClient.authorizationForScopes(
        const ['email', 'profile'],
      );

      final response = await _client.auth.signInWithIdToken(
        provider: sb.OAuthProvider.google,
        idToken: idToken,
        accessToken: authz?.accessToken,
      );
      final user = _mapUser(response.user);
      if (user == null) {
        throw const AuthFailure('Supabase Google sign-in failed.');
      }
      return user;
    } on GoogleSignInException catch (e) {
      if (e.code == GoogleSignInExceptionCode.canceled) {
        throw const AuthFailure('Google Sign-In was canceled.');
      }
      throw AuthFailure(e.description ?? 'Google Sign-In failed (${e.code.name}).');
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
    return AuthUser(id: user.id, email: user.email);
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
  Future<AuthUser> signInWithGoogle() async {
    throw const AuthFailure(
      'Supabase & Google Sign-In are not configured in environment variables.',
    );
  }

  @override
  Future<void> signOut() async {}
}
