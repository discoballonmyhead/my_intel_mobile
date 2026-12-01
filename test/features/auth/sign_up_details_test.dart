import 'package:flutter_test/flutter_test.dart';
import 'package:mint/core/constants/countries.dart';
import 'package:mint/core/constants/user_role.dart';
import 'package:mint/core/utils/result.dart';
import 'package:mint/features/auth/domain/entities/auth_user.dart';
import 'package:mint/features/auth/domain/repositories/auth_repository.dart';
import 'package:mint/features/auth/domain/usecases/sign_up.dart';

class _CapturingRepo implements AuthRepository {
  Map<String, String>? details;
  UserRole? role;

  @override
  Future<Result<SignUpResult>> signUp({
    required String email,
    required String password,
    required String username,
    UserRole role = UserRole.public,
    Map<String, String> details = const {},
  }) async {
    this.details = details;
    this.role = role;
    return const Ok(SignUpResult(needsEmailConfirmation: true));
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  group('Create account step 2 details', () {
    test('are trimmed, and empty optional ones are dropped', () async {
      final repo = _CapturingRepo();
      await SignUp(repo)(const SignUpParams(
        email: 'a@b.co',
        password: 'password1',
        username: 'elsa_1',
        details: {
          SignUpDetails.fullName: '  Elsa P  ',
          SignUpDetails.phone: '+919876543210',
          SignUpDetails.country: 'IN',
          SignUpDetails.birthDate: '   ',
        },
      ));
      expect(repo.details, {
        SignUpDetails.fullName: 'Elsa P',
        SignUpDetails.phone: '+919876543210',
        SignUpDetails.country: 'IN',
      });
    });

    test('organization details go with the organization role', () async {
      final repo = _CapturingRepo();
      await SignUp(repo)(const SignUpParams(
        email: 'desk@news.org',
        password: 'password1',
        username: 'newsdesk',
        role: UserRole.reporter,
        details: {
          SignUpDetails.orgName: 'Daily News',
          SignUpDetails.orgType: 'News outlet',
          SignUpDetails.phone: '+447700900123',
        },
      ));
      expect(repo.role, UserRole.reporter);
      expect(repo.details?[SignUpDetails.orgType], 'News outlet');
      // The contact person's phone uses the same key as an individual's.
      expect(repo.details?[SignUpDetails.phone], '+447700900123');
    });
  });

  group('Country list', () {
    test('codes are unique two-letter ISO codes with a dial code', () {
      final codes = Country.all.map((c) => c.code).toList();
      expect(codes.toSet().length, codes.length);
      for (final c in Country.all) {
        expect(c.code, matches(RegExp(r'^[A-Z]{2}$')));
        expect(c.dial, matches(RegExp(r'^\d{1,4}$')));
      }
    });

    test('flag is built from the code', () {
      expect(Country.byCode('in')!.flag, '🇮🇳');
      expect(Country.byCode('IN')!.dial, '91');
    });
  });
}
