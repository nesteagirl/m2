import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_tts/flutter_tts.dart';

import '../data/db.dart';
import '../data/sync.dart';

enum ListenWhat { abstract, article }

/// Reads a paper's abstract or whole article aloud with the tablet's own speech engine (Google's on
/// Android, Apple's on iOS). Works with no connection once the engine's voices are on the tablet;
/// nothing is sent anywhere. Remembers where it stopped for each paper.
class Speaker extends ChangeNotifier {
  Speaker._();
  static final instance = Speaker._();

  final _tts = FlutterTts();
  bool _ready = false;

  String? docId;
  ListenWhat? what;
  List<String> parts = const [];
  int index = 0;
  bool playing = false;
  String? problem; // 'noText' | 'noVoice'
  double get rate => double.tryParse(Db.instance.meta('listen_rate') ?? '') ?? 1.0;
  int _run = 0;

  static const rates = [0.75, 1.0, 1.25, 1.5, 1.75, 2.0];

  Future<void> _init() async {
    if (_ready) return;
    _ready = true;
    if (Platform.isAndroid) {
      // Prefer Google's engine when it is installed; otherwise the tablet's default.
      final engines = ((await _tts.getEngines) as List?)?.cast<String>() ?? const [];
      if (engines.contains('com.google.android.tts')) await _tts.setEngine('com.google.android.tts');
    } else if (Platform.isIOS) {
      await _tts.setSharedInstance(true);
      await _tts.setIosAudioCategory(IosTextToSpeechAudioCategory.playback, [
        IosTextToSpeechAudioCategoryOptions.mixWithOthers,
      ]);
    }
    await _tts.awaitSpeakCompletion(true);
  }

  bool isActive(String id) => docId == id;

  /// Starts (or resumes where it stopped) reading the abstract or the whole article.
  Future<void> play(String id, ListenWhat w, {required String uiLang}) async {
    await _init();
    if (docId != id || what != w) {
      await stop();
      final text = await _text(id, w);
      docId = id;
      what = w;
      problem = null;
      if (text.trim().isEmpty) {
        parts = const [];
        problem = 'noText';
        notifyListeners();
        return;
      }
      parts = split(text);
      index = (int.tryParse(Db.instance.meta(_key) ?? '') ?? 0).clamp(0, parts.length - 1);
      final lang = language(text, uiLang);
      if (Platform.isAndroid && (await _tts.isLanguageAvailable(lang)) != true) {
        problem = 'noVoice';
        notifyListeners();
        return;
      }
      await _tts.setLanguage(lang);
    }
    playing = true;
    notifyListeners();
    final run = ++_run;
    while (playing && run == _run && index < parts.length) {
      // Android and iOS treat 0.5 as normal speed.
      await _tts.setSpeechRate((rate * 0.5).clamp(0.1, 1.0));
      final started = DateTime.now();
      await _tts.speak(parts[index]);
      if (kDebugMode) debugPrint('M2 listen: part ${index + 1}/${parts.length} spoken in ${DateTime.now().difference(started).inSeconds}s (playing $playing)');
      if (!playing || run != _run) return;
      index++;
      Db.instance.setMeta(_key, '$index');
      notifyListeners();
    }
    if (index >= parts.length && run == _run) {
      playing = false;
      index = 0;
      Db.instance.setMeta(_key, null);
      notifyListeners();
    }
  }

  String get _key => 'listen:$docId:${what?.name}';

  Future<void> pause() async {
    playing = false;
    _run++;
    await _tts.stop();
    notifyListeners();
  }

  Future<void> resume(String uiLang) => play(docId!, what!, uiLang: uiLang);

  Future<void> stop() async {
    playing = false;
    _run++;
    await _tts.stop();
    docId = null;
    what = null;
    parts = const [];
    index = 0;
    problem = null;
    notifyListeners();
  }

  /// Back or forward one part (a few sentences).
  Future<void> skip(int by, String uiLang) async {
    if (parts.isEmpty) return;
    final wasPlaying = playing;
    await pause();
    index = (index + by).clamp(0, parts.length - 1);
    Db.instance.setMeta(_key, '$index');
    notifyListeners();
    if (wasPlaying) await resume(uiLang);
  }

  Future<void> setRate(double r, String uiLang) async {
    Db.instance.setMeta('listen_rate', r == 1.0 ? null : '$r');
    if (playing) {
      await pause();
      await resume(uiLang);
    } else {
      notifyListeners();
    }
  }

