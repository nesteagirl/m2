import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../api/auth.dart';
import '../config.dart';
import '../l10n/strings.dart';

/// First screen: explains M2 and signs in with the person's own Mendeley account.
class SignInScreen extends StatelessWidget {
  const SignInScreen({super.key, required this.onSignedIn});
  final VoidCallback onSignedIn;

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
  String? _error;

  @override
  void initState() {
    super.initState();
    _web = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setNavigationDelegate(NavigationDelegate(
          onPageStarted: (u) => debugPrint('M2 sign-in page started: ${Uri.parse(u).host}${Uri.parse(u).path}'),
          onPageFinished: (u) async {
            debugPrint('M2 sign-in page loaded: ${Uri.parse(u).host}${Uri.parse(u).path}');
            if (!kReleaseMode) {
              for (var i = 1; i <= 6; i++) {
                await Future<void>.delayed(const Duration(seconds: 5));
                final text = await _web.runJavaScriptReturningResult(
                    "(document.title + ' | ' + (document.body ? document.body.innerText : '')).replace(/\\s+/g,' ').substring(0, 200)");
                debugPrint('M2 sign-in page shows after ${i * 5}s: $text');
              }
            }
          },
          onWebResourceError: (e) => debugPrint('M2 sign-in page error: ${e.errorCode} ${e.description}'),
          onHttpError: (e) => debugPrint('M2 sign-in http error: ${e.response?.statusCode}'),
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
              : WebViewWidget(controller: _web),
    );
  }
}
