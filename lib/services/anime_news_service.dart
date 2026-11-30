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

  // 🆕 ترويسة تعريف التطبيق لحل مشكلة الحظر
  static const Map<String, String> _headers = {
    'User-Agent': 'AnimeMemoryApp/1.0 (Flutter; Android)',
    'Content-Type': 'application/json',
    'Accept': 'application/json',
  };

  Future<String> getSource() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_sourceKey) ?? 'anilist';
  }

  Future<void> setSource(String source) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_sourceKey, source);
  }

  // 🆕 دالة اختبار محسنة لتعطيك سبب الفشل الحقيقي
  Future<String?> testSource(String source) async {
    try {
      final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
      const query = '''
      query(\$now: Int) {
        Page(page: 1, perPage: 1) {
          media(type: ANIME, status: NOT_YET_RELEASED, startDate_greater: \$now) {
            id
            title { romaji english native }
          }
        }
      }''';

      final res = await http.post(
        Uri.parse('https://graphql.anilist.co'),
        headers: _headers,
        body: jsonEncode({'query': query, 'variables': {'now': now}}),
      ).timeout(const Duration(seconds: 15));

      if (res.statusCode == 200) {
        return null; // نجاح
      } else if (res.statusCode == 403) {
        return 'مرفوض (403) - قد يكون IP التطبيق محظوراً مؤقتاً من Cloudflare';
      } else if (res.statusCode == 429) {
        return 'طلبات كثيرة (429) - انتظر دقيقة وحاول مجدداً';
      } else {
        return 'فشل الاتصال بكود: ${res.statusCode}';
      }
    } catch (e) {
      return 'تعذر الاتصال بالشبكة: $e';
    }
  }

  Future<List<Map<String, dynamic>>> _fetchAniList() async {
    final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    const query = '''
    query(\$now: Int) {
      Page(page: 1, perPage: 30) {
        media(type: ANIME, status: NOT_YET_RELEASED, sort: POPULARITY_DESC, startDate_greater: \$now) {
          id
          title { romaji english native }
          coverImage { large extraLarge }
          startDate { year month day }
          format episodes description
          genres studios(isMain: true) { nodes { name } }
          averageScore
        }
      }
    }''';

    final res = await http.post(
      Uri.parse('https://graphql.anilist.co'),
      headers: _headers, // 🆕 هنا تم إضافة الترويسة
      body: jsonEncode({'query': query, 'variables': {'now': now}}),
    ).timeout(const Duration(seconds: 25));

    if (res.statusCode != 200) return [];
    final data = jsonDecode(res.body)['data']['Page']['media'] as List? ?? [];

    return data.map((m) {
      final d = m['startDate'];
      final dateStr = (d != null && d['year'] != null)
          ? '${d['year']}-${d['month'].toString().padLeft(2, '0')}-${d['day'].toString().padLeft(2, '0')}'
          : null;
      return {
        'malId': m['id'],
        'title': m['title']['english'] ??
            m['title']['romaji'] ??
            m['title']['native'] ??
            'بدون اسم',
        'imageUrl': m['coverImage']['extraLarge'] ?? m['coverImage']['large'],
        'releaseDate': dateStr,
        'format': m['format'] ?? '',
        'episodes': m['episodes'] ?? 0,
        'genres': (m['genres'] as List?)?.join('، ') ?? '',
        'studios': (m['studios']['nodes'] as List?)
                ?.map((s) => s['name'])
                .join('، ') ??
            '',
        'synopsis': m['description'] ?? '',
        'score': (m['averageScore'] as num?)?.toDouble() != null
            ? (m['averageScore'] as num).toDouble() / 10
            : null,
      };
    }).toList();
  }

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

    return data.map((m) {
      final attr = m['attributes'] ?? {};
      String? dateStr;
      if (attr['startDate'] != null) {
        dateStr = attr['startDate'];
      }
      return {
        'malId': int.tryParse(m['id'] ?? '') ?? 0,
        'title': attr['canonicalTitle'] ??
            attr['titles']?['en'] ??
            attr['titles']?['en_jp'] ??
            'بدون اسم',
        'imageUrl':
            attr['posterImage']?['large'] ?? attr['posterImage']?['medium'],
        'releaseDate': dateStr,
        'format': attr['subtype']?.toString().toUpperCase() ?? '',
        'episodes': attr['episodeCount'] ?? 0,
        'genres': '',
        'studios': '',
        'synopsis': attr['synopsis'] ?? '',
        'score': (attr['averageRating'] as num?)?.toDouble() != null
            ? (attr['averageRating'] as num).toDouble() / 10
            : null,
      };
    }).toList();
  }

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
          error: 'فشل جلب الأخبار من جميع المصادر. تحقق من اتصالك أو جرّب لاحقاً.',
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

          onProgress(
            i + 1,
            total,
            'جلب ${i + 1}/$total',
            title,
          );

          String? imagePath;
          final imgUrl = item['imageUrl'] as String?;
          if (imgUrl != null && imgUrl.isNotEmpty) {
            try {
              final imgRes = await http
                  .get(Uri.parse(imgUrl), headers: {
                    'User-Agent': 'AnimeMemoryApp/1.0 (Flutter)',
                  })
                  .timeout(const Duration(seconds: 10));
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
            : (failed > 0
                ? '⚠️ $failed فشل'
                : 'لا يوجد جديد'),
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