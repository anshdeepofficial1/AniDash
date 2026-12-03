import 'dart:async';
import 'dart:convert';
import 'dart:ui' show PlatformDispatcher;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:http/http.dart' as http;

import 'package:ani_dash/main.dart';

class AppLanguage {
  final String code;
  final String name;
  final String nativeName;

  const AppLanguage(this.code, this.name, this.nativeName);
}

/// Owns AniDash's user-selected language and its persistent UI translation
/// cache. Media metadata is deliberately excluded by [isInterfaceCopy].
class AppLocalizationController extends ChangeNotifier {
  AppLocalizationController._();

  static final instance = AppLocalizationController._();
  static const _localeKey = 'app_interface_locale_v1';
  static const _cachePrefix = 'app_interface_translations_v1_';
  static const _endpoint = 'https://anidashweb.vercel.app/api/ai';

  static final List<Locale> supportedLocales = kMaterialSupportedLanguages
      .map((languageCode) => Locale(languageCode))
      .toList(growable: false);

  static const List<AppLanguage> featuredLanguages = [
    AppLanguage('en', 'English', 'English'),
    AppLanguage('hi', 'Hindi', 'हिन्दी'),
    AppLanguage('pa', 'Punjabi', 'ਪੰਜਾਬੀ'),
    AppLanguage('ur', 'Urdu', 'اردو'),
    AppLanguage('ar', 'Arabic', 'العربية'),
    AppLanguage('bn', 'Bengali', 'বাংলা'),
    AppLanguage('ta', 'Tamil', 'தமிழ்'),
    AppLanguage('te', 'Telugu', 'తెలుగు'),
    AppLanguage('mr', 'Marathi', 'मराठी'),
    AppLanguage('gu', 'Gujarati', 'ગુજરાતી'),
    AppLanguage('kn', 'Kannada', 'ಕನ್ನಡ'),
    AppLanguage('ml', 'Malayalam', 'മലയാളം'),
    AppLanguage('ne', 'Nepali', 'नेपाली'),
    AppLanguage('es', 'Spanish', 'Español'),
    AppLanguage('fr', 'French', 'Français'),
    AppLanguage('de', 'German', 'Deutsch'),
    AppLanguage('it', 'Italian', 'Italiano'),
    AppLanguage('pt', 'Portuguese', 'Português'),
    AppLanguage('ru', 'Russian', 'Русский'),
    AppLanguage('uk', 'Ukrainian', 'Українська'),
    AppLanguage('tr', 'Turkish', 'Türkçe'),
    AppLanguage('fa', 'Persian', 'فارسی'),
    AppLanguage('he', 'Hebrew', 'עברית'),
    AppLanguage('id', 'Indonesian', 'Bahasa Indonesia'),
    AppLanguage('ms', 'Malay', 'Bahasa Melayu'),
    AppLanguage('vi', 'Vietnamese', 'Tiếng Việt'),
    AppLanguage('th', 'Thai', 'ไทย'),
    AppLanguage('fil', 'Filipino', 'Filipino'),
    AppLanguage('ja', 'Japanese', '日本語'),
    AppLanguage('ko', 'Korean', '한국어'),
    AppLanguage('zh', 'Chinese', '中文'),
    AppLanguage('pl', 'Polish', 'Polski'),
    AppLanguage('nl', 'Dutch', 'Nederlands'),
    AppLanguage('sv', 'Swedish', 'Svenska'),
    AppLanguage('da', 'Danish', 'Dansk'),
    AppLanguage('fi', 'Finnish', 'Suomi'),
    AppLanguage('no', 'Norwegian', 'Norsk'),
    AppLanguage('cs', 'Czech', 'Čeština'),
    AppLanguage('el', 'Greek', 'Ελληνικά'),
    AppLanguage('ro', 'Romanian', 'Română'),
    AppLanguage('hu', 'Hungarian', 'Magyar'),
    AppLanguage('sw', 'Swahili', 'Kiswahili'),
  ];

  Locale? _locale;
  Set<String> _catalog = const {};
  Map<String, String> _translations = {};
  final Set<String> _pending = {};
  Timer? _batchTimer;
  bool _requestRunning = false;
  int _consecutiveFailures = 0;

  Locale? get locale => _locale;
  Locale get effectiveLocale => _locale ?? PlatformDispatcher.instance.locale;
  String get selectedCode => _locale?.toLanguageTag() ?? 'system';
  bool get followsSystem => _locale == null;

