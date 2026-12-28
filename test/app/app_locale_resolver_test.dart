import 'package:admin/app/locale_controller.dart';
import 'package:admin/data/db/app_database.dart';
import 'package:admin/data/prefs/device_prefs_store.dart';
import 'package:drift/native.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:admin/l10n/supported_locales.dart';

void main() {
  test(
    'the selected interface language is reloaded from device preferences',
    () async {
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final locale = LocaleController(prefs: DevicePrefsStore(db));
      await locale.set(const Locale('en'));
      locale.dispose();

      final refreshedPrefs = DevicePrefsStore(db);
      final refreshed = LocaleController(prefs: refreshedPrefs);
      addTearDown(refreshed.dispose);
      await refreshedPrefs.load();
      expect(refreshed.value, const Locale('en'));
      await refreshed.set(null);
      expect(refreshed.value, isNull);
    },
  );

  group('resolveAppLocaleList', () {
    test('a device locale skips an opt-in-only language', () {
      expect(
        resolveAppLocaleList(
          const [Locale('fa', 'IR'), Locale('de')],
          kSupportedLocales,
          explicit: false,
        ),
        const Locale('de'),
      );
      expect(
        resolveAppLocaleList(
          const [Locale('fa')],
          kSupportedLocales,
          explicit: false,
        ),
        const Locale('en'),
      );
    });

    test('an explicit choice of it goes through', () {
      expect(
        resolveAppLocaleList(
          const [Locale('fa')],
          kSupportedLocales,
          explicit: true,
        ),
        const Locale('fa'),
      );
    });

    test('everything else resolves as Flutter would', () {
      expect(
        resolveAppLocaleList(
          const [Locale('ar', 'EG')],
          kSupportedLocales,
          explicit: false,
        ),
        const Locale('ar'),
      );
    });
  });
}
