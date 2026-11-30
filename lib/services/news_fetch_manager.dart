import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/anime_news.dart';
import 'anime_news_service.dart';

// ══════════════════════════════════════════════════════════════
// حالة التقدم الذكية
// ══════════════════════════════════════════════════════════════
class NewsProgress {
  final bool running;
  final bool done;
  final int current;
  final int total;
  final int added;
  final int failed;
  final int skipped;
  final String stage;
  final String? currentTitle;
  final DateTime startedAt;
  final DateTime? finishedAt;
  final List<String> errors;

  const NewsProgress({
    required this.running,
    required this.done,
    required this.current,
    required this.total,
    required this.added,
    required this.failed,
    required this.skipped,
    required this.stage,
    this.currentTitle,
    required this.startedAt,
    this.finishedAt,
    this.errors = const [],
  });

  factory NewsProgress.idle() => NewsProgress(
        running: false,
        done: false,
        current: 0,
        total: 0,
        added: 0,
        failed: 0,
        skipped: 0,
        stage: 'جاهز للبدء',
        startedAt: DateTime.now(),
      );

  double get percent => total > 0 ? (current / total).clamp(0.0, 1.0) : 0;

  Duration get elapsed =>
      (finishedAt ?? DateTime.now()).difference(startedAt);

  Duration get eta {
    if (current == 0 || total == 0 || done) return Duration.zero;
    final perItem = elapsed.inMilliseconds / current;
    final remaining = (total - current) * perItem;
    return Duration(milliseconds: remaining.toInt());
  }

  double get speed => elapsed.inSeconds > 0
      ? current / elapsed.inSeconds
      : 0.0;

  double get successRate {
    final processed = added + failed;
    if (processed == 0) return 0;
    return (added / processed) * 100;
  }

  NewsProgress copyWith({
    bool? running,
    bool? done,
    int? current,
    int? total,
    int? added,
    int? failed,
    int? skipped,
    String? stage,
    String? currentTitle,
    DateTime? finishedAt,
    List<String>? errors,
  }) {
    return NewsProgress(
      running: running ?? this.running,
      done: done ?? this.done,
      current: current ?? this.current,
      total: total ?? this.total,
      added: added ?? this.added,
      failed: failed ?? this.failed,
      skipped: skipped ?? this.skipped,
      stage: stage ?? this.stage,
      currentTitle: currentTitle ?? this.currentTitle,
      startedAt: startedAt,
      finishedAt: finishedAt ?? this.finishedAt,
      errors: errors ?? this.errors,
    );
  }

  Map<String, dynamic> toJson() => {
        'running': running,
        'done': done,
        'current': current,
        'total': total,
        'added': added,
        'failed': failed,
        'skipped': skipped,
        'stage': stage,
        'currentTitle': currentTitle,
        'startedAt': startedAt.toIso8601String(),
        'finishedAt': finishedAt?.toIso8601String(),
        'errors': errors,
      };

  factory NewsProgress.fromJson(Map<String, dynamic> json) => NewsProgress(
        running: json['running'] as bool? ?? false,
        done: json['done'] as bool? ?? false,
        current: json['current'] as int? ?? 0,
        total: json['total'] as int? ?? 0,
        added: json['added'] as int? ?? 0,
        failed: json['failed'] as int? ?? 0,
        skipped: json['skipped'] as int? ?? 0,
        stage: json['stage'] as String? ?? '',
        currentTitle: json['currentTitle'] as String?,
        startedAt:
            DateTime.tryParse(json['startedAt'] as String? ?? '') ??
                DateTime.now(),
        finishedAt: json['finishedAt'] != null
            ? DateTime.tryParse(json['finishedAt'] as String)
            : null,
        errors: (json['errors'] as List?)?.cast<String>() ?? [],
      );
}

// ══════════════════════════════════════════════════════════════
// Manager (Singleton)
// ══════════════════════════════════════════════════════════════
class NewsFetchManager {
  static final NewsFetchManager _instance = NewsFetchManager._internal();
  factory NewsFetchManager() => _instance;
  NewsFetchManager._internal();

  static const String _progressKey = 'news_fetch_progress';

  final ValueNotifier<NewsProgress?> progress =
      ValueNotifier<NewsProgress?>(null);

  bool _isRunning = false;
  bool _cancelRequested = false;

  bool get isRunning => _isRunning;

  // ══════════════════════════════════════════════════════════
  // تحميل الحالة المحفوظة (عند فتح التطبيق)
  // ══════════════════════════════════════════════════════════
  Future<void> restoreIfAny() async {
    if (_isRunning) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_progressKey);
      if (raw == null) return;
      final json = jsonDecode(raw) as Map<String, dynamic>;
      final saved = NewsProgress.fromJson(json);

      // إذا كانت لا تزال "قيد التشغيل" لكن التطبيق أُغلق → علّمها كـ "متوقفة"
      if (saved.running && !saved.done) {
        progress.value = saved.copyWith(
          running: false,
          done: false,
          stage: 'توقفت العملية السابقة (أغلق التطبيق)',
        );
      } else {
        progress.value = saved;
      }
    } catch (_) {}
  }

  Future<void> _persist() async {
    try {
      final p = progress.value;
      if (p == null) return;
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_progressKey, jsonEncode(p.toJson()));
    } catch (_) {}
  }

  // ══════════════════════════════════════════════════════════
  // بدء الجلب (fire-and-forget - لا تنتظره)
  // ══════════════════════════════════════════════════════════
  void start() {
    if (_isRunning) return;
    _isRunning = true;
    _cancelRequested = false;

    progress.value = NewsProgress(
      running: true,
      done: false,
      current: 0,
      total: 0,
      added: 0,
      failed: 0,
      skipped: 0,
      stage: 'جارٍ الاتصال بالمصدر...',
      startedAt: DateTime.now(),
    );
    _persist();

    // لا ننتظر - العملية تكمل في الخلفية
    _run();
  }

  void cancel() {
    if (!_isRunning) return;
    _cancelRequested = true;
    final p = progress.value;
    if (p != null) {
      progress.value = p.copyWith(stage: 'جارٍ الإلغاء...');
    }
  }

  Future<void> _run() async {
    try {
      final result = await AnimeNewsService().fetchUpcoming(
        onProgress: (current, total, stage, title) {
          if (_cancelRequested) return;
          final p = progress.value;
          if (p == null) return;
          progress.value = p.copyWith(
            current: current,
            total: total,
            stage: stage,
            currentTitle: title,
          );
        },
        onItemFetched: (AnimeNews news) {
          final p = progress.value;
          if (p == null) return;
          progress.value = p.copyWith(added: p.added + 1);
          _persist();
        },
        isCancelled: () => _cancelRequested,
      );

      final p = progress.value;
      if (p != null) {
        final cancelled = _cancelRequested;
        progress.value = p.copyWith(
          running: false,
          done: true,
          finishedAt: DateTime.now(),
          added: result.count > 0 ? result.count : p.added,
          failed: result.failed,
          stage: cancelled
              ? 'تم الإلغاء'
              : (result.success
                  ? '✅ اكتمل بنجاح'
                  : '❌ ${result.error ?? 'فشل'}'),
        );
      }
    } catch (e) {
      final p = progress.value;
      if (p != null) {
        progress.value = p.copyWith(
          running: false,
          done: true,
          finishedAt: DateTime.now(),
          stage: '❌ خطأ: $e',
          errors: [...p.errors, e.toString()],
        );
      }
    } finally {
      _isRunning = false;
      await _persist();
    }
  }

  Future<void> clearState() async {
    progress.value = null;
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_progressKey);
  }
}