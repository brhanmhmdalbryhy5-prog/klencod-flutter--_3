import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/watchlist_item.dart';
import 'translation_service.dart';

class WatchlistService {
  static const String _prefsKey = 'watchlist_items_v1';
  static const String _imageFolder = 'anime_watchlist_images';

  static const Map<String, String> _headers = {
    'Content-Type': 'application/json',
    'Accept': 'application/json',
    'User-Agent': 'AnimeMemoryApp/1.0 (Flutter; Android)',
  };

  // ══════════════════════════════════════════════════════════════
  // CRUD
  // ══════════════════════════════════════════════════════════════
  Future<List<WatchlistItem>> load() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_prefsKey);
    if (raw == null) return [];
    try {
      return (jsonDecode(raw) as List)
          .map((e) => WatchlistItem.fromJson(Map<String, dynamic>.from(e)))
          .toList();
    } catch (_) {
      return [];
    }
  }

  Future<void> save(List<WatchlistItem> items) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
        _prefsKey, jsonEncode(items.map((i) => i.toJson()).toList()));
  }

  Future<void> add(WatchlistItem item) async {
    final items = await load();
    items.add(item);
    await save(items);
  }

  Future<void> update(WatchlistItem item) async {
    final items = await load();
    final idx = items.indexWhere((i) => i.id == item.id);
    if (idx != -1) {
      items[idx] = item;
      await save(items);
    }
  }

  Future<void> remove(String id) async {
    final items = await load();
    final item = items.firstWhere((i) => i.id == id,
        orElse: () => WatchlistItem(id: '', title: '', addedAt: DateTime.now()));
    items.removeWhere((i) => i.id == id);
    await save(items);
    // حذف الصور المحلية
    if (item.id.isNotEmpty) {
      await _deleteImage(item.imagePath);
      await _deleteImage(item.bannerPath);
      await _deleteImage(item.youtubeThumbPath);
    }
  }

  // ══════════════════════════════════════════════════════════════
  // البحث في AniList
  // ══════════════════════════════════════════════════════════════
  Future<List<Map<String, dynamic>>> searchAniList(String query) async {
    if (query.trim().isEmpty) return [];

    const gql = r'''
    query($search: String) {
      Page(page: 1, perPage: 10) {
        media(type: ANIME, search: $search, sort: SEARCH_MATCH) {
          id
          title { romaji english native }
          coverImage { extraLarge large }
          bannerImage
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

    try {
      final res = await http
          .post(
            Uri.parse('https://graphql.anilist.co'),
            headers: _headers,
            body: jsonEncode({
              'query': gql,
              'variables': {'search': query.trim()},
            }),
          )
          .timeout(const Duration(seconds: 25));

      if (res.statusCode != 200) {
        print('AniList search error: ${res.statusCode} ${res.body}');
        return [];
      }

      final data = jsonDecode(res.body)['data']?['Page']?['media'] as List?;
      if (data == null) return [];

      return data.cast<Map<String, dynamic>>().map((m) {
        final d = m['startDate'];
        String? dateStr;
        if (d != null && d['year'] != null) {
          final y = d['year'];
          final mo = d['month'] ?? 1;
          final da = d['day'] ?? 1;
          dateStr =
              '$y-${mo.toString().padLeft(2, '0')}-${da.toString().padLeft(2, '0')}';
        }

        final title = m['title'] as Map?;
        final titleStr = title?['english'] ??
            title?['romaji'] ??
            title?['native'] ??
            'بدون اسم';

        final studiosNodes = m['studios']?['nodes'] as List?;
        final studiosStr = studiosNodes
                ?.map((s) => s['name'])
                .whereType<String>()
                .join('، ') ??
            '';

        return {
          'malId': m['id'],
          'title': titleStr,
          'imageUrl': m['coverImage']?['extraLarge'] ??
              m['coverImage']?['large'],
          'bannerUrl': m['bannerImage'],
          'releaseDate': dateStr,
          'format': m['format'] ?? '',
          'episodes': m['episodes'] ?? 0,
          'genres': (m['genres'] as List?)?.join('، ') ?? '',
          'studios': studiosStr,
          'synopsis': TranslationService.cleanHtml(m['description'] ?? ''),
          'score': (m['averageScore'] as num?)?.toDouble() != null
              ? (m['averageScore'] as num).toDouble() / 10
              : null,
        };
      }).toList();
    } catch (e) {
      print('AniList search exception: $e');
      return [];
    }
  }

  // ══════════════════════════════════════════════════════════════
  // تحميل صورة محلياً
  // ══════════════════════════════════════════════════════════════
  Future<String?> downloadImage(String url) async {
    if (url.isEmpty) return null;
    try {
      final res = await http.get(
        Uri.parse(url),
        headers: {'User-Agent': 'AnimeMemoryApp/1.0 (Flutter)'},
      ).timeout(const Duration(seconds: 20));

      if (res.statusCode != 200) return null;

      final dir = await getApplicationDocumentsDirectory();
      final folder = Directory('${dir.path}/$_imageFolder');
      if (!await folder.exists()) await folder.create(recursive: true);

      final path =
          '${folder.path}/wl_${DateTime.now().microsecondsSinceEpoch}.jpg';
      await File(path).writeAsBytes(res.bodyBytes);
      return path;
    } catch (_) {
      return null;
    }
  }

  Future<void> _deleteImage(String? path) async {
    if (path == null || path.isEmpty) return;
    try {
      final f = File(path);
      if (await f.exists()) await f.delete();
    } catch (_) {}
  }

  // ══════════════════════════════════════════════════════════════
  // استخراج معرّف YouTube من رابط
  // ══════════════════════════════════════════════════════════════
  static String? extractYouTubeId(String url) {
    final patterns = [
      RegExp(r'youtube\.com/watch\?v=([a-zA-Z0-9_-]{11})'),
      RegExp(r'youtu\.be/([a-zA-Z0-9_-]{11})'),
      RegExp(r'youtube\.com/embed/([a-zA-Z0-9_-]{11})'),
      RegExp(r'youtube\.com/shorts/([a-zA-Z0-9_-]{11})'),
    ];
    for (final p in patterns) {
      final m = p.firstMatch(url);
      if (m != null) return m.group(1);
    }
    return null;
  }

  static String? getYouTubeThumbnail(String url) {
    final id = extractYouTubeId(url);
    if (id == null) return null;
    return 'https://img.youtube.com/vi/$id/maxresdefault.jpg';
  }
}