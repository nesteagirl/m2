import 'package:flutter/material.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../l10n/strings.dart';

/// Public privacy policy (PRIVACY.md in the app's public repository).
const privacyUrl = 'https://github.com/nesteagirl/m2/blob/main/PRIVACY.md';

/// "About & privacy": what M2 is, that it is independent of Mendeley/Elsevier, and the privacy policy.
Future<void> showAbout(BuildContext context) async {
  final t = Strings.of(context);
  final info = await PackageInfo.fromPlatform();
  if (!context.mounted) return;
  await showDialog(
    context: context,
    builder: (c) => AlertDialog(
      title: Text('M2 ${info.version}'),
      scrollable: true,
      content: SizedBox(
        width: 460,
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(t['about.what']),
          const SizedBox(height: 12),
          Text(t['about.privacy']),
          const SizedBox(height: 12),
          Text(t['about.independent'], style: Theme.of(c).textTheme.bodySmall),
        ]),
      ),
      actions: [
        TextButton(
          onPressed: () => launchUrl(Uri.parse(privacyUrl), mode: LaunchMode.externalApplication),
          child: Text(t['about.policy']),
        ),
        FilledButton(onPressed: () => Navigator.pop(c), child: Text(t['common.close'])),
      ],
    ),
  );
}
