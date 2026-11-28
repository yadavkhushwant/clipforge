import 'dart:async';

import 'package:clipforge/core/storage/key_value_store.dart';
import 'package:clipforge/features/auth/auth_repository.dart';

class InMemoryKeyValueStore implements KeyValueStore {
  final Map<String, String> _data = {};

  @override
  Future<String?> getString(String key) async => _data[key];

  @override
  Future<void> setString(String key, String value) async {
    _data[key] = value;
  }

  @override
  Future<void> remove(String key) async {
    _data.remove(key);
  }
}

class InMemorySecureTokenStore implements SecureTokenStore {
  final Map<String, String> _data = {};

  @override
  Future<String?> read(String key) async => _data[key];

  @override
  Future<void> write(String key, String value) async {
    _data[key] = value;
  }

  @override
  Future<void> delete(String key) async {
    _data.remove(key);
  }
}

class FakeAuthRepository implements AuthRepository {
  FakeAuthRepository({
    AuthUser? initialUser,
    String? accessToken,
    this.requireOtpOnSignUp = false,
  }) : _user = initialUser,
       _accessToken = accessToken;

  AuthUser? _user;
  String? _accessToken;
  bool requireOtpOnSignUp;
  bool signOutCalled = false;
  int resendCalls = 0;
  final _controller = StreamController<AuthUser?>.broadcast();

  @override
  AuthUser? get currentUser => _user;

  @override
  Stream<AuthUser?> get authStateChanges => _controller.stream;

  @override
  Future<String?> getAccessToken() async => _accessToken;

  void emitUser(AuthUser? user, {String? token}) {
    _user = user;
    _accessToken = token;
    _controller.add(user);
  }

  @override
  Future<AuthUser> signInWithEmail({
    required String email,
    required String password,
  }) async {
    final user = AuthUser(id: 'user-1', email: email);
    emitUser(user, token: 'jwt-email');
    return user;
  }

  @override
  Future<AuthUser> signUpWithEmail({
    required String email,
    required String password,
  }) async {
    if (requireOtpOnSignUp) {
      throw EmailVerificationRequired(
        email: email,
        message: 'Enter the verification OTP sent to $email.',
      );
    }
    return signInWithEmail(email: email, password: password);
  }

  @override
  Future<AuthUser> verifyEmailOtp({
    required String email,
    required String token,
  }) async {
    if (token.trim() != '123456') {
      throw const AuthFailure('Invalid OTP code.');
    }
    final user = AuthUser(id: 'user-otp', email: email);
    emitUser(user, token: 'jwt-otp');
    return user;
  }

  @override
  Future<void> resendSignupOtp({required String email}) async {
    resendCalls += 1;
  }

  @override
  Future<AuthUser> signInWithGoogle() async {
    const user = AuthUser(id: 'user-google', email: 'google@example.com');
    emitUser(user, token: 'jwt-google');
    return user;
  }

  @override
  Future<void> signOut() async {
    signOutCalled = true;
    emitUser(null);
  }

  void dispose() {
    _controller.close();
  }
}
