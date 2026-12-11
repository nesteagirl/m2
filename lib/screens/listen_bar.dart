import 'package:flutter/material.dart';

import '../l10n/strings.dart';
import '../services/speaker.dart';

/// "Listen" button on a paper's details: reads the abstract aloud.
class ListenButton extends StatelessWidget {
  const ListenButton({super.key, required this.docId});
  final String docId;

  @override
  Widget build(BuildContext context) {
    final t = Strings.of(context);
    return OutlinedButton.icon(
      key: const Key('listen'),
      onPressed: () => Speaker.instance.play(docId, ListenWhat.abstract, uiLang: t.lang),
      icon: const Icon(Icons.headphones),
      label: Text(t['listen.title']),
    );
  }
}

/// "Listen" button in the reader: reads the whole article aloud (from where it last stopped).
class ListenArticleButton extends StatelessWidget {
  const ListenArticleButton({super.key, required this.docId});
  final String docId;

  @override
  Widget build(BuildContext context) {
    final t = Strings.of(context);
    return TextButton.icon(
      key: const Key('listen-article'),
      onPressed: () => Speaker.instance.play(docId, ListenWhat.article, uiLang: t.lang),
      icon: const Icon(Icons.headphones),
      label: Text(t['listen.title']),
    );
  }
}

/// Play / pause / skip / speed / stop, shown while a paper is being read aloud.
class ListenBar extends StatelessWidget {
  const ListenBar({super.key, required this.docId});
  final String docId;

  @override
  Widget build(BuildContext context) {
    final t = Strings.of(context);
    final s = Speaker.instance;
    return ListenableBuilder(
      listenable: s,
      builder: (context, _) {
        if (!s.isActive(docId)) return const SizedBox();
        final theme = Theme.of(context);
        final label = s.what == ListenWhat.abstract ? t['listen.abstract'] : t['listen.article'];
        return Material(
          color: theme.colorScheme.secondaryContainer,
          borderRadius: BorderRadius.circular(12),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            child: s.problem != null
                ? Row(
                    children: [
                      const SizedBox(width: 8),
                      Expanded(child: Text(t['listen.${s.problem}'])),
                      IconButton(tooltip: t['common.close'], icon: const Icon(Icons.close), onPressed: s.stop),
                    ],
                  )
                : Row(
                    children: [
                      IconButton(
                        tooltip: t['listen.back'],
                        icon: const Icon(Icons.fast_rewind),
                        onPressed: () => s.skip(-1, t.lang),
                      ),
                      IconButton.filled(
                        key: const Key('listen-play'),
                        tooltip: s.playing ? t['listen.pause'] : t['listen.play'],
                        icon: Icon(s.playing ? Icons.pause : Icons.play_arrow),
                        onPressed: () => s.playing ? s.pause() : s.resume(t.lang),
                      ),
                      IconButton(
                        tooltip: t['listen.forward'],
                        icon: const Icon(Icons.fast_forward),
                        onPressed: () => s.skip(1, t.lang),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(label, style: theme.textTheme.labelLarge),
                            const SizedBox(height: 4),
                            LinearProgressIndicator(value: s.parts.isEmpty ? 0 : s.index / s.parts.length),
                          ],
                        ),
                      ),
                      PopupMenuButton<double>(
                        tooltip: t['listen.speed'],
                        initialValue: s.rate,
                        onSelected: (r) => s.setRate(r, t.lang),
                        itemBuilder: (_) => [
                          for (final r in Speaker.rates) PopupMenuItem(value: r, child: Text('${r}x')),
                        ],
                        child: Padding(padding: const EdgeInsets.all(8), child: Text('${s.rate}x')),
                      ),
                      IconButton(tooltip: t['listen.stop'], icon: const Icon(Icons.stop), onPressed: s.stop),
                    ],
                  ),
          ),
        );
      },
    );
  }
}
