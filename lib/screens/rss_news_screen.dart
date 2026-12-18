import 'dart:io';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

import '../main.dart';
import '../models/news_article.dart';
import '../services/news_rss_service.dart';

class RssNewsScreen extends StatefulWidget {
  const RssNewsScreen({super.key});

  @override
  State<RssNewsScreen> createState() => _RssNewsScreenState();
}

class _RssNewsScreenState extends State<RssNewsScreen> {
  final NewsRssService _service = NewsRssService();
  List<NewsArticle> _articles = [];
  bool _loading = true;
  DateTime? _lastFetch;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load({bool forceRefresh = false}) async {
    setState(() => _loading = true);

    // 1. عرض الكاش أولاً
    if (!forceRefresh) {
      final cached = await _service.loadCachedArticles();
      final lastTime = await _service.getLastFetchTime();
      if (cached.isNotEmpty) {
        if (mounted) {
          setState(() {
            _articles = cached;
            _lastFetch = lastTime;
            _loading = false;
          });
        }
        // ثم تحديث في الخلفية
        _fetchFromNetwork();
        return;
      }
    }

    await _fetchFromNetwork();
  }

  Future<void> _fetchFromNetwork() async {
    try {
      final articles = await _service.fetchAllNews(downloadImages: true);
      if (articles.isNotEmpty) {
        await _service.saveArticles(articles);
        if (mounted) {
          setState(() {
            _articles = articles;
            _lastFetch = DateTime.now();
            _loading = false;
          });
        }
      } else if (_articles.isEmpty) {
        if (mounted) setState(() => _loading = false);
      }
    } catch (_) {
      if (mounted && _articles.isEmpty) {
        setState(() => _loading = false);
      }
    }
  }

  Future<void> _refresh() async {
    HapticFeedback.lightImpact();
    await _load(forceRefresh: true);
  }

