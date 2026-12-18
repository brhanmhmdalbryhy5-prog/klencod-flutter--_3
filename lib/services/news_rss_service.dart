import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xml/xml.dart';

import '../models/news_article.dart';

class NewsRssService {
  static const String _cacheKey = 'rss_news_cache';
  static const String _cacheTimeKey = 'rss_news_cache_time';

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

  Future<List<NewsArticle>> fetchAllNews({bool downloadImages = true}) async {
    final allArticles = <NewsArticle>[];

    for (final source in sources) {
      try {
        final articles =
            await _fetchFromSource(source, downloadImages: downloadImages);
        allArticles.addAll(articles);
      } catch (e) {
        debugPrint('Error fetching ${source.name}: $e');
      }
    }

    allArticles.sort((a, b) => b.publishedAt.compareTo(a.publishedAt));

    final seen = <String>{};
    final unique = <NewsArticle>[];
    for (final article in allArticles) {
      if (seen.add(article.link)) unique.add(article);
    }

    return unique;
  }

  Future<List<NewsArticle>> _fetchFromSource(
    RssSource source, {
    bool downloadImages = true,
  }) async {
    final response = await http.get(
      Uri.parse(source.url),
      headers: {
        'User-Agent': 'Mozilla/5.0 (compatible; AnimeMemoryApp/1.0)',
      },
    ).timeout(const Duration(seconds: 15));

    if (response.statusCode != 200) {
      throw Exception('HTTP ${response.statusCode}');
    }

    final doc = XmlDocument.parse(response.body);

    // يبحث عن <item> (RSS) أو <entry> (Atom)
    final items = doc.findAllElements('item').isNotEmpty
        ? doc.findAllElements('item')
        : doc.findAllElements('entry');

    final articles = <NewsArticle>[];

    for (final item in items) {
      final title = _safeInnerText(item, 'title');
      if (title.isEmpty) continue;

      // link: RSS → <link>, Atom → <link href="...">
      String link = _safeInnerText(item, 'link');
      if (link.isEmpty) {
        final linkEl = _findElement(item, 'link');
        link = linkEl?.getAttribute('href') ?? '';
      }

      final description = _safeInnerText(item, 'description') +
          _safeInnerText(item, 'summary');
      final contentEncoded = _safeInnerText(item, 'content:encoded') +
          _safeInnerText(item, 'content');
      final pubDateStr = _safeInnerText(item, 'pubDate') +
          _safeInnerText(item, 'published') +
          _safeInnerText(item, 'updated');

      // 🔍 استخراج رابط الصورة من عدة أماكن
      String? imageUrl;

      // 1. media:content
      final mediaContent = _findElement(item, 'media:content');
      imageUrl = mediaContent?.getAttribute('url');

      // 2. media:thumbnail
      if (imageUrl == null) {
        final mediaThumb = _findElement(item, 'media:thumbnail');
        imageUrl = mediaThumb?.getAttribute('url');
      }

      // 3. enclosure
      if (imageUrl == null) {
        final enclosure = _findElement(item, 'enclosure');
        final type = enclosure?.getAttribute('type') ?? '';
        if (type.startsWith('image/')) {
          imageUrl = enclosure?.getAttribute('url');
        }
      }

      // 4. من HTML description
      if (imageUrl == null && description.isNotEmpty) {
        final match =
            RegExp(r'<img[^>]+src="([^"]+)"').firstMatch(description);
        imageUrl = match?.group(1);
      }

      // 5. من HTML content
      if (imageUrl == null && contentEncoded.isNotEmpty) {
        final match =
            RegExp(r'<img[^>]+src="([^"]+)"').firstMatch(contentEncoded);
        imageUrl = match?.group(1);
      }

      final publishedAt = _parseDate(pubDateStr);

      String? imagePath;
      if (downloadImages && imageUrl != null && imageUrl.isNotEmpty) {
        imagePath = await _downloadImage(imageUrl);
      }

      articles.add(NewsArticle(
        id: '${source.name}_${link.isEmpty ? title.hashCode : link}',
        title: title,
        link: link,
        imageUrl: imageUrl,
        imagePath: imagePath,
        description: description.isNotEmpty ? description : contentEncoded,
        content: contentEncoded,
        publishedAt: publishedAt,
        source: source.name,
      ));
    }

    return articles;
  }

  String _safeInnerText(XmlElement element, String name) {
    try {
      final elements = element.findAllElements(name);
      if (elements.isEmpty) return '';
      return elements.first.innerText.trim();
    } catch (_) {
      return '';
    }
  }

  XmlElement? _findElement(XmlElement element, String name) {
    try {
      final elements = element.findAllElements(name);
      if (elements.isEmpty) return null;
      return elements.first;
    } catch (_) {
      return null;
    }
  }

  DateTime _parseDate(String date) {
    if (date.isEmpty) return DateTime.now();

    // 1. محاولة parse قياسية (ISO 8601)
    try {
      return DateTime.parse(date);
    } catch (_) {}

    // 2. RFC 822 (القياسي لـ RSS)
    try {
      return _parseRfc822(date);
    } catch (_) {}

    return DateTime.now();
  }

  DateTime _parseRfc822(String date) {
    // مثال: "Mon, 01 Jan 2024 12:00:00 +0000"
    final cleaned = date.replaceAll(',', ' ').trim();
    final parts = cleaned.split(RegExp(r'\s+'));
    if (parts.length < 5) return DateTime.now();

    final months = {
      'Jan': 1, 'Feb': 2, 'Mar': 3, 'Apr': 4,
      'May': 5, 'Jun': 6, 'Jul': 7, 'Aug': 8,
      'Sep': 9, 'Oct': 10, 'Nov': 11, 'Dec': 12,
    };

    try {
      int offset = 0;
      // يوم الأسبوع (إن وُجد) - مثل Mon, Tue
      if (int.tryParse(parts[0]) == null) {
        offset = 1;
      }

      final day = int.tryParse(parts[offset]) ?? 1;
      final month = months[parts[offset + 1]] ?? 1;
      final year = int.tryParse(parts[offset + 2]) ?? 2024;

      final timeStr = parts.length > offset + 3 ? parts[offset + 3] : '00:00:00';
      final timeParts = timeStr.split(':');
      final hour = int.tryParse(timeParts[0]) ?? 0;
      final minute =
          int.tryParse(timeParts.length > 1 ? timeParts[1] : '0') ?? 0;
      final second =
          int.tryParse(timeParts.length > 2 ? timeParts[2] : '0') ?? 0;

      return DateTime.utc(year, month, day, hour, minute, second).toLocal();
    } catch (_) {
      return DateTime.now();
    }
  }

  Future<String?> _downloadImage(String url) async {
    try {
      final dir = await getApplicationDocumentsDirectory();
      final folder = Directory('${dir.path}/rss_news_images');
      if (!await folder.exists()) await folder.create(recursive: true);

      final fileName =
          'rss_${DateTime.now().microsecondsSinceEpoch}_${url.hashCode.abs()}.jpg';
      final file = File('${folder.path}/$fileName');

      final resp = await http
          .get(Uri.parse(url))
          .timeout(const Duration(seconds: 15));
      if (resp.statusCode != 200) return null;
      if (resp.bodyBytes.length < 500) return null;

      await file.writeAsBytes(resp.bodyBytes);
      return file.path;
    } catch (_) {
      return null;
    }
  }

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