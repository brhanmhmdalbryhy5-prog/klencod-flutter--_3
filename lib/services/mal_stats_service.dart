
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../models/mal_stats.dart';

class MalStatsService {
  static const String _prefsKey = 'mal_stats_cache_v1';
  static const String _apiUrl = 'https://graphql.anilist.co';

  static const Map<String, String> _headers = {
    'Content-Type': 'application/json',
    'Accept': 'application/json',
    'User-Agent': 'AnimeMemoryApp/1.0 (Flutter; Android)',
  };

  static const String _query = r'''
  query($id: Int, $idMal: Int, $search: String) {
    Media(id: $id, idMal: $idMal, search: $search, type: ANIME) {
      id
      idMal
      title { romaji english native }
      rankings {
        rank
        type
        allTime
        year
        season
      }
      popularity
      favourites
      meanScore
      averageScore
      stats {
        scoreDistribution {
          score
          amount
        }
        statusDistribution {
          status
          amount
        }
      }
    }
  }''';

  // ذاكرة مؤقتة
  static final Map<String, MalStats> _memoryCache = {};

  // ══════════════════════════════════════════════════════════════
  // جلب الإحصائيات
  // ══════════════════════════════════════════════════════════════
  Future<MalStats?> fetchStats({
    required String title,
    int? aniListId,
    int? malId,
    bool forceRefresh = false,
  }) async {
    final key = _cacheKey(title, aniListId, malId);

    // 1) كاش الذاكرة
    if (!forceRefresh) {
      final memCached = _memoryCache[key];
      if (memCached != null && !memCached.isStale()) {
        return memCached;
      }
    }

    // 2) كاش القرص
    MalStats? diskCached;

    if (!forceRefresh) {
      diskCached = await _loadFromDisk(key);

      if (diskCached != null && !diskCached.isStale()) {
        _memoryCache[key] = diskCached;
        return diskCached;
      }
    }

    // 3) جلب من الإنترنت
    try {
      final fresh = await _fetchFromAniList(
        title: title,
        aniListId: aniListId,
        malId: malId,
      );

      if (fresh != null) {
        _memoryCache[key] = fresh;
        await _saveToDisk(key, fresh);
        return fresh;
      }
    } catch (_) {}

    // 4) إرجاع الكاش القديم عند فشل الشبكة
    if (diskCached != null) return diskCached;

    return null;
  }

  // ══════════════════════════════════════════════════════════════
  // جلب من AniList (يجرّب عدة طرق)
  // ══════════════════════════════════════════════════════════════
  Future<MalStats?> _fetchFromAniList({
    required String title,
    int? aniListId,
    int? malId,
  }) async {
    final attempts = <Map<String, dynamic>>[];

    if (malId != null) {
      attempts.add({'idMal': malId});
    }

    if (aniListId != null) {
      attempts.add({'id': aniListId});
    }

    if (title.trim().isNotEmpty) {
      attempts.add({'search': title.trim()});
    }

    for (final vars in attempts) {
      try {
        final result = await _callGraphQL(vars);

        if (result != null) return result;
      } catch (_) {
        continue;
      }
    }

    return null;
  }

  Future<MalStats?> _callGraphQL(
    Map<String, dynamic> vars,
  ) async {
    final res = await http
        .post(
          Uri.parse(_apiUrl),
          headers: _headers,
          body: jsonEncode({
            'query': _query,
            'variables': vars,
          }),
        )
        .timeout(const Duration(seconds: 25));

    if (res.statusCode != 200) return null;

    final decoded = jsonDecode(res.body);

    if (decoded['errors'] != null) return null;

    final media = decoded['data']?['Media'];

    if (media == null) return null;

    return _parseMedia(media);
  }

  MalStats? _parseMedia(Map<String, dynamic> media) {
    try {
      // العنوان
      final titleMap = media['title'] as Map?;

      final title = (titleMap?['english'] ??
              titleMap?['romaji'] ??
              titleMap?['native'] ??
              '') as String;

      // الترتيبات
      int? rankedRank;
      int? rankedYear;
      int? popularRank;
      int? ratedRank;

      final rankings = media['rankings'] as List?;

      if (rankings != null) {
        for (final r in rankings) {
          final rank = (r['rank'] as num?)?.toInt();
          final type = r['type']?.toString();

          if (rank == null) continue;

          if (type == 'RANKED') {
            rankedRank = rank;
            rankedYear = (r['year'] as num?)?.toInt();
          } else if (type == 'POPULAR') {
            popularRank = rank;
          } else if (type == 'RATED') {
            ratedRank = rank;
          }
        }
      }

      // التوزيعات
      final stats = media['stats'] as Map?;

      // توزيع التقييمات (10, 20, ..., 100)
      final scoreList = List<int>.filled(10, 0);

      final rawScores = stats?['scoreDistribution'] as List?;

      if (rawScores != null) {
        for (final s in rawScores) {
          final score = (s['score'] as num?)?.toInt() ?? 0;
          final amount = (s['amount'] as num?)?.toInt() ?? 0;

          // score: 10..100 → index 0..9
          final idx = ((score / 10).clamp(1, 10) - 1).toInt();

          if (idx >= 0 && idx < 10) {
            scoreList[idx] = amount;
          }
        }
      }

      // توزيع الحالات
      final statusMap = <String, int>{};

      final rawStatuses = stats?['statusDistribution'] as List?;

      if (rawStatuses != null) {
        for (final s in rawStatuses) {
          final status = s['status']?.toString() ?? '';
          final amount = (s['amount'] as num?)?.toInt() ?? 0;

          if (status.isNotEmpty) {
            statusMap[status] = amount;
          }
        }
      }

      return MalStats(
        aniListId: (media['id'] as num?)?.toInt(),
        malId: (media['idMal'] as num?)?.toInt(),
        title: title,
        rankedRank: rankedRank,
        rankedYear: rankedYear,
        popularRank: popularRank,
        ratedRank: ratedRank,
        popularity: (media['popularity'] as num?)?.toInt(),
        favourites: (media['favourites'] as num?)?.toInt(),
        meanScore: (media['meanScore'] as num?)?.toDouble(),
        averageScore: (media['averageScore'] as num?)?.toDouble(),
        scoreDistribution: scoreList,
        statusDistribution: statusMap,
        cachedAt: DateTime.now(),
      );
    } catch (_) {
      return null;
    }
  }

  // ══════════════════════════════════════════════════════════════
  // الكاش
  // ══════════════════════════════════════════════════════════════
  String _cacheKey(
    String title,
    int? aniListId,
    int? malId,
  ) {
    if (malId != null) return 'm$malId';
    if (aniListId != null) return 'a$aniListId';

    return 't${title.trim().toLowerCase().hashCode}';
  }

  Future<MalStats?> _loadFromDisk(String key) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString('$_prefsKey:$key');

      if (raw == null) return null;

      return MalStats.fromJson(
        Map<String, dynamic>.from(jsonDecode(raw) as Map),
      );
    } catch (_) {
      return null;
    }
  }

  Future<void> _saveToDisk(
    String key,
    MalStats stats,
  ) async {
    try {
      final prefs = await SharedPreferences.getInstance();

      await prefs.setString(
        '$_prefsKey:$key',
        jsonEncode(stats.toJson()),
      );
    } catch (_) {}
  }

  Future<void> clearCache() async {
    _memoryCache.clear();

    try {
      final prefs = await SharedPreferences.getInstance();

      final keys = prefs
          .getKeys()
          .where((k) => k.startsWith(_prefsKey));

      for (final k in keys) {
        await prefs.remove(k);
      }
    } catch (_) {}
  }
}
