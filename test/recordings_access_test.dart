import 'package:auto_lead_pro/models/app_user.dart';
import 'package:flutter_test/flutter_test.dart';

AppUser user(List<AppRole> roles) =>
    AppUser(id: 'me', email: '', name: 'A', roles: [for (final r in roles) RoleRow(r, 'c', 'b')]);

void main() {
  group('canPlayRecordings', () {
    for (final r in [AppRole.superAdmin, AppRole.owner, AppRole.bdm, AppRole.areaManager, AppRole.manager, AppRole.headTelecaller]) {
      test('${r.db} may play recordings', () => expect(user([r]).canPlayRecordings, isTrue));
    }
    for (final r in [AppRole.telecaller, AppRole.viewer]) {
      test('${r.db} may not play recordings', () => expect(user([r]).canPlayRecordings, isFalse));
    }
    test('a person with no roles may not', () => expect(user([]).canPlayRecordings, isFalse));
    test('any one permitted role is enough', () => expect(user([AppRole.telecaller, AppRole.manager]).canPlayRecordings, isTrue));
  });
}