  Future<String> _text(String id, ListenWhat w) async {
    final d = Db.instance.document(id);
    if (w == ListenWhat.abstract) return [d?['title'], d?['abstract']].whereType<String>().join('. ');
    var pages = Db.instance.pageTexts(id);
    if (pages.every((p) => p.trim().isEmpty)) {
      // Downloaded but not read yet: read its text now.
      final f = Db.instance.files(id).where((f) => f['local_path'] != null).firstOrNull;
      if (f != null) {
        await Sync.instance.indexFile(f);
        pages = Db.instance.pageTexts(id);
      }
    }
    final body = articleText(pages);
    final title = (d?['title'] as String?)?.trim();
    return title == null || title.isEmpty || body.isEmpty ? body : '$title. $body';
  }

  /// The article's text made fit for listening: starts at the Abstract (or Introduction) so the
  /// publisher's cover page, download notices and copyright lines are skipped; page numbers and
  /// headers or footers repeated on many pages are left out; words split across lines are
  /// rejoined; and the reference list at the end is left out.
  static String articleText(List<String> pages) {
    String key(String l) => l.trim().toLowerCase().replaceAll(RegExp(r'\d+'), '#');
    final seen = <String, int>{};
    for (final p in pages) {
      for (final k in p.split('\n').map(key).where((k) => k.isNotEmpty).toSet()) {
        seen[k] = (seen[k] ?? 0) + 1;
      }
    }
    final repeatAt = pages.length >= 4 ? (pages.length * 0.3).ceil().clamp(3, 1 << 30) : 1 << 30;
    final pageNumber = RegExp(r'^\s*(page\s*)?\d{1,4}(\s*(of|/)\s*\d{1,4})?\s*$', caseSensitive: false);
    var t = pages
        .map((p) => p
            .split('\n')
            .where((l) => !pageNumber.hasMatch(l))
            .where((l) => l.trim().length > 120 || (seen[key(l)] ?? 0) < repeatAt)
            .join('\n'))
        .join('\n');
    final refs = RegExp(r'\n\s*(References|REFERENCES|Bibliography|BIBLIOGRAPHY|Works Cited|参考文献|參考文獻)\s*\n');
    final last = refs.allMatches(t).lastOrNull;
    if (last != null && last.start > t.length * 0.4) t = t.substring(0, last.start);
    // Start at the Abstract, else the Introduction, if found early in the text.
    for (final heading in [
      RegExp(r'(^|\n)\s*(Abstract|ABSTRACT|Summary|SUMMARY|摘要)\b'),
      // The Introduction only as a heading on its own line (not the word inside a sentence).
      RegExp(r'(^|\n)\s*(\d\.?\s*|I\.\s*)?(Introduction|INTRODUCTION|引言|前言)\s*(\n|$)'),
    ]) {
      final m = heading.firstMatch(t);
      if (m != null && m.start < t.length * 0.3) {
        t = t.substring(m.start);
        break;
      }
    }
    t = t.replaceAllMapped(RegExp(r'(\w)-\n(\w)'), (m) => '${m[1]}${m[2]}');
    t = t.replaceAll(RegExp(r'\s*\n\s*'), ' ').replaceAll(RegExp(r'[ \t]+'), ' ');
    return t.trim();
  }

  /// Splits text into parts of whole sentences, short enough for the speech engine.
  static List<String> split(String text, {int max = 900}) {
    final sentences = RegExp(r'[^.!?。！？]+[.!?。！？]*\s*').allMatches(text).map((m) => m[0]!).toList();
    final out = <String>[];
    var cur = StringBuffer();
    for (var s in sentences) {
      while (s.length > max) {
        if (cur.isNotEmpty) {
          out.add(cur.toString().trim());
          cur = StringBuffer();
        }
        out.add(s.substring(0, max).trim());
        s = s.substring(max);
      }
      if (cur.length + s.length > max && cur.isNotEmpty) {
        out.add(cur.toString().trim());
        cur = StringBuffer();
      }
      cur.write(s);
    }
    if (cur.toString().trim().isNotEmpty) out.add(cur.toString().trim());
    return out.where((p) => p.isNotEmpty).toList();
  }

  /// Chinese text is read with a Chinese voice (Traditional when M2 is in Traditional Chinese).
  static String language(String text, String uiLang) {
    final sample = text.length > 4000 ? text.substring(0, 4000) : text;
    final cjk = RegExp(r'[一-鿿]').allMatches(sample).length;
    if (cjk > sample.length * 0.2) return uiLang == 'zhHant' ? 'zh-TW' : 'zh-CN';
    return 'en-US';
  }
}