  Future<void> initialize() async {
    try {
      final raw = await rootBundle.loadString('assets/i18n/ui_catalog.json');
      _catalog = (jsonDecode(raw) as List<dynamic>).whereType<String>().toSet();
    } catch (_) {
      _catalog = const {};
    }
    final stored = sharedPrefs.getString(_localeKey);
    if (stored != null && stored.isNotEmpty && stored != 'system') {
      _locale = _parseLocale(stored);
      _loadCache(stored);
      _queueMissingCatalog();
    } else if (effectiveLocale.languageCode != 'en') {
      _loadCache(effectiveLocale.toLanguageTag());
      _queueMissingCatalog();
    }
  }

  Future<void> setLocale(Locale? value) async {
    _batchTimer?.cancel();
    _pending.clear();
    _consecutiveFailures = 0;
    _locale = value;
    final code = value?.toLanguageTag() ?? 'system';
    await sharedPrefs.setString(_localeKey, code);
    _translations = {};
    if (effectiveLocale.languageCode != 'en') {
      _loadCache(effectiveLocale.toLanguageTag());
      _queueMissingCatalog();
    }
    notifyListeners();
  }

  String translate(String source) {
    if (effectiveLocale.languageCode == 'en' || source.trim().isEmpty) {
      return source;
    }
    if (!_catalog.contains(source)) return source;
    final translated = _translations[source];
    if (translated != null && translated.isNotEmpty) return translated;
    _queue(source);
    return source;
  }

  bool isInterfaceCopy(String value) => _catalog.contains(value);

  String languageLabel(String code) {
    if (code == 'system') return 'System language';
    final base = code.split(RegExp('[-_]')).first;
    for (final item in featuredLanguages) {
      if (item.code == base) return '${item.nativeName} · ${item.name}';
    }
    return code.toUpperCase();
  }

  void _loadCache(String code) {
    final raw = sharedPrefs.getString('$_cachePrefix$code');
    if (raw == null) return;
    try {
      _translations = (jsonDecode(raw) as Map<String, dynamic>).map(
        (key, value) => MapEntry(key, value.toString()),
      );
    } catch (_) {
      _translations = {};
    }
  }

  void _queueMissingCatalog() {
    if (effectiveLocale.languageCode == 'en') return;
    _pending.addAll(_catalog.where((item) => !_translations.containsKey(item)));
    _scheduleBatch(const Duration(milliseconds: 120));
  }

  void _queue(String source) {
    if (_pending.add(source)) _scheduleBatch(const Duration(milliseconds: 300));
  }

  void _scheduleBatch(Duration delay) {
    if (_requestRunning) return;
    _batchTimer?.cancel();
    _batchTimer = Timer(delay, _flushBatch);
  }

  Future<void> _flushBatch() async {
    if (_requestRunning || _pending.isEmpty) return;
    _requestRunning = true;
    final languageAtStart = effectiveLocale.toLanguageTag();
    final batch = _pending.take(60).toList(growable: false);
    _pending.removeAll(batch);
    try {
      final response = await http
          .post(
            Uri.parse(_endpoint),
            headers: const {'content-type': 'application/json'},
            body: jsonEncode({
              'mode': 'translate_ui',
              'targetLanguage': languageLabel(languageAtStart),
              'strings': batch,
            }),
          )
          .timeout(const Duration(seconds: 35));
      if (response.statusCode >= 200 &&
          response.statusCode < 300 &&
          effectiveLocale.toLanguageTag() == languageAtStart) {
        final data = jsonDecode(response.body) as Map<String, dynamic>;
        final values = data['translations'];
        if (values is Map<String, dynamic>) {
          for (final entry in values.entries) {
            if (_catalog.contains(entry.key) && entry.value is String) {
              _translations[entry.key] = (entry.value as String).trim();
            }
          }
          await sharedPrefs.setString(
            '$_cachePrefix$languageAtStart',
            jsonEncode(_translations),
          );
          _consecutiveFailures = 0;
          notifyListeners();
        }
      } else {
        _consecutiveFailures++;
        _pending.addAll(batch);
      }
    } catch (_) {
      _consecutiveFailures++;
      _pending.addAll(batch);
    } finally {
      _requestRunning = false;
      if (_pending.isNotEmpty &&
          _consecutiveFailures < 3 &&
          effectiveLocale.toLanguageTag() == languageAtStart) {
        _scheduleBatch(Duration(seconds: 1 << _consecutiveFailures));
      }
    }
  }

  static Locale _parseLocale(String value) {
    final parts = value.replaceAll('_', '-').split('-');
    if (parts.length == 1) return Locale(parts.first);
    if (parts.length >= 2 && parts[1].length == 4) {
      return Locale.fromSubtags(
        languageCode: parts[0],
        scriptCode: parts[1],
        countryCode: parts.length > 2 ? parts[2] : null,
      );
    }
    return Locale.fromSubtags(languageCode: parts[0], countryCode: parts[1]);
  }
}
