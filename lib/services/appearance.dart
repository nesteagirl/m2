import 'package:flutter/material.dart';

import '../data/db.dart';
import '../l10n/strings.dart';

/// Light / dark / follow the tablet, chosen in the menu and kept on the tablet.
class Appearance extends ValueNotifier<ThemeMode> {
  Appearance._()
      : super(switch (Db.instance.meta('theme_mode')) {
          'light' => ThemeMode.light,
          'dark' => ThemeMode.dark,
          _ => ThemeMode.system,
        });
  static final instance = Appearance._();

  void set(ThemeMode m) {
    value = m;
    Db.instance.setMeta('theme_mode', m == ThemeMode.system ? null : m.name);
  }
}

/// M2's language: null follows the tablet; otherwise 'en', 'zh-Hans' or 'zh-Hant'. Kept on the tablet.
class AppLanguage extends ValueNotifier<String?> {
  AppLanguage._() : super(Db.instance.meta('app_lang'));
  static final instance = AppLanguage._();

  static const choices = ['en', 'zh-Hans', 'zh-Hant'];
  // Each language is shown in its own words, so it can be found whatever language is showing.
  static const names = {'en': 'English', 'zh-Hans': '简体中文', 'zh-Hant': '繁體中文'};

  Locale? get locale => switch (value) {
        'en' => const Locale('en'),
        'zh-Hans' => const Locale.fromSubtags(languageCode: 'zh', scriptCode: 'Hans'),
        'zh-Hant' => const Locale.fromSubtags(languageCode: 'zh', scriptCode: 'Hant'),
        _ => null,
      };

  void set(String? v) {
    value = v;
    Db.instance.setMeta('app_lang', v);
  }
}

/// "Appearance & language" window.
Future<void> showAppearanceDialog(BuildContext context) => showDialog(
      context: context,
      builder: (c) => ListenableBuilder(
        listenable: Listenable.merge([Appearance.instance, AppLanguage.instance]),
        builder: (c, _) {
          final t = Strings.of(c);
          final theme = Theme.of(c);
          return AlertDialog(
            title: Text(t['display.title']),
            scrollable: true,
            content: SizedBox(
              width: 440,
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(t['display.theme'], style: theme.textTheme.titleSmall),
                const SizedBox(height: 8),
                SegmentedButton<ThemeMode>(
                  key: const Key('theme-choice'),
                  segments: [
                    ButtonSegment(value: ThemeMode.system, icon: const Icon(Icons.brightness_auto), label: Text(t['display.system'])),
                    ButtonSegment(value: ThemeMode.light, icon: const Icon(Icons.light_mode), label: Text(t['display.light'])),
                    ButtonSegment(value: ThemeMode.dark, icon: const Icon(Icons.dark_mode), label: Text(t['display.dark'])),
                  ],
                  selected: {Appearance.instance.value},
                  onSelectionChanged: (s) => Appearance.instance.set(s.first),
                ),
                const SizedBox(height: 20),
                Text(t['display.language'], style: theme.textTheme.titleSmall),
                RadioGroup<String?>(
                  groupValue: AppLanguage.instance.value,
                  onChanged: AppLanguage.instance.set,
                  child: Column(children: [
                    RadioListTile<String?>(value: null, title: Text(t['display.languageSystem'])),
                    for (final l in AppLanguage.choices)
                      RadioListTile<String?>(value: l, title: Text(AppLanguage.names[l]!)),
                  ]),
                ),
              ]),
            ),
            actions: [FilledButton(onPressed: () => Navigator.pop(c), child: Text(t['common.ok']))],
          );
        },
      ),
    );
