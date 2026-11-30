import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/anime_news.dart';

class NewsFetchResult {
  final bool success;
  final int count;
  final int failed;
  final String? error;
  const NewsFetchResult({
    required this.success,
    required this.count,
    this.failed = 0,
    this.error,
  });
}

class AnimeNewsService {
  static const String _prefsKey = 'anime_news_data';
  static const String _lastFetchKey = 'anime_news_last_fetch';
  static const String _sourceKey = 'anime_news_source';

  static const Map<String, String> _headers = {
    'Content-Type': 'application/json',
    'Accept': 'application/json',
    'User-Agent': 'AnimeMemoryApp/1.0 (Flutter; Android)',
  };

  Future<String> getSource() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_sourceKey) ?? 'anilist';
  }

  Future<void> setSource(String source) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_sourceKey, source);
  }

  // ══════════════════════════════════════════════════════════════
  // اختبار مصدر — يُرجع null عند النجاح أو نص السبب عند الفشل
  // ══════════════════════════════════════════════════════════════
  Future<String?> testSource(String source) async {
    try {
      if (source == 'anilist') {
        const query = r'''
        query {
          Page(page: 1, perPage: 1) {
            media(type: ANIME, status: NOT_YET_RELEASED, sort: POPULARITY_DESC) {
              id
            }
          }
        }''';

        final res = await http
            .post(
              Uri.parse('https://graphql.anilist.co'),
              headers: _headers,
              body: jsonEncode({'query': query}),
            )
            .timeout(const Duration(seconds: 15));

        if (res.statusCode == 200) {
          // تحقق من وجود أخطاء GraphQL داخل الرد
          try {
            final data = jsonDecode(res.body);
            if (data['errors'] != null) {
              return 'رد GraphQL بأخطاء:\n${res.body}';
            }
          } catch (_) {}
          return null;
        }

        // عرض تفصيلي للخطأ
        return 'كود ${res.statusCode}\n${_truncate(res.body, 500)}';
      } else {
        final res = await http
            .get(
              Uri.parse(
                  'https://kitsu.app/api/edge/anime?filter[status]=upcoming&page[limit]=1'),
              headers: {
                'Accept': 'application/vnd.api+json',
                'User-Agent': 'AnimeMemoryApp/1.0 (Flutter)',
              },
            )
            .timeout(const Duration(seconds: 15));

        if (res.statusCode == 200) return null;
        return 'كود ${res.statusCode}\n${_truncate(res.body, 500)}';
      }
    } catch (e) {
      return 'خطأ شبكة: $e';
    }
  }

  String _truncate(String s, int max) =>
      s.length > max ? '${s.substring(0, max)}...' : s;

  // ══════════════════════════════════════════════════════════════
  // جلب من AniList — الاستعلام صحيح الآن (بدون isMain)
  // ══════════════════════════════════════════════════════════════
  Future<List<Map<String, dynamic>>> _fetchAniList() async {
    const query = r'''
    query($page: Int) {
      Page(page: $page, perPage: 25) {
        media(
          type: ANIME,
          status: NOT_YET_RELEASED,
          sort: POPULARITY_DESC,
          isAdult: false
        ) {
          id
          title { romaji english native }
          coverImage { large extraLarge }
          startDate { year month day }
          format
          episodes
          description
          genres
          studios { nodes { name } }
          averageScore
        }
      }
    }''';

    final allResults = <Map<String, dynamic>>[];

    for (int page = 1; page <= 2; page++) {
      try {
        final res = await http
            .post(
              Uri.parse('https://graphql.anilist.co'),
              headers: _headers,
              body: jsonEncode({
                'query': query,
                'variables': {'page': page},
              }),
            )
            .timeout(const Duration(seconds: 25));

        if (res.statusCode != 200) {
          print('AniList Error (page $page): ${res.statusCode} - ${res.body}');
          break;
        }

        final decoded = jsonDecode(res.body);
        if (decoded['errors'] != null) {
          print('AniList GraphQL Errors: ${decoded['errors']}');
          break;
        }

        final data = decoded['data']?['Page']?['media'] as List?;
        if (data == null || data.isEmpty) break;

        allResults.addAll(data.cast<Map<String, dynamic>>());

        if (page < 2) {
          await Future.delayed(const Duration(milliseconds: 600));
        }
      } catch (e) {
        print('AniList exception (page $page): $e');
        break;
      }
    }

    final result = <Map<String, dynamic>>[];
    for (final m in allResults) {
      try {
        final d = m['startDate'];
        if (d == null || d['year'] == null) continue;

        final y = d['year'] as int;
        final mo = (d['month'] as int?) ?? 1;
        final da = (d['day'] as int?) ?? 1;
        final dateStr =
            '$y-${mo.toString().padLeft(2, '0')}-${da.toString().padLeft(2, '0')}';

        final title = m['title'];
        final titleStr = (title is Map)
            ? (title['english'] ??
                title['romaji'] ??
                title['native'] ??
                'بدون اسم') as String
            : 'بدون اسم';

        final studiosNodes = m['studios']?['nodes'] as List?;
        final studiosStr = studiosNodes
                ?.map((s) => s['name'])
                .whereType<String>()
                .join('، ') ??
            '';

        result.add({
          'malId': m['id'],
          'title': titleStr,
          'imageUrl': m['coverImage']?['extraLarge'] ??
              m['coverImage']?['large'],
          'releaseDate': dateStr,
          'format': m['format'] ?? '',
          'episodes': m['episodes'] ?? 0,
          'genres': (m['genres'] as List?)?.join('، ') ?? '',
          'studios': studiosStr,
          'synopsis': m['description'] ?? '',
          'score': (m['averageScore'] as num?)?.toDouble() != null
              ? (m['averageScore'] as num).toDouble() / 10
              : null,
        });
      } catch (e) {
        print('AniList mapping error: $e');
      }
    }

    return result;
  }

  // ══════════════════════════════════════════════════════════════
  // جلب من Kitsu (احتياطي)
  // ══════════════════════════════════════════════════════════════
  Future<List<Map<String, dynamic>>> _fetchKitsu() async {
    final res = await http.get(
      Uri.parse(
          'https://kitsu.app/api/edge/anime?filter[status]=upcoming&page[limit]=30&sort=popularityRank'),
      headers: {
        'Accept': 'application/vnd.api+json',
        'User-Agent': 'AnimeMemoryApp/1.0 (Flutter)',
      },
    ).timeout(const Duration(seconds: 25));

    if (res.statusCode != 200) return [];
    final data = jsonDecode(res.body)['data'] as List? ?? [];

    final result = <Map<String, dynamic>>[];
    for (final m in data) {
      try {
        final attr = m['attributes'] as Map<String, dynamic>? ?? {};
        final dateStr = attr['startDate'] as String?;
        if (dateStr == null || dateStr.isEmpty) continue;

        final titles = attr['titles'] as Map<String, dynamic>?;
        result.add({
          'malId': int.tryParse(m['id']?.toString() ?? '') ?? 0,
          'title': attr['canonicalTitle'] ??
              titles?['en'] ??
              titles?['en_jp'] ??
              'بدون اسم',
          'imageUrl': attr['posterImage']?['large'] ??
              attr['posterImage']?['medium'],
          'releaseDate': dateStr,
          'format': attr['subtype']?.toString().toUpperCase() ?? '',
          'episodes': attr['episodeCount'] ?? 0,
          'genres': '',
          'studios': '',
          'synopsis': attr['synopsis'] ?? '',
          'score': (attr['averageRating'] as num?)?.toDouble() != null
              ? (attr['averageRating'] as num).toDouble() / 10
              : null,
        });
      } catch (_) {}
    }

    return result;
  }

  // ══════════════════════════════════════════════════════════════
  // الجلب الرئيسي
  // ══════════════════════════════════════════════════════════════
  Future<NewsFetchResult> fetchUpcoming({
    required void Function(
      int current,
      int total,
      String stage,
      String? title,
    ) onProgress,
    void Function(AnimeNews news)? onItemFetched,
    bool Function()? isCancelled,
  }) async {
    try {
      final source = await getSource();
      final sourceName = source == 'anilist' ? 'AniList' : 'Kitsu';

      onProgress(0, 0, 'جارٍ الاتصال بـ $sourceName...', null);

      List<Map<String, dynamic>> results = [];
      try {
        results =
            source == 'anilist' ? await _fetchAniList() : await _fetchKitsu();
      } catch (_) {}

      if (isCancelled?.call() == true) {
        return const NewsFetchResult(
          success: false,
          count: 0,
          error: 'تم الإلغاء',
        );
      }

      if (results.isEmpty) {
        final fallback = source == 'anilist' ? 'kitsu' : 'anilist';
        final fallbackName = fallback == 'anilist' ? 'AniList' : 'Kitsu';
        onProgress(
          0,
          0,
          'تعذر الاتصال بـ $sourceName، جارٍ تجربة $fallbackName...',
          null,
        );
        try {
          results = fallback == 'anilist'
              ? await _fetchAniList()
              : await _fetchKitsu();
        } catch (_) {}
      }

      if (results.isEmpty) {
        onProgress(0, 0, 'فشل الاتصال بجميع المصادر', null);
        return const NewsFetchResult(
          success: false,
          count: 0,
          error:
              'فشل جلب الأخبار من جميع المصادر. تحقق من اتصالك أو جرّب لاحقاً.',
        );
      }

      onProgress(0, results.length, 'تصفية الأنميات القادمة...', null);

      final now = DateTime.now();
      final filtered = <Map<String, dynamic>>[];
      for (final item in results) {
        final dateStr = item['releaseDate'] as String?;
        if (dateStr == null || dateStr.isEmpty) continue;
        try {
          final dt = DateTime.parse(dateStr);
          if (dt.isBefore(now)) continue;
          filtered.add(item);
        } catch (_) {}
      }

      filtered.sort((a, b) {
        try {
          final dA = DateTime.parse(a['releaseDate'] as String);
          final dB = DateTime.parse(b['releaseDate'] as String);
          return dA.compareTo(dB);
        } catch (_) {
          return 0;
        }
      });

      final total = filtered.length;

      if (total == 0) {
        return const NewsFetchResult(
          success: true,
          count: 0,
          error: 'لا توجد أنميات بمواعيد مؤكدة حالياً.',
        );
      }

      final savedNews = await loadNews();
      final existingIds = savedNews.map((n) => n.malId).toSet();

      final directory = await getApplicationDocumentsDirectory();
      final imagesDir = Directory('${directory.path}/anime_news_images');
      if (!await imagesDir.exists()) await imagesDir.create(recursive: true);

      int added = 0;
      int failed = 0;
      int skipped = 0;

      for (int i = 0; i < filtered.length; i++) {
        if (isCancelled?.call() == true) {
          onProgress(i, total, 'تم الإلغاء عند ${i}/${total}', null);
          return NewsFetchResult(
            success: false,
            count: added,
            failed: failed,
            error: 'تم الإلغاء',
          );
        }

        try {
          final item = filtered[i];
          final malId = item['malId'] as int;
          final title = item['title'] as String? ?? '';

          if (existingIds.contains(malId)) {
            skipped++;
            onProgress(
              i + 1,
              total,
              'موجود مسبقاً ($skipped تخطي)',
              title,
            );
            continue;
          }

          onProgress(i + 1, total, 'جلب ${i + 1}/$total', title);

          String? imagePath;
          final imgUrl = item['imageUrl'] as String?;
          if (imgUrl != null && imgUrl.isNotEmpty) {
            try {
              final imgRes = await http.get(
                Uri.parse(imgUrl),
                headers: {'User-Agent': 'AnimeMemoryApp/1.0 (Flutter)'},
              ).timeout(const Duration(seconds: 10));
              if (imgRes.statusCode == 200) {
                final path =
                    '${imagesDir.path}/news_${malId}_${DateTime.now().millisecondsSinceEpoch}.jpg';
                await File(path).writeAsBytes(imgRes.bodyBytes);
                imagePath = path;
              }
            } catch (_) {}
          }

          final news = AnimeNews(
            id: 'news_$malId',
            malId: malId,
            title: title,
            imageUrl: imgUrl,
            imagePath: imagePath,
            releaseDate: DateTime.parse(item['releaseDate']),
            format: item['format'] as String? ?? '',
            episodes: item['episodes'] as int? ?? 0,
            genres: item['genres'] as String? ?? '',
            studios: item['studios'] as String? ?? '',
            synopsis: (item['synopsis'] as String? ?? '')
                .replaceAll(RegExp(r'<[^>]*>'), ''),
            score: (item['score'] as num?)?.toDouble(),
            fetchedAt: DateTime.now(),
          );

          savedNews.add(news);
          existingIds.add(malId);
          added++;

          final prefs = await SharedPreferences.getInstance();
          await prefs.setString(
            _prefsKey,
            jsonEncode(savedNews.map((n) => n.toJson()).toList()),
          );
          onItemFetched?.call(news);

          if (i < filtered.length - 1) {
            await Future.delayed(const Duration(milliseconds: 150));
          }
        } catch (_) {
          failed++;
        }
      }

      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_lastFetchKey, DateTime.now().toIso8601String());

      onProgress(
        total,
        total,
        added > 0
            ? '✅ اكتمل: $added جديد${failed > 0 ? " • $failed فشل" : ""}'
            : (failed > 0 ? '⚠️ $failed فشل' : 'لا يوجد جديد'),
        null,
      );

      return NewsFetchResult(
        success: true,
        count: added,
        failed: failed,
      );
    } catch (e) {
      onProgress(0, 0, 'خطأ: $e', null);
      return NewsFetchResult(
        success: false,
        count: 0,
        error: e.toString(),
      );
    }
  }

  Future<List<AnimeNews>> loadNews() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_prefsKey);
    if (raw == null) return [];
    try {
      return (jsonDecode(raw) as List)
          .map((e) => AnimeNews.fromJson(Map<String, dynamic>.from(e)))
          .toList();
    } catch (_) {
      return [];
    }
  }

  Future<DateTime?> getLastFetch() async {
    final prefs = await SharedPreferences.getInstance();
    final str = prefs.getString(_lastFetchKey);
    return str != null ? DateTime.tryParse(str) : null;
  }

  Future<int> clearNews() async {
    final existing = await loadNews();
    for (final n in existing) {
      if (n.imagePath != null && n.imagePath!.isNotEmpty) {
        try {
          final f = File(n.imagePath!);
          if (await f.exists()) await f.delete();
        } catch (_) {}
      }
    }
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_prefsKey);
    await prefs.remove(_lastFetchKey);
    return existing.length;
  }
}