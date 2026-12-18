import 'package:supabase_flutter/supabase_flutter.dart' as sb;

import '../../../../core/constants/user_role.dart';
import '../../../../core/error/exceptions.dart' as ex;
import '../../../../core/network/supabase_service.dart';
import '../../domain/entities/auth_user.dart';
import '../models/auth_user_model.dart';

abstract interface class AuthRemoteDataSource {
  Stream<AuthUserModel?> get authStateChanges;
  Stream<AuthStatus> get authStatusChanges;
  AuthUserModel? get currentUser;

  Future<AuthUserModel> signIn(
      {required String email, required String password});
  Future<SignUpResult> signUp({
    required String email,
    required String password,
    required String username,
    required UserRole role,
    Map<String, String> details = const {},
  });
  Future<void> signOut();
  Future<void> sendPasswordReset(String email);
  Future<void> updatePassword(String newPassword);
  Future<void> resendVerification(String email);

  /// Confirms [password] belongs to the signed-in user by signing in again
  /// (this also counts as the "recent sign-in" Supabase's secure password
  /// change asks for).
  Future<void> verifyPassword(String password);

  /// Emails a confirmation link to [newEmail]; the change applies once tapped.
  Future<void> changeEmail(String newEmail);
}

class AuthRemoteDataSourceImpl implements AuthRemoteDataSource {
  AuthRemoteDataSourceImpl(this._service);

  final SupabaseService _service;
  static const String _recoveryRedirect = 'io.mint.app://reset-password';
  static const String _emailChangedRedirect = 'io.mint.app://email-changed';

  @override
  Stream<AuthUserModel?> get authStateChanges => _service.auth.onAuthStateChange
      .map((state) => state.session?.user)
      .map((user) => user == null ? null : AuthUserModel.fromSupabase(user));

  @override
  Stream<AuthStatus> get authStatusChanges =>
      _service.auth.onAuthStateChange.map((state) {
        if (state.event == sb.AuthChangeEvent.passwordRecovery) {
          return AuthStatus.passwordRecovery;
        }
        return state.session == null
            ? AuthStatus.unauthenticated
            : AuthStatus.authenticated;
      });

  @override
  AuthUserModel? get currentUser {
    final user = _service.auth.currentUser;
    return user == null ? null : AuthUserModel.fromSupabase(user);
  }

  @override
  Future<AuthUserModel> signIn({
    required String email,
    required String password,
  }) async {
    try {
      final response = await _service.auth.signInWithPassword(
        email: email,
        password: password,
      );
      final user = response.user;
      if (user == null) {
        throw const ex.AuthException('Sign in failed. Please try again.');
      }
      return AuthUserModel.fromSupabase(user);
    } on sb.AuthException catch (e) {
      throw ex.AuthException(e.message, code: e.statusCode);
    }
  }

  @override
  Future<SignUpResult> signUp({
    required String email,
    required String password,
    required String username,
    required UserRole role,
    Map<String, String> details = const {},
  }) async {
    try {
      final response = await _service.auth.signUp(
        email: email,
        password: password,
        // username and role are read by identity.handle_new_user(); the
        // step 2 details ride along in the same metadata.
        data: {...details, 'username': username, 'role': role.value},
      );
      final user = response.user;
      // With e-mail confirmation on, Supabase doesn't say "already
      // registered" (so nobody can probe which e-mails have accounts); it
      // returns a user with no identities instead and sends no e-mail.
      if (user != null && (user.identities?.isEmpty ?? false)) {
        throw ex.AuthException('User already registered');
      }
      return SignUpResult(
        needsEmailConfirmation: response.session == null,
        user: user == null ? null : AuthUserModel.fromSupabase(user),
      );
    } on sb.AuthException catch (e) {
      throw ex.AuthException(e.message, code: e.statusCode);
    }
  }

  @override
  Future<void> signOut() async {
    try {
      await _service.auth.signOut();
    } on sb.AuthException catch (e) {
      throw ex.AuthException(e.message, code: e.statusCode);
    }
  }

  @override
  Future<void> sendPasswordReset(String email) async {
    try {
      await _service.auth
          .resetPasswordForEmail(email, redirectTo: _recoveryRedirect);
    } on sb.AuthException catch (e) {
      throw ex.AuthException(e.message, code: e.statusCode);
    }
  }

  @override
  Future<void> updatePassword(String newPassword) async {
    try {
      await _service.auth.updateUser(sb.UserAttributes(password: newPassword));
    } on sb.AuthException catch (e) {
      throw ex.AuthException(e.message, code: e.statusCode);
    }
  }

  @override
  Future<void> resendVerification(String email) async {
    try {
      await _service.auth.resend(type: sb.OtpType.signup, email: email);
    } on sb.AuthException catch (e) {
      throw ex.AuthException(e.message, code: e.statusCode);
    }
  }

  @override
  Future<void> verifyPassword(String password) async {
    final email = _service.auth.currentUser?.email;
    if (email == null || email.isEmpty) {
      throw const ex.AuthException('Please sign in again.');
    }
    try {
      await _service.auth.signInWithPassword(email: email, password: password);
    } on sb.AuthException catch (e) {
      throw ex.AuthException(e.message, code: e.statusCode);
    }
  }

  @override
  Future<void> changeEmail(String newEmail) async {
    try {
      await _service.auth.updateUser(
        sb.UserAttributes(email: newEmail),
        emailRedirectTo: _emailChangedRedirect,
      );
    } on sb.AuthException catch (e) {
      throw ex.AuthException(e.message, code: e.statusCode);
    }
  }
}
