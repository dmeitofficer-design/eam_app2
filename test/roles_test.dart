import 'package:eam_platform/features/auth/data/models/user_profile.dart';
import 'package:flutter_test/flutter_test.dart';

UserProfile _as(String role) => UserProfile.fromJson({
      'id': 'u1',
      'role': role,
      'created_at': '2026-01-01T00:00:00Z',
    });

void main() {
  test('"added by" shows the whole name, not just "Md."', () {
    expect(personName(' Md. Razu Raihan Akil '), 'Md. Razu Raihan Akil');
    expect(personName('rafi@dme.com'), 'rafi');
    expect(personName(null), '');
  });

  test('accountant = viewer + purchases', () {
    final a = _as('accountant');
    expect(a.role, AppRole.accountant);
    expect(a.canManagePurchases, isTrue);
    expect(a.canSubmit, isFalse);
    expect(a.isAdmin, isFalse);
    expect(a.canSeeMachineDetails, isFalse);
  });

  test('only admins and accountants manage purchases', () {
    expect(_as('user').canManagePurchases, isFalse);
    expect(_as('data_entry').canManagePurchases, isFalse);
    expect(_as('admin').canManagePurchases, isTrue);
    expect(_as('super_admin').canManagePurchases, isTrue);
  });

  test('engineers tab: data entry and above only', () {
    expect(_as('user').canSeeEngineers, isFalse);
    expect(_as('accountant').canSeeEngineers, isFalse);
    expect(_as('data_entry').canSeeEngineers, isTrue);
    expect(_as('admin').canSeeEngineers, isTrue);
  });

  test('admins can assign accountant', () {
    expect(_as('admin').assignableRoles, contains(AppRole.accountant));
  });
}
