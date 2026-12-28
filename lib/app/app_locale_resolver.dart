import 'dart:async';
import 'dart:convert';

import 'package:flutter/widgets.dart';

import 'package:admin/app/locale_controller.dart';
import 'package:admin/data/db/app_database.dart';
import 'package:admin/data/repositories/auth_repository.dart';
import 'package:admin/data/repositories/statics_repository.dart';
import 'package:admin/l10n/supported_locales.dart';

/// Resolves the interface locale from the device override, signed-in user's
/// preference, then active company language. Before sign-in it follows the OS.
class AppLocaleResolver extends ValueNotifier<Locale?> {
  AppLocaleResolver({
    required LocaleController override,
    required AuthRepository auth,
    required StaticsRepository statics,
    required AppDatabase db,
  }) : _override = override,
       _auth = auth,
       _statics = statics,
       _db = db,
       super(override.value) {
    _override.addListener(_recompute);
    _auth.session.addListener(_onSessionChanged);
    _onSessionChanged();
  }

  final LocaleController _override;
  final AuthRepository _auth;
  final StaticsRepository _statics;
  final AppDatabase _db;

  StreamSubscription<String?>? _userLanguage;
  ({String companyId, String userId})? _watchedUser;
  int _revision = 0;

  void onSettingsWritten() => unawaited(_recompute());

  void _onSessionChanged() {
    final session = _auth.session.value;
    final user = session == null
        ? null
        : (companyId: session.currentCompanyId, userId: session.userId);
    if (_watchedUser != user) {
      unawaited(_userLanguage?.cancel());
      _userLanguage = null;
      _watchedUser = user;
      if (user != null && user.companyId.isNotEmpty && user.userId.isNotEmpty) {
        _userLanguage = _db.userDao
            .watchByCompanyAndId(companyId: user.companyId, id: user.userId)
            .map((row) => row?.languageId)
            .distinct()
            .listen((_) => unawaited(_recompute()), onError: (Object _) {});
      }
    }
    unawaited(_recompute());
  }

  Future<void> _recompute() async {
    final revision = ++_revision;
    final override = _override.value;
    if (override != null) {
      value = override;
      return;
    }
    final session = _auth.session.value;
    if (session == null || session.currentCompanyId.isEmpty) {
      value = null;
      return;
    }
    final companyId = session.currentCompanyId;
    try {
      await _statics.ensureLoaded();
      if (revision != _revision) return;
      final userId = session.userId;
      final user = userId.isEmpty
          ? null
          : await _db.userDao.getByCompanyAndId(
              companyId: companyId,
              id: userId,
            );
      final userCode = _statics.languages[user?.languageId]?.locale;
      final String code;
      if (userCode != null && userCode.isNotEmpty) {
        code = userCode;
      } else {
        final company = await _db.companiesDao.byId(companyId);
        final id = _languageIdFrom(company?.settings ?? '');
        code = _statics.languages[id]?.locale ?? '';
      }
      if (revision == _revision) value = bestSupportedLocale(code);
    } catch (error) {
      if (revision == _revision) {
        debugPrint('Could not resolve interface language: $error');
      }
    }
  }

  String _languageIdFrom(String settingsJson) {
    if (settingsJson.isEmpty) return '';
    try {
      final map = jsonDecode(settingsJson) as Map<String, dynamic>;
      return map['language_id']?.toString() ?? '';
    } catch (_) {
      return '';
    }
  }

  /// Map a statics locale code (`en`, `de`, `pt_BR`, `fr_CA`, …) to the closest
  /// locale we actually ship strings for, falling back to English.
  ///
  /// Crucially this resolves country variants to the shipped asset: `fr_BE`
  /// would pass the delegate's `isSupported` (it matches `fr`) but then
  /// `load('fr_BE')` finds no asset and falls back to *English* — so we map it
  /// to `fr` here instead. Every locale the server's languages table offers
  /// ships as itself today, so this guards a locale the server adds later.
  @visibleForTesting
  static Locale bestSupportedLocale(String code) {
    if (code.isEmpty) return const Locale('en');
    final parts = code.split('_');
    final lang = parts[0];
    final country = parts.length > 1 ? parts[1] : null;
    // Shipped, but only as an explicit App Language choice.
    if (kOptInOnlyLanguages.contains(lang)) return const Locale('en');

    // Exact language+country match (e.g. pt_BR, en_GB).
    for (final l in kSupportedLocales) {
      if (l.languageCode == lang && l.countryCode == country) return l;
    }
    // Same language: prefer the country-less shipped entry (fr_BE → fr),
    // otherwise any same-language entry (nb_SJ → nb_NO).
    Locale? countryless;
    Locale? sameLang;
    for (final l in kSupportedLocales) {
      if (l.languageCode == lang) {
        sameLang ??= l;
        if (l.countryCode == null || l.countryCode!.isEmpty) countryless = l;
      }
    }
    return countryless ?? sameLang ?? const Locale('en');
  }

  @override
  void dispose() {
    _override.removeListener(_recompute);
    _auth.session.removeListener(_onSessionChanged);
    ++_revision;
    unawaited(_userLanguage?.cancel());
    super.dispose();
  }
}