  // 🆕 نسخ النص
  Future<void> _copyText(String text, String label) async {
    await Clipboard.setData(ClipboardData(text: text));
    HapticFeedback.selectionClick();
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('✅ تم نسخ $label'),
          duration: const Duration(seconds: 1),
          backgroundColor: Colors.green,
        ),
      );
    }
  }

  // 🆕 حفظ الصورة في ملفات الجهاز
  Future<void> _saveImage(NewsArticle article) async {
    final url = article.imageUrl;
    if (url == null || url.isEmpty) return;

    HapticFeedback.mediumImpact();
    try {
      final dir = await getApplicationDocumentsDirectory();
      final folder = Directory('${dir.path}/Downloads');
      if (!await folder.exists()) await folder.create(recursive: true);

      final fileName =
          'anime_news_${DateTime.now().millisecondsSinceEpoch}.jpg';
      final file = File('${folder.path}/$fileName');

      final localPath = article.imagePath;
      if (localPath != null && File(localPath).existsSync()) {
        await File(localPath).copy(file.path);
      } else {
        return;
      }

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('✅ تم حفظ الصورة في: ${file.path}'),
            backgroundColor: Colors.green,
            duration: const Duration(seconds: 3),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('تعذر حفظ الصورة: $e')),
        );
      }
    }
  }

  String _timeAgo(DateTime? d) {
    if (d == null) return 'لم يُحدَّث بعد';
    final diff = DateTime.now().difference(d);
    if (diff.inSeconds < 60) return 'الآن';
    if (diff.inMinutes < 60) return 'قبل ${diff.inMinutes} د';
    if (diff.inHours < 24) return 'قبل ${diff.inHours} س';
    return 'قبل ${diff.inDays} ي';
  }

  @override
  Widget build(BuildContext context) {
    final c = primaryColorNotifier.value;

    return Scaffold(
      backgroundColor: const Color(0xFF111318),
      appBar: AppBar(
        backgroundColor: c,
        foregroundColor: Colors.white,
        title: const Text('أخبار الأنمي'),
        centerTitle: true,
        actions: [
          IconButton(
            tooltip: 'تحديث',
            icon: const Icon(Icons.refresh),
            onPressed: _refresh,
          ),
        ],
      ),
      body: Column(
        children: [
          // شريط الحالة
          Container(
            padding:
                const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            color: const Color(0xFF1B1F28),
            child: Row(
              children: [
                const Icon(Icons.cloud_done,
                    size: 14, color: Colors.green),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    'آخر تحديث: ${_timeAgo(_lastFetch)}',
                    style: const TextStyle(
                        fontSize: 11, color: Colors.white70),
                  ),
                ),
                Text(
                  '${_articles.length} خبر',
                  style: const TextStyle(
                      fontSize: 11, color: Colors.white54),
                ),
              ],
            ),
          ),
          Expanded(
            child: _loading && _articles.isEmpty
                ? const Center(child: CircularProgressIndicator())
                : _articles.isEmpty
                    ? _buildEmpty(c)
                    : RefreshIndicator(
                        onRefresh: _refresh,
                        child: ListView.builder(
                          padding: const EdgeInsets.all(14),
                          itemCount: _articles.length,
                          itemBuilder: (_, i) =>
                              _buildArticleCard(_articles[i], c),
                        ),
                      ),
          ),
        ],
      ),
    );
  }

  Widget _buildEmpty(Color c) {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const Icon(Icons.newspaper, size: 70, color: Colors.white24),
          const SizedBox(height: 16),
          const Text('لا توجد أخبار محفوظة',
              style: TextStyle(fontSize: 16, color: Colors.white70)),
          const SizedBox(height: 12),
          TextButton.icon(
            onPressed: _refresh,
            icon: const Icon(Icons.refresh),
            label: const Text('جلب من الإنترنت'),
          ),
        ],
      ),
    );
  }

  Widget _buildArticleCard(NewsArticle article, Color c) {
    final hasLocal = article.imagePath != null &&
        File(article.imagePath!).existsSync();

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: const Color(0xFF1B1F28),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: c.withOpacity(0.3)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // الصورة
          if (article.imageUrl != null || hasLocal)
            ClipRRect(
              borderRadius:
                  const BorderRadius.vertical(top: Radius.circular(16)),
              child: Stack(
                children: [
                  SizedBox(
                    width: double.infinity,
                    height: 180,
                    child: hasLocal
                        ? Image.file(File(article.imagePath!),
                            fit: BoxFit.cover)
                        : CachedNetworkImage(
                            imageUrl: article.imageUrl!,
                            fit: BoxFit.cover,
                            errorWidget: (_, __, ___) => Container(
                              color: Colors.black26,
                              child: const Icon(Icons.image,
                                  color: Colors.white24, size: 40),
                            ),
                          ),
                  ),
                  // زر حفظ الصورة
                  Positioned(
                    top: 8,
                    left: 8,
                    child: Material(
                      color: Colors.black54,
                      borderRadius: BorderRadius.circular(20),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(20),
                        onTap: () => _saveImage(article),
                        child: const Padding(
                          padding: EdgeInsets.all(8),
                          child: Icon(Icons.download,
                              size: 18, color: Colors.cyan),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // المصدر
                Container(
                  padding: const EdgeInsets.symmetric(
                      horizontal: 8, vertical: 2),
                  decoration: BoxDecoration(
                    color: c.withOpacity(0.2),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    article.source,
                    style: TextStyle(
                        color: c,
                        fontSize: 9,
                        fontWeight: FontWeight.bold),
                  ),
                ),
                const SizedBox(height: 8),
                // العنوان
                Text(
                  article.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                      fontWeight: FontWeight.bold, fontSize: 14),
                ),
                const SizedBox(height: 6),
                // الملخص
                Text(
                  article.shortDescription,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                      color: Colors.white60,
                      fontSize: 12,
                      height: 1.5),
                ),
                const SizedBox(height: 10),
                // أزرار الإجراءات
                Row(
                  children: [
                    // زر نسخ النص
                    TextButton.icon(
                      onPressed: () => _copyText(
                        '${article.title}\n\n${article.plainText}\n\n${article.link}',
                        'الخبر',
                      ),
                      icon: const Icon(Icons.copy, size: 16),
                      label: const Text('نسخ النص'),
                      style: TextButton.styleFrom(
                        foregroundColor: Colors.white70,
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 4),
                      ),
                    ),
                    // زر نسخ الرابط
                    TextButton.icon(
                      onPressed: () => _copyText(article.link, 'الرابط'),
                      icon: const Icon(Icons.link, size: 16),
                      label: const Text('نسخ الرابط'),
                      style: TextButton.styleFrom(
                        foregroundColor: Colors.cyan,
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 4),
                      ),
                    ),
                    const Spacer(),
                    // التاريخ
                    Text(
                      _timeAgo(article.publishedAt),
                      style: const TextStyle(
                          fontSize: 10, color: Colors.white38),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}