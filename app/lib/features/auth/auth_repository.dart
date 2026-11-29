/// Minimal authenticated user identity independent of auth provider SDK.
class AuthUser {
  const AuthUser({
    required this.id,
    this.email,
    this.displayName,
    this.photoUrl,
  });

  final String id;
  final String? email;
  final String? displayName;
  final String? photoUrl;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is AuthUser &&
          other.id == id &&
          other.email == email &&
          other.displayName == displayName &&
          other.photoUrl == photoUrl;

  @override
  int get hashCode => Object.hash(id, email, displayName, photoUrl);
}

class AuthFailure implements Exception {
  const AuthFailure(this.message);

  final String message;

  @override
  String toString() => message;
}

class EmailVerificationRequired extends AuthFailure {
  const EmailVerificationRequired({
    required this.email,
    required String message,
  }) : super(message);

  final String email;
}

/// Abstract authentication repository so Supabase/Google can be swapped or mocked.
abstract class AuthRepository {
  AuthUser? get currentUser;

  Stream<AuthUser?> get authStateChanges;

  Future<String?> getAccessToken();

  Future<AuthUser> signInWithEmail({
    required String email,
    required String password,
  });

  Future<AuthUser> signUpWithEmail({
    required String email,
    required String password,
  });

  Future<AuthUser> verifyEmailOtp({
    required String email,
    required String token,
  });

  Future<void> resendSignupOtp({required String email});

  Future<AuthUser> signInWithGoogle();

  Future<void> signOut();
}
