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

class _M2AppState extends State<M2App> {
  bool _signedIn = Auth.instance.isSignedIn;

  @override
  void initState() {
    super.initState();
    if (_signedIn) Sync.instance.start();
    Sync.instance.addListener(_onSync);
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
      debugShowCheckedModeBanner: false,
      theme: ThemeData(colorSchemeSeed: seed, useMaterial3: true, brightness: Brightness.light),
      darkTheme: ThemeData(colorSchemeSeed: seed, useMaterial3: true, brightness: Brightness.dark),
      supportedLocales: Strings.supportedLocales,
      localizationsDelegates: const [
        Strings.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      localeResolutionCallback: Strings.resolve,
      home: _signedIn
          ? LibraryScreen(onSignedOut: () => setState(() => _signedIn = false))
          : SignInScreen(onSignedIn: () {
              setState(() => _signedIn = true);
              Sync.instance.start();
            }),
      builder: (context, child) => AnnotatedRegion<SystemUiOverlayStyle>(
        value: Theme.of(context).brightness == Brightness.dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark,
        child: child!,
      ),
    );
  }
}
