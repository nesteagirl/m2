// Appearance & language, and About & privacy, from the menu.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:m2/data/db.dart';
import 'package:m2/main.dart' as app;
import 'package:m2/services/appearance.dart';

import 'app_test.dart' show pumpFor, waitFor, tap, step;

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('M2: appearance, language, about', (t) async {
    app.main();
    await pumpFor(t, 3000);
    await waitFor(t, find.byKey(const Key('search-box')));
    addTearDown(() {
      Appearance.instance.set(ThemeMode.system);
      AppLanguage.instance.set(null);
    });
    Brightness bright() => Theme.of(t.element(find.byKey(const Key('search-box')))).brightness;

    step('Dark, then light');
    await tap(t, find.byType(PopupMenuButton<String>).last);
    await tap(t, find.text('Appearance & language').last);
    await tap(t, find.text('Dark').last);
    expect(bright(), Brightness.dark);
    expect(Db.instance.meta('theme_mode'), 'dark', reason: 'kept for next time');
    debugPrint('M2TEST SHOT dialog_dark');
    await pumpFor(t, 3000);
    await tap(t, find.text('Light').last);
    expect(bright(), Brightness.light);

    step('简体中文, 繁體中文, back to the tablet language');
    await tap(t, find.text('简体中文').last);
    expect(find.text('外观与语言'), findsWidgets);
    expect(Db.instance.meta('app_lang'), 'zh-Hans');
    await tap(t, find.text('繁體中文').last);
    expect(find.text('外觀與語言'), findsWidgets);
    debugPrint('M2TEST SHOT dialog_hant');
    await pumpFor(t, 3000);
    await tap(t, find.text('與平板相同').last);
    expect(find.text('Appearance & language'), findsWidgets);
    await tap(t, find.text('Tablet setting').last);
    expect(Db.instance.meta('theme_mode'), isNull);
    await tap(t, find.text('OK').last);

    step('About & privacy');
    await tap(t, find.byType(PopupMenuButton<String>).last);
    await tap(t, find.text('About & privacy').last);
    expect(find.textContaining('not affiliated'), findsOneWidget);
    expect(find.text('Privacy policy'), findsOneWidget);
    debugPrint('M2TEST SHOT about');
    await pumpFor(t, 3000);
    // (Tapping the link opens the browser and leaves M2; checked by hand: it opens the policy.)
    await tap(t, find.text('Close').last);
    step('SETTINGS TEST PASSED');
  }, timeout: const Timeout(Duration(minutes: 3)));
}
