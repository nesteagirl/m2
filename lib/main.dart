import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:pdfrx/pdfrx.dart';

import 'api/auth.dart';
import 'data/db.dart';
import 'data/sync.dart';
import 'l10n/strings.dart';
import 'screens/library_screen.dart';
import 'screens/sign_in_screen.dart';
import 'services/appearance.dart';
import 'services/demo.dart';
import 'services/text_size.dart';
import 'services/update_service.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await pdfrxFlutterInitialize();
  await Db.instance.open();
  await Auth.instance.load();
  runApp(const M2App());
}

class M2App extends StatefulWidget {
  const M2App({super.key});
  @override
  State<M2App> createState() => _M2AppState();
}

class _M2AppState extends State<M2App> with WidgetsBindingObserver {
  bool _signedIn = Auth.instance.isSignedIn || Demo.active;
  final _nav = GlobalKey<NavigatorState>();
  bool _updating = false;

  @override
  void initState() {
    super.initState();
    if (_signedIn) Sync.instance.start();
    Sync.instance.addListener(_onSync);
    TextSize.instance.addListener(_rebuild);
    Appearance.instance.addListener(_rebuild);
    AppLanguage.instance.addListener(_rebuild);
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) => _checkForUpdate());
  }

  void _rebuild() => setState(() {});

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _checkForUpdate();
  }

  /// Each time M2 is opened or comes back: if the App Store has a newer version, download it and
  /// open Android's installer (Android always asks the person to confirm the install).
  Future<void> _checkForUpdate() async {
    if (_updating) return;
    _updating = true;
    try {
      final info = await UpdateService.check();
      final ctx = _nav.currentContext;
      if (info == null || ctx == null || !ctx.mounted) return;
      final t = Strings.of(ctx);
      final progress = ValueNotifier<double>(0);
      showDialog(
        context: ctx,
        barrierDismissible: false,
        builder: (_) => AlertDialog(
          title: Text(t.f('update.downloading', {'v': info.versionName})),
          content: ValueListenableBuilder<double>(
            valueListenable: progress,
            builder: (_, v, _) => LinearProgressIndicator(value: v == 0 ? null : v),
          ),
        ),
      );
      try {
        await UpdateService.downloadAndInstall(info, onProgress: (p) => progress.value = p);
      } catch (_) {
        final c = _nav.currentContext;
        if (c != null && c.mounted) {
          ScaffoldMessenger.of(c).showSnackBar(SnackBar(content: Text(t['update.failed'])));
        }
      } finally {
        _nav.currentState?.pop();
      }
    } finally {
      _updating = false;
    }
  }

  void _onSync() {
    if (Sync.instance.state == SyncState.signedOut && _signedIn && !Auth.instance.isSignedIn) {
      setState(() => _signedIn = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    const seed = Color(0xFF2E5E8C);
    return MaterialApp(
      title: 'M2',
      navigatorKey: _nav,
      debugShowCheckedModeBanner: false,
      theme: ThemeData(colorSchemeSeed: seed, useMaterial3: true, brightness: Brightness.light),
      darkTheme: ThemeData(colorSchemeSeed: seed, useMaterial3: true, brightness: Brightness.dark),
      themeMode: Appearance.instance.value,
      supportedLocales: Strings.supportedLocales,
      localizationsDelegates: const [
        Strings.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      localeResolutionCallback: Strings.resolve,
      // Tests only (--dart-define=M2_TEST_LANG=zh-Hans / zh-Hant): start in that language.
      locale: switch (const String.fromEnvironment('M2_TEST_LANG')) {
        'zh-Hans' => const Locale.fromSubtags(languageCode: 'zh', scriptCode: 'Hans'),
        'zh-Hant' => const Locale.fromSubtags(languageCode: 'zh', scriptCode: 'Hant'),
        _ => AppLanguage.instance.locale,
      },
      home: _signedIn
          ? LibraryScreen(onSignedOut: () => setState(() => _signedIn = false))
          : SignInScreen(
              onSignedIn: () {
                setState(() => _signedIn = true);
                Sync.instance.start();
              },
              onDemo: () {
                setState(() => _signedIn = true);
                Sync.instance.run(); // shows "all synced": the sample library has nothing to send
              },
            ),
      builder: (context, child) {
        final mq = MediaQuery.of(context);
        return MediaQuery(
          // The person's text size (Text size in the menu) on top of the tablet's own setting.
          data: mq.copyWith(textScaler: _Scaled(mq.textScaler, TextSize.instance.value)),
          child: AnnotatedRegion<SystemUiOverlayStyle>(
            value: Theme.of(context).brightness == Brightness.dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark,
            child: child!,
          ),
        );
      },
    );
  }
}

class _Scaled extends TextScaler {
  const _Scaled(this.base, this.factor);
  final TextScaler base;
  final double factor;
  @override
  double scale(double fontSize) => base.scale(fontSize) * factor;
  @override
  // ignore: deprecated_member_use
  double get textScaleFactor => base.textScaleFactor * factor;
  @override
  bool operator ==(Object other) => other is _Scaled && other.base == base && other.factor == factor;
  @override
  int get hashCode => Object.hash(base, factor);
}
