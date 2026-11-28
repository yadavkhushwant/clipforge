/// Minimal authenticated user identity independent of auth provider SDK.
class AuthUser {
  const AuthUser({
    required this.id,
    this.email,
  });

  final String id;
  final String? email;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is AuthUser && other.id == id && other.email == email;

  @override
  int get hashCode => Object.hash(id, email);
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
