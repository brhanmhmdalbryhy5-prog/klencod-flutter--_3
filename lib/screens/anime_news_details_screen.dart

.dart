import 'dart:io';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';

import '../main.dart';
import '../models/anime.dart';
import '../models/anime_news.dart';
import '../services/storage_service.dart';
import '../widgets/live_countdown.dart';

class AnimeNewsDetailsScreen extends StatefulWidget {
  final AnimeNews news;
  const AnimeNewsDetailsScreen({super.key, required this.news});

  @override
  State<AnimeNewsDetailsScreen> createState() =>
      _AnimeNewsDetailsScreenState();
}

class _AnimeNewsDetailsScreenState extends State<AnimeNewsDetailsScreen> {
  final StorageService _storage = StorageService();

  bool _alreadyAdded = false;

  @override
  void initState() {
    super.initState();
    _checkIfAdded();
  }

  Future<void> _checkIfAdded() async {
    final animes = await _storage.loadAnimes();
    final exists = animes.any((a) =>
        a.title.trim().toLowerCase() ==
        widget.news.title.trim().toLowerCase());
    if (mounted) setState(() => _alreadyAdded = exists);
  }

  @override
  Widget build(BuildContext context) {
    final primaryColor = primaryColorNotifier.value;
    final news = widget.news;
    final hasLocalImage =
        news.imagePath != null && File(news.imagePath!).existsSync();

    return Scaffold(
      backgroundColor: const Color(0xFF0F1116),
      body: CustomScrollView(
        slivers: [
          // ═══════════════════════════════════════════════════════
          // صورة الغلاف الكبيرة (قابلة للتكبير)
          // ═══════════════════════════════════════════════════════
          SliverAppBar(
            expandedHeight: 420,
            pinned: true,
            backgroundColor: const Color(0xFF0F1116),
            foregroundColor: Colors.white,
            leading: IconButton(
              icon: Container(
                padding: const EdgeInsets.all(6),
                decoration: const BoxDecoration(
                  color: Colors.black54,
                  shape: BoxShape.circle,
                ),
                child: const Icon(Icons.arrow_back, color: Colors.white),
              ),
              onPressed: () => Navigator.pop(context),
            ),
            actions: [
              IconButton(
                icon: Container(
                  padding: const EdgeInsets.all(6),
                  decoration: const BoxDecoration(
                    color: Colors.black54,
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(Icons.share, color: Colors.white),
                ),
                onPressed: () {
                  Share.share(
                      'أنمي قادم: ${news.title}\n'
                      'الموعد: ${_formatDate(news.releaseDate)}',
                      subject: 'خبر أنمي');
                },
              ),
              const SizedBox(width: 8),
            ],
            flexibleSpace: FlexibleSpaceBar(
              background: Stack(
                fit: StackFit.expand,
                children: [
                  // الصورة
                  if (hasLocalImage)
                    InteractiveViewer(
                      minScale: 1,
                      maxScale: 4,
                      child: Image.file(
                        File(news.imagePath!),
                        fit: BoxFit.cover,
                        errorBuilder: (_, __, ___) =>
                            _placeholderImage(primaryColor),
                      ),
                    )
                  else if (news.imageUrl != null &&
                      news.imageUrl!.isNotEmpty)
                    InteractiveViewer(
                      minScale: 1,
                      maxScale: 4,
                      child: CachedNetworkImage(
                        imageUrl: news.imageUrl!,
                        fit: BoxFit.cover,
                        placeholder: (_, __) =>
                            _placeholderImage(primaryColor),
                        errorWidget: (_, __, ___) =>
                            _placeholderImage(primaryColor),
                      ),
                    )
                  else
                    _placeholderImage(primaryColor),

                  // تدرج أسود للقراءة
                  Container(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          Colors.black.withOpacity(0.3),
                          Colors.transparent,
                          Colors.transparent,
                          const Color(0xFF0F1116),
                        ],
                        stops: const [0.0, 0.3, 0.7, 1.0],
                      ),
                    ),
                  ),

                  // شارة "قريباً"
                  if (news.isSoon)
                    Positioned(
                      top: 80,
                      right: 16,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 6),
                        decoration: BoxDecoration(
                          color: Colors.orangeAccent,
                          borderRadius: BorderRadius.circular(20),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.orangeAccent.withOpacity(0.5),
                              blurRadius: 15,
                              spreadRadius: 2,
                            )
                          ],
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(Icons.timer,
                                size: 14, color: Colors.black),
                            const SizedBox(width: 4),
                            Text(
                              news.timeRemainingText,
                              style: const TextStyle(
                                color: Colors.black,
                                fontWeight: FontWeight.bold,
                                fontSize: 12,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),

                  // أيقونة تكبير
                  Positioned(
                    bottom: 20,
                    right: 20,
                    child: Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: Colors.black54,
                        shape: BoxShape.circle,
                        border: Border.all(color: Colors.white24, width: 1),
                      ),
                      child: const Icon(Icons.zoom_in,
                          color: Colors.white, size: 20),
                    ),
                  ),
                ],
              ),
            ),
          ),

