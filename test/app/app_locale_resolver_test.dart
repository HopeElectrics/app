import 'dart:async';

import 'package:admin/app/app_locale_resolver.dart';
import 'package:admin/data/models/value/language.dart';
import 'package:admin/data/repositories/auth_repository.dart';
import 'package:admin/data/repositories/statics_repository.dart';
import 'package:admin/app/locale_controller.dart';
import 'package:admin/data/db/app_database.dart';
import 'package:admin/data/prefs/device_prefs_store.dart';
import 'package:drift/native.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:admin/l10n/supported_locales.dart';

class _Auth implements AuthRepository {
  @override
  final ValueNotifier<AuthSession?> session = ValueNotifier(null);

  @override
  Object? noSuchMethod(Invocation invocation) =>
      throw UnimplementedError(invocation.memberName.toString());
}

class _Statics implements StaticsRepository {
  Completer<void>? pending;

  @override
  Future<void> ensureLoaded({bool force = false}) async {
    await pending?.future;
  }

  @override
  final languages = const <String, Language>{
    '1': Language(id: '1', name: 'English', locale: 'en'),
    '24': Language(id: '24', name: 'Romanian', locale: 'ro'),
  };

  @override
  Object? noSuchMethod(Invocation invocation) =>
      throw UnimplementedError(invocation.memberName.toString());
}

Future<void> _waitFor(AppLocaleResolver resolver, Locale locale) async {
  if (resolver.value == locale) return;
  final complete = Completer<void>();
  void listener() {
    if (resolver.value == locale && !complete.isCompleted) complete.complete();
  }

  resolver.addListener(listener);
  try {
    await complete.future.timeout(const Duration(seconds: 5));
  } finally {
    resolver.removeListener(listener);
  }
}

void main() {
  test('Romanian is searchable by either name and locale code', () {
    final language = _Statics().languages['24']!;
    final terms = language.searchText.toLowerCase().split(' ');
    expect(terms, containsAll(['romanian', 'română', 'ro']));
  });

  test(
    'account language wins over company, and reacts to a saved update',
    () async {
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      await db.companiesDao.upsertAll([
        CompaniesCompanion.insert(
          id: 'co',
          name: 'Company',
          settings: '{"language_id":"24"}',
          permissions: '',
          token: 'token',
          accountId: 'account',
          updatedAt: 0,
        ),
      ]);
      Future<void> setUserLanguage(String id) => db.userDao.upsert(
        UsersCompanion.insert(
          id: 'user',
          companyId: 'co',
          firstName: '',
          lastName: '',
          email: '',
          phone: '',
          languageId: id,
          signature: '',
          payload: '{}',
          updatedAt: 0,
        ),
      );
      await setUserLanguage('1');

      final auth = _Auth();
      addTearDown(auth.session.dispose);
      final device = LocaleController(prefs: DevicePrefsStore(db));
      addTearDown(device.dispose);
      final statics = _Statics();
      final resolver = AppLocaleResolver(
        override: device,
        auth: auth,
        statics: statics,
        db: db,
      );
      addTearDown(resolver.dispose);
      auth.session.value = const AuthSession(
        baseUrl: 'https://example.test',
        isHosted: false,
        accountId: 'account',
        companies: [],
        currentCompanyId: 'co',
        userId: 'user',
      );
      await _waitFor(resolver, const Locale('en'));

      await setUserLanguage('');
      await _waitFor(resolver, const Locale('ro'));

      final pending = Completer<void>();
      statics.pending = pending;
      resolver.onSettingsWritten();
      await device.set(const Locale('de'));
      pending.complete();
      await Future<void>.delayed(Duration.zero);
      expect(resolver.value, const Locale('de'));

      await device.set(null);
      await _waitFor(resolver, const Locale('ro'));
      resolver.onSettingsWritten();
      auth.session.value = null;
      await Future<void>.delayed(Duration.zero);
      expect(resolver.value, isNull);
    },
  );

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
