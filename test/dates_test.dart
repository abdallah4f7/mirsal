import 'package:chat/services/settings.dart';
import 'package:chat/widgets/common.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

void main() {
  setUpAll(() => initializeDateFormatting('ar'));
  tearDown(() => Settings.hijri.value = null);

  Future<String> dateOf(WidgetTester t, DateTime d, {bool short = false}) async {
    late String out;
    await t.pumpWidget(
      MaterialApp(
        locale: const Locale('ar'),
        supportedLocales: const [Locale('ar')],
        localizationsDelegates: const [
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        home: Builder(
          builder: (c) {
            out = formatDate(c, d, short: short);
            return const SizedBox();
          },
        ),
      ),
    );
    return out;
  }

  testWidgets('dates follow the Hijri or Gregorian choice', (t) async {
    final d = DateTime(2026, 12, 28);
    Settings.hijri.value = true;
    final hijri = await dateOf(t, d);
    expect(hijri, contains('1448'));
    expect(hijri, endsWith('هـ'));
    expect(await dateOf(t, d, short: true), endsWith('/1448'));
    Settings.hijri.value = false;
    expect(await dateOf(t, d), isNot(contains('1448')));
  });

  test('the family starts on Hijri until they choose', () {
    expect(Settings.hijriFor('e087de98-5220-473c-b06c-607b62199dc5'), isTrue);
    expect(Settings.hijriFor('someone-else'), isFalse);
    Settings.hijri.value = false;
    expect(Settings.hijriFor('e087de98-5220-473c-b06c-607b62199dc5'), isFalse);
  });
}
