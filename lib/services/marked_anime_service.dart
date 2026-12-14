import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../models/anime_news.dart';
import '../models/marked_anime.dart';

class MarkedAnimeService {
  static const String _key = 'marked_animes';

  Future<List<MarkedAnime>> getAll() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final json = prefs.getString(_key);
      if (json == null || json.isEmpty) return [];
      final list = jsonDecode(json) as List;
      return list
          .map((e) =>
              MarkedAnime.fromJson(Map<String, dynamic>.from(e)))
          .toList();
    } catch (_) {
      return [];
    }
  }

  Future<void> _save(List<MarkedAnime> list) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
        _key, jsonEncode(list.map((e) => e.toJson()).toList()));
  }

  Future<bool> isMarked(int malId) async {
    final list = await getAll();
    return list.any((m) => m.malId == malId);
  }

  Future<void> markAnime(AnimeNews news) async {
    final list = await getAll();
    if (list.any((m) => m.malId == news.malId)) return;

    list.add(MarkedAnime(
      malId: news.malId,
      title: news.title,
      arabicTitle: news.arabicTitle,
      imageUrl: news.imageUrl,
      imagePath: news.imagePath,
      releaseDate: news.releaseDate,
      markedAt: DateTime.now(),
    ));
    await _save(list);
  }

  Future<void> unmarkAnime(int malId) async {
    final list = await getAll();
    list.removeWhere((m) => m.malId == malId);
    await _save(list);
  }

  /// يعيد العناصر التي نزلت ولم يُشعَر بها بعد
  Future<List<MarkedAnime>> getNewlyReleased() async {
    final list = await getAll();
    return list
        .where((m) => m.isReleased && !m.isNotified)
        .toList();
  }

  Future<void> markAsNotified(int malId) async {
    final list = await getAll();
    final idx = list.indexWhere((m) => m.malId == malId);
    if (idx == -1) return;
    list[idx] = list[idx].copyWith(notifiedAt: DateTime.now());
    await _save(list);
  }

  Future<void> markAllAsNotified(List<int> malIds) async {
    final list = await getAll();
    final now = DateTime.now();
    for (int i = 0; i < list.length; i++) {
      if (malIds.contains(list[i].malId) && !list[i].isNotified) {
        list[i] = list[i].copyWith(notifiedAt: now);
      }
    }
    await _save(list);
  }

  Future<int> getMarkedCount() async => (await getAll()).length;

  /// 🆕 إذا تغيّر موعد النزول في مصدر الأخبار، نُحدّث التاريخ
  Future<void> syncWithLatestNews(List<AnimeNews> news) async {
    final list = await getAll();
    if (list.isEmpty) return;

    bool changed = false;
    for (int i = 0; i < list.length; i++) {
      final idx =
          news.indexWhere((n) => n.malId == list[i].malId);
      if (idx == -1) continue;

      final latest = news[idx];
      if (latest.releaseDate != list[i].releaseDate) {
        list[i] =
            list[i].copyWith(releaseDate: latest.releaseDate);
        changed = true;
      }
      // تحديث الصورة إذا كانت ناقصة
      if (list[i].imagePath == null &&
          latest.imagePath != null) {
        list[i] = list[i].copyWith(imagePath: latest.imagePath);
        changed = true;
      }
    }

    if (changed) await _save(list);
  }
}