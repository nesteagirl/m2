import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../api/auth.dart';
import '../config.dart';
import '../l10n/strings.dart';
import '../services/demo.dart';
import 'about.dart';

/// First screen: explains M2 and signs in with the person's own Mendeley account.
class SignInScreen extends StatelessWidget {
  const SignInScreen({super.key, required this.onSignedIn, required this.onDemo});
  final VoidCallback onSignedIn;
  final VoidCallback onDemo;

  Future<void> _signIn(BuildContext context) async {
    final ok = await Navigator.of(context).push<bool>(MaterialPageRoute(builder: (_) => const _MendeleyWebSignIn()));
    if (ok == true) onSignedIn();
  }

  @override
  Widget build(BuildContext context) {
    final t = Strings.of(context);
    final theme = Theme.of(context);
    return Scaffold(
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460),
          child: Padding(
            padding: const EdgeInsets.all(32),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('M2', style: theme.textTheme.displayMedium?.copyWith(fontWeight: FontWeight.w700, color: theme.colorScheme.primary)),
              const SizedBox(height: 12),
              Text(t['signin.tagline'], style: theme.textTheme.titleMedium),
              const SizedBox(height: 8),
              Text(t['signin.explain'], style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
              const SizedBox(height: 32),
              if (!Config.hasCredentials)
                Text(t['signin.notConfigured'], style: TextStyle(color: theme.colorScheme.error))
              else
                FilledButton.icon(
                  onPressed: () => _signIn(context),
                  icon: const Icon(Icons.login),
                  label: Text(t['signin.button']),
                ),
              const SizedBox(height: 16),
              OutlinedButton.icon(
                key: const Key('try-demo'),
                onPressed: () async {
                  await Demo.start(folderName: t['demo.folder'], note: t['demo.note']);
                  onDemo();
                },
                icon: const Icon(Icons.auto_stories_outlined),
                label: Text(t['demo.try']),
              ),
              const SizedBox(height: 6),
              Text(t['demo.explain'], style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
              const SizedBox(height: 24),
              Text(t['about.independent'], style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.outline)),
              TextButton(
                style: TextButton.styleFrom(padding: EdgeInsets.zero),
                onPressed: () => showAbout(context),
                child: Text(t['menu.about']),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}

class _MendeleyWebSignIn extends StatefulWidget {
  const _MendeleyWebSignIn();
  @override
  State<_MendeleyWebSignIn> createState() => _MendeleyWebSignInState();
}

class _MendeleyWebSignInState extends State<_MendeleyWebSignIn> {
  late final WebViewController _web;
  bool _finishing = false;
  double _progress = 0;
  String? _error;

  @override
  void initState() {
    super.initState();
    _web = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setNavigationDelegate(NavigationDelegate(
          // A slow connection shows a loading bar, never a blank page.
          onProgress: (p) {
            if (mounted) setState(() => _progress = p / 100);
          },
          onWebResourceError: (e) => debugPrint('sign-in page error: ${e.errorCode} ${e.description}'),
          onNavigationRequest: (req) {
        if (req.url.startsWith(Config.redirectUri)) {
          _finish(Uri.parse(req.url));
          return NavigationDecision.prevent;
        }
        return NavigationDecision.navigate;
      }))
      ..loadRequest(Uri.parse(Auth.instance.authorizeUrl));
  }

  Future<void> _finish(Uri uri) async {
    if (_finishing) return;
    final code = uri.queryParameters['code'];
    if (code == null) {
      setState(() => _error = Strings.of(context)['signin.cancelled']);
      return;
    }
    setState(() => _finishing = true);
    try {
      await Auth.instance.exchangeCode(code);
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      debugPrint('sign-in exchange failed: $e');
      if (mounted) {
        setState(() {
          _finishing = false;
          _error = Strings.of(context)['signin.failed'];
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Strings.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(t['signin.button'])),
      body: _error != null
          ? Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(_error!)))
          : _finishing
              ? Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
                  const CircularProgressIndicator(),
                  const SizedBox(height: 16),
                  Text(t['signin.finishing']),
                ]))
              : Stack(children: [
                  WebViewWidget(controller: _web),
                  if (_progress < 1) LinearProgressIndicator(value: _progress == 0 ? null : _progress),
                ]),
    );
  }
}