          // ═══════════════════════════════════════════════════════
          // محتوى التفاصيل
          // ═══════════════════════════════════════════════════════
          SliverToBoxAdapter(
            child: Container(
              color: const Color(0xFF0F1116),
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 30),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // العنوان
                  Text(
                    news.title,
                    style: const TextStyle(
                      fontSize: 24,
                      fontWeight: FontWeight.w900,
                      height: 1.3,
                      color: Colors.white,
                    ),
                  ),
                  const SizedBox(height: 12),

                  // التاريخ + الحالة
                  Row(
                    children: [
                      Icon(Icons.calendar_today,
                          size: 16,
                          color: news.isSoon
                              ? Colors.orangeAccent
                              : primaryColor),
                      const SizedBox(width: 6),
                      Text(
                        _formatDate(news.releaseDate),
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.bold,
                          color: news.isSoon
                              ? Colors.orangeAccent
                              : primaryColor,
                        ),
                      ),
                    ],
                  ),

                  const SizedBox(height: 20),

                  // 🆕 عداد تنازلي حي (يعمل بدون نت)
                  if (!news.timeRemaining.isNegative) ...[
                    Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          colors: [
                            primaryColor.withOpacity(0.15),
                            const Color(0xFF1B1F28),
                          ],
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                        ),
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(
                            color: primaryColor.withOpacity(0.4)),
                      ),
                      child: Column(
                        children: [
                          Row(
                            children: [
                              Icon(Icons.timer,
                                  color: primaryColor, size: 20),
                              const SizedBox(width: 8),
                              Text(
                                news.isSoon
                                    ? '🔥 قريب جداً'
                                    : '⏳ الوقت المتبقي',
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 14,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 16),
                          LiveCountdown(
                            targetDate: news.releaseDate,
                            compact: false,
                            showSeconds: true,
                            color: news.isSoon
                                ? Colors.orangeAccent
                                : primaryColor,
                          ),
                          const SizedBox(height: 8),
                          Text(
                            'متبقي حتى ${_formatDate(news.releaseDate)}',
                            style: const TextStyle(
                                color: Colors.white54, fontSize: 11),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),
                  ],

                  // ══════ بطاقات المعلومات ══════
                  if (news.format.isNotEmpty ||
                      news.episodes > 0 ||
                      news.studios.isNotEmpty ||
                      news.score != null)
                    Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          colors: [
                            primaryColor.withOpacity(0.12),
                            const Color(0xFF1B1F28),
                          ],
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                        ),
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(
                            color: primaryColor.withOpacity(0.3)),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                        children: [
                          if (news.format.isNotEmpty)
                            _infoChip(
                              Icons.movie_outlined,
                              'الصيغة',
                              _formatLabel(news.format),
                              primaryColor,
                            ),
                          if (news.episodes > 0)
                            _infoChip(
                              Icons.play_circle_outline,
                              'الحلقات',
                              '${news.episodes}',
                              Colors.cyan,
                            ),
                          if (news.score != null)
                            _infoChip(
                              Icons.star,
                              'التقييم',
                              news.score!.toStringAsFixed(1),
                              const Color(0xFFFFC857),
                            ),
                        ],
                      ),
                    ),

                  const SizedBox(height: 16),

                  // الاستوديو
                  if (news.studios.isNotEmpty) ...[
                    _sectionTitle(Icons.business_outlined, 'الاستوديو',
                        primaryColor),
                    const SizedBox(height: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 10),
                      decoration: BoxDecoration(
                        color: const Color(0xFF1B1F28),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: Colors.white10),
                      ),
                      child: Row(
                        children: [
                          const Icon(Icons.videocam,
                              size: 16, color: Colors.purpleAccent),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              news.studios,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),
                  ],

                  // التصنيفات
                  if (news.genres.isNotEmpty) ...[
                    _sectionTitle(Icons.category_outlined, 'التصنيفات',
                        primaryColor),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: news.genres
                          .split('،')
                          .map((g) => g.trim())
                          .where((g) => g.isNotEmpty)
                          .map((genre) => Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 12, vertical: 6),
                                decoration: BoxDecoration(
                                  color: primaryColor.withOpacity(0.15),
                                  borderRadius: BorderRadius.circular(20),
                                  border: Border.all(
                                      color: primaryColor.withOpacity(0.4)),
                                ),
                                child: Text(
                                  genre,
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: primaryColor,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ))
                          .toList(),
                    ),
                    const SizedBox(height: 16),
                  ],

                  // ملخص القصة
                  if (news.synopsis.isNotEmpty) ...[
                    _sectionTitle(Icons.menu_book_outlined, 'ملخص القصة',
                        primaryColor),
                    const SizedBox(height: 8),
                    Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: const Color(0xFF1B1F28),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: Colors.white10),
                      ),
                      child: Text(
                        news.synopsis,
                        style: const TextStyle(
                          color: Colors.white70,
                          fontSize: 14,
                          height: 1.8,
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                  ],

                  const SizedBox(height: 8),

                  // ══════ زر إضافة إلى المكتبة ══════
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: _alreadyAdded
                            ? Colors.white12
                            : primaryColor,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14)),
                      ),
                      onPressed: _alreadyAdded
                          ? null
                          : () => _addToLibrary(primaryColor),
                      icon: Icon(
                        _alreadyAdded
                            ? Icons.check_circle
                            : Icons.library_add_outlined,
                        size: 20,
                      ),
                      label: Text(
                        _alreadyAdded
                            ? 'موجود بالفعل في المكتبة'
                            : 'إضافة إلى مكتبتي',
                        style: const TextStyle(
                            fontSize: 14, fontWeight: FontWeight.bold),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ══════════════════════════════════════════════════════════════
  // إضافة الأنمي إلى المكتبة
  // ══════════════════════════════════════════════════════════════
  Future<void> _addToLibrary(Color primaryColor) async {
    HapticFeedback.lightImpact();
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF1B1F28),
        title: const Text('إضافة إلى المكتبة؟'),
        content: Text(
          'سيتم إضافة "${widget.news.title}" إلى مكتبتك بحالة "مخطط له".\n\n'
          'يمكنك تعديل بياناته لاحقاً من صفحة المكتبة.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: primaryColor),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('إضافة'),
          ),
        ],
      ),
    );

    if (confirm != true) return;

    try {
      final animes = await _storage.loadAnimes();
      final newAnime = Anime(
        id: DateTime.now().microsecondsSinceEpoch.toString(),
        title: widget.news.title,
        genre: widget.news.genres,
        summary: widget.news.synopsis,
        episodes: widget.news.episodes,
        releaseYear: widget.news.releaseDate.year,
        status: 'مخطط له',
        imagePath: widget.news.imagePath,
        imageUrl: widget.news.imageUrl,
        colorIndex: animes.length % 6,
        date: DateTime.now().toIso8601String(),
        globalRating: widget.news.score,
      );

      animes.add(newAnime);
      final saved = await _storage.saveAnimes(animes);

      if (!mounted) return;

      if (saved) {
        setState(() => _alreadyAdded = true);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('✅ تمت الإضافة إلى مكتبتك'),
            backgroundColor: Colors.green,
          ),
        );
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('تعذر الحفظ')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('خطأ: $e')),
        );
      }
    }
  }

  // ══════════════════════════════════════════════════════════════
  // مساعدات
  // ══════════════════════════════════════════════════════════════
  Widget _infoChip(IconData icon, String label, String value, Color color) {
    return Column(
      children: [
        Icon(icon, color: color, size: 24),
        const SizedBox(height: 6),
        Text(
          value,
          style: TextStyle(
            color: color,
            fontSize: 16,
            fontWeight: FontWeight.w900,
          ),
        ),
        Text(
          label,
          style: const TextStyle(color: Colors.white54, fontSize: 10),
        ),
      ],
    );
  }

  Widget _sectionTitle(IconData icon, String title, Color primaryColor) {
    return Row(
      children: [
        Icon(icon, color: primaryColor, size: 18),
        const SizedBox(width: 8),
        Text(
          title,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 16,
            fontWeight: FontWeight.bold,
          ),
        ),
      ],
    );
  }

  Widget _placeholderImage(Color primaryColor) {
    return Container(
      color: const Color(0xFF1B1F28),
      child: Icon(Icons.movie, color: primaryColor, size: 80),
    );
  }

  String _formatLabel(String format) {
    switch (format) {
      case 'TV':
        return 'مسلسل';
      case 'TV_SHORT':
        return 'مسلسل قصير';
      case 'MOVIE':
        return 'فيلم';
      case 'OVA':
        return 'OVA';
      case 'ONA':
        return 'ONA';
      case 'SPECIAL':
        return 'خاص';
      default:
        return format;
    }
  }

  String _formatDate(DateTime d) {
    final months = [
      'يناير', 'فبراير', 'مارس', 'أبريل', 'مايو', 'يونيو',
      'يوليو', 'أغسطس', 'سبتمبر', 'أكتوبر', 'نوفمبر', 'ديسمبر'
    ];
    return '${d.day} ${months[d.month - 1]} ${d.year}';
  }
}