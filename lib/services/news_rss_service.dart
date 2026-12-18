import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:webfeed/webfeed.dart';

import '../models/news_article.dart';

class NewsRssService {
  static const String _cacheKey = 'rss_news_cache';
  static const String _cacheTimeKey = 'rss_news_cache_time';

  // 🆕 مصادر RSS للأخبار
  static const List<RssSource> sources = [
    RssSource(
      name: 'Anime Mezo',
      url: 'https://animemezo.net/feed/',
      language: 'ar',
    ),
    RssSource(
      name: 'Anime Therapy',
      url: 'https://www.animetherapy.com/feed/',
      language: 'ar',
    ),
    RssSource(
      name: 'Anime Corner',
      url: 'https://animecorner.me/feed/',
      language: 'en',
    ),
    RssSource(
      name: 'Crunchyroll News',
      url: 'https://www.crunchyroll.com/newsrss',
      language: 'en',
    ),
  ];

  /// جلب الأخبار من كل المصادر
  Future<List<NewsArticle>> fetchAllNews({bool downloadImages = true}) async {
    final allArticles = <NewsArticle>[];

    for (final source in sources) {
      try {
        final articles = await _fetchFromSource(source, downloadImages: downloadImages);
        allArticles.addAll(articles);
      } catch (e) {
        debugPrint('Error fetching ${source.name}: $e');
      }
    }

    // ترتيب حسب التاريخ (الأحدث أولاً)
    allArticles.sort((a, b) => b.publishedAt.compareTo(a.publishedAt));

    // إزالة التكرار
    final seen = <String>{};
    final unique = <NewsArticle>[];
    for (final article in allArticles) {
      if (seen.add(article.link)) {
        unique.add(article);
      }
    }

    return unique;
  }

  Future<List<NewsArticle>> _fetchFromSource(
    RssSource source, {
    bool downloadImages = true,
  }) async {
    final response = await http
        .get(Uri.parse(source.url), headers: {
          'User-Agent': 'Mozilla/5.0 (compatible; AnimeMemoryApp/1.0)',
        })
        .timeout(const Duration(seconds: 15));

    if (response.statusCode != 200) {
      throw Exception('HTTP ${response.statusCode}');
    }

    final feed = RssFeed.parse(response.body);
    final items = feed.items ?? [];
    final articles = <NewsArticle>[];

    for (final item in items) {
      final title = item.title?.trim() ?? '';
      if (title.isEmpty) continue;

      // 🆕 استخراج رابط الصورة من عدة أماكن محتملة
      String? imageUrl = item.media?.contents.firstOrNull?.url;
      imageUrl ??= _extractImageFromHtml(item.description);
      imageUrl ??= _extractImageFromHtml(item.content);

      // تنزيل الصورة محلياً
      String? imagePath;
      if (downloadImages && imageUrl != null && imageUrl.isNotEmpty) {
        imagePath = await _downloadImage(imageUrl);
      }

      articles.add(NewsArticle(
        id: '${source.name}_${item.link ?? title.hashCode}',
        title: title,
        link: item.link ?? '',
        imageUrl: imageUrl,
        imagePath: imagePath,
        description: item.description,
        content: item.content,
        publishedAt: item.pubDate ?? DateTime.now(),
        source: source.name,
        author: item.dc?.creator,
      ));
    }

    return articles;
  }

  String? _extractImageFromHtml(String? html) {
    if (html == null || html.isEmpty) return null;
    final match = RegExp(r'<img[^>]+src="([^"]+)"').firstMatch(html);
    return match?.group(1);
  }

  Future<String?> _downloadImage(String url) async {
    try {
      final dir = await getApplicationDocumentsDirectory();
      final folder = Directory('${dir.path}/rss_news_images');
      if (!await folder.exists()) await folder.create(recursive: true);

      final fileName =
          'rss_${DateTime.now().microsecondsSinceEpoch}_${url.hashCode.abs()}.jpg';
      final file = File('${folder.path}/$fileName');

      final resp =
          await http.get(Uri.parse(url)).timeout(const Duration(seconds: 15));
      if (resp.statusCode != 200) return null;
      if (resp.bodyBytes.length < 500) return null;

      await file.writeAsBytes(resp.bodyBytes);
      return file.path;
    } catch (_) {
      return null;
    }
  }

  // ═══ التخزين المحلي ═══
  Future<void> saveArticles(List<NewsArticle> articles) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final json = jsonEncode(articles.map((a) => a.toJson()).toList());
      await prefs.setString(_cacheKey, json);
      await prefs.setInt(
        _cacheTimeKey,
        DateTime.now().millisecondsSinceEpoch,
      );
    } catch (_) {}
  }

  Future<List<NewsArticle>> loadCachedArticles() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final json = prefs.getString(_cacheKey);
      if (json == null || json.isEmpty) return [];
      final list = jsonDecode(json) as List;
      return list
          .map((e) => NewsArticle.fromJson(Map<String, dynamic>.from(e)))
          .toList();
    } catch (_) {
      return [];
    }
  }

  Future<DateTime?> getLastFetchTime() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final time = prefs.getInt(_cacheTimeKey);
      if (time == null) return null;
      return DateTime.fromMillisecondsSinceEpoch(time);
    } catch (_) {
      return null;
    }
  }
}

class RssSource {
  final String name;
  final String url;
  final String language;

  const RssSource({
    required this.name,
    required this.url,
    required this.language,
  });
}