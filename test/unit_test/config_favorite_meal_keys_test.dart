import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/data/dbo/app_theme_dbo.dart';
import 'package:opennutritracker/core/data/dbo/config_dbo.dart';
import 'package:opennutritracker/core/domain/entity/config_entity.dart';

void main() {
  test('an older config defaults to no favorite foods', () {
    expect(
      ConfigEntity.fromConfigDBO(ConfigDBO.empty()).favoriteMealKeys,
      isEmpty,
    );
  });

  test('favorite food keys survive the detached config JSON copy', () {
    final original = ConfigDBO(
      true,
      true,
      false,
      AppThemeDBO.system,
      favoriteMealKeys: ['custom:eggs', 'fdc:123'],
    );
    final copied = ConfigDBO.fromJson(original.toJson());
    expect(copied.favoriteMealKeys, ['custom:eggs', 'fdc:123']);
    expect(ConfigEntity.fromConfigDBO(copied).favoriteMealKeys, {
      'custom:eggs',
      'fdc:123',
    });
  });
}
