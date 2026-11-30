import 'dart:io';

import 'package:flutter/material.dart';

import '../core/app_events.dart';
import '../main.dart';
import '../models/anime_news.dart';
import '../services/anime_news_service.dart';
import '../services/news_fetch_manager.dart';
import '../widgets/live_countdown.dart';
import 'anime_news_details_screen.dart';

class AnimeNewsScreen extends StatefulWidget {
  const AnimeNewsScreen({super.key});

  @override
  State<AnimeNewsScreen> createState() => _AnimeNewsScreenState();
}

class _AnimeNewsScreenState extends State<AnimeNewsScreen> {
  final AnimeNewsService _service = AnimeNewsService();
  final NewsFetchManager _manager = NewsFetchManager();

  List<AnimeNews> _news = [];
  DateTime? _lastFetch;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
    _manager.restoreIfAny();
  }

  Future<void> _load() async {
    final data = await _service.loadNews();
    final lf = await _service.getLastFetch();
    if (!mounted) return;
    setState(() {
      _news = data;
      _lastFetch = lf;
      _loading = false;
    });
  }

  Future<void> _startFetch() async {
    if (_manager.isRunning) return;
    _manager.start();
    AppEvents.fire('news_fetch_started');

    await Future.delayed(const Duration(seconds: 2));
    if (mounted) _load();
  }

  Future<void> _confirmClear() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF1B1F28),
        title: const Text('مسح الأخبار المحفوظة؟'),
        content:
            const Text('سيتم حذف كل الأنميات القادمة المحفوظة والصور.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('إلغاء')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.redAccent),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('مسح'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    final count = await _service.clearNews();
    if (!mounted) return;
    await _load();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('تم مسح $count أنمي')),
    );
  }

  @override
  Widget build(BuildContext context) {
    final primaryColor = primaryColorNotifier.value;

    return Scaffold(
      backgroundColor: const Color(0xFF111318),
      appBar: AppBar(
        backgroundColor: primaryColor,
        foregroundColor: Colors.white,
        title: const Text('أخبار الأنمي القادمة',
            style: TextStyle(fontWeight: FontWeight.bold)),
        centerTitle: true,
        actions: [
          if (_news.isNotEmpty)
            IconButton(
              tooltip: 'مسح الأخبار',
              icon: const Icon(Icons.delete_sweep),
              onPressed: _confirmClear,
            ),
        ],
      ),
      floatingActionButton: ValueListenableBuilder<NewsProgress?>(
        valueListenable: _manager.progress,
        builder: (context, p, _) {
          if (p != null && p.running) return const SizedBox.shrink();
          return FloatingActionButton.extended(
            onPressed: _startFetch,
            backgroundColor: primaryColor,
            foregroundColor: Colors.white,
            icon: const Icon(Icons.download),
            label: const Text('جلب الأخبار الآن'),
          );
        },
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : Column(
              children: [
                ValueListenableBuilder<NewsProgress?>(
                  valueListenable: _manager.progress,
                  builder: (context, p, _) {
                    if (p == null) return const SizedBox.shrink();
                    return _buildStatusCard(p, primaryColor);
                  },
                ),
                Expanded(
                  child: _news.isEmpty
                      ? _buildEmptyState(primaryColor)
                      : RefreshIndicator(
                          onRefresh: _load,
                          child: ListView.builder(
                            padding: const EdgeInsets.fromLTRB(14, 8, 14, 90),
                            itemCount: _news.length,
                            itemBuilder: (context, index) =>
                                _buildNewsCard(_news[index], primaryColor),
                          ),
                        ),
                ),
              ],
            ),
    );
  }

  // ══════════════════════════════════════════════════════════════
  // بطاقة الحالة الذكية
  // ══════════════════════════════════════════════════════════════
  Widget _buildStatusCard(NewsProgress p, Color primaryColor) {
    if (p.running) {
      return Container(
        margin: const EdgeInsets.fromLTRB(14, 10, 14, 4),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: [
              primaryColor.withOpacity(0.25),
              primaryColor.withOpacity(0.05),
            ],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: primaryColor.withOpacity(0.5)),
          boxShadow: [
            BoxShadow(
                color: primaryColor.withOpacity(0.3),
                blurRadius: 15,
                spreadRadius: 2),
          ],
        ),
        child: Column(
          children: [
            Row(
              children: [
                const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(
                      strokeWidth: 2, color: Colors.cyan),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    p.stage,
                    style: const TextStyle(
                        fontWeight: FontWeight.bold, fontSize: 13),
                  ),
                ),
                IconButton(
                  tooltip: 'إلغاء',
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(),
                  icon: const Icon(Icons.close,
                      color: Colors.redAccent, size: 20),
                  onPressed: () => _manager.cancel(),
                ),
              ],
            ),
            const SizedBox(height: 10),
            ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: LinearProgressIndicator(
                value: p.total > 0 ? p.percent : null,
                minHeight: 8,
                backgroundColor: Colors.white12,
                valueColor: AlwaysStoppedAnimation<Color>(primaryColor),
              ),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Text('${(p.percent * 100).toStringAsFixed(0)}%',
                    style: TextStyle(
                        color: primaryColor,
                        fontWeight: FontWeight.bold,
                        fontSize: 15)),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '${p.current}/${p.total} • جديد: ${p.added} • تخطي: ${p.skipped}',
                    style: const TextStyle(
                        color: Colors.white70, fontSize: 11),
                  ),
                ),
                if (p.eta.inSeconds > 0)
                  Text('~${p.eta.inSeconds}ث',
                      style: const TextStyle(
                          color: Colors.cyan, fontSize: 11)),
              ],
            ),
            if (p.currentTitle != null && p.currentTitle!.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(
                'الآن: ${p.currentTitle}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                    color: Colors.white38, fontSize: 10),
              ),
            ],
          ],
        ),
      );
    }

    if (p.done && p.finishedAt != null) {
      final age = DateTime.now().difference(p.finishedAt!);
      if (age.inHours > 24) return const SizedBox.shrink();

      final success = p.failed == 0;
      final color = success ? Colors.greenAccent : Colors.orangeAccent;

      return Container(
        margin: const EdgeInsets.fromLTRB(14, 10, 14, 4),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: color.withOpacity(0.08),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: color.withOpacity(0.4)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(success ? Icons.check_circle : Icons.info,
                    color: color, size: 22),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'تقرير آخر عملية',
                    style: TextStyle(
                        color: color,
                        fontWeight: FontWeight.bold,
                        fontSize: 13),
                  ),
                ),
                TextButton(
                  style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      minimumSize: const Size(0, 28)),
                  onPressed: () => _manager.clearState(),
                  child: const Text('إخفاء',
                      style: TextStyle(fontSize: 11)),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 12,
              runSpacing: 6,
              children: [
                _statChip(Icons.timer, 'الوقت',
                    _fmtDuration(p.elapsed), Colors.cyan),
                _statChip(Icons.add_circle, 'جديد',
                    '${p.added}', Colors.greenAccent),
                _statChip(Icons.skip_next, 'تخطي',
                    '${p.skipped}', Colors.white54),
                if (p.failed > 0)
                  _statChip(Icons.error, 'فشل',
                      '${p.failed}', Colors.redAccent),
                _statChip(Icons.speed, 'متوسط',
                    '${p.speed.toStringAsFixed(1)}/ث', Colors.amber),
              ],
            ),
          ],
        ),
      );
    }

    return const SizedBox.shrink();
  }

  Widget _statChip(IconData icon, String label, String value, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: color.withOpacity(0.12),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: color.withOpacity(0.3)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 12, color: color),
          const SizedBox(width: 4),
          Text('$label: ',
              style:
                  const TextStyle(color: Colors.white54, fontSize: 10)),
          Text(value,
              style: TextStyle(
                  color: color,
                  fontWeight: FontWeight.bold,
                  fontSize: 11)),
        ],
      ),
    );
  }

  String _fmtDuration(Duration d) {
    if (d.inMinutes > 0) return '${d.inMinutes}د ${d.inSeconds % 60}ث';
    return '${d.inSeconds}ث';
  }

  Widget _buildEmptyState(Color primaryColor) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(30),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.newspaper, size: 80, color: primaryColor),
            const SizedBox(height: 16),
            const Text('لا توجد أخبار محفوظة',
                style: TextStyle(
                    fontSize: 18, fontWeight: FontWeight.bold)),
            const SizedBox(height: 8),
            const Text(
              'اضغط "جلب الأخبار الآن" في الأسفل\nلبدء جلب الأنميات القادمة',
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.white54, height: 1.6),
            ),
          ],
        ),
      ),
    );
  }

  // ══════════════════════════════════════════════════════════════
  // بطاقة الخبر (قابلة للنقر)
  // ══════════════════════════════════════════════════════════════
  Widget _buildNewsCard(AnimeNews news, Color primaryColor) {
    final hasImage = news.imagePath != null &&
        File(news.imagePath!).existsSync();
    final isSoon = news.isSoon;

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: () {
            Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => AnimeNewsDetailsScreen(news: news),
              ),
            );
          },
          child: Container(
            decoration: BoxDecoration(
              color: const Color(0xFF1B1F28),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: isSoon
                    ? Colors.orangeAccent.withOpacity(0.6)
                    : primaryColor.withOpacity(0.3),
                width: isSoon ? 2 : 1,
              ),
              boxShadow: [
                if (isSoon)
                  BoxShadow(
                    color: Colors.orangeAccent.withOpacity(0.3),
                    blurRadius: 15,
                    spreadRadius: 2,
                  )
              ],
            ),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: hasImage
                        ? Image.file(
                            File(news.imagePath!),
                            width: 80,
                            height: 110,
                            fit: BoxFit.cover,
                          )
                        : Container(
                            width: 80,
                            height: 110,
                            color: primaryColor.withOpacity(0.2),
                            child: Icon(Icons.movie, color: primaryColor),
                          ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          news.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 14,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Row(
                          children: [
                            Icon(Icons.calendar_today,
                                size: 13,
                                color: isSoon
                                    ? Colors.orangeAccent
                                    : Colors.cyan),
                            const SizedBox(width: 4),
                            Text(
                              _formatDate(news.releaseDate),
                              style: TextStyle(
                                fontSize: 11,
                                color: isSoon
                                    ? Colors.orangeAccent
                                    : Colors.cyan,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            const SizedBox(width: 8),
                            // 🆕 عداد تنازلي حي
                            LiveCountdown(
                              targetDate: news.releaseDate,
                              compact: true,
                              color: isSoon
                                  ? Colors.orangeAccent
                                  : Colors.cyan,
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        if (news.format.isNotEmpty || news.episodes > 0)
                          Text(
                            '${news.format}${news.episodes > 0 ? " • ${news.episodes} حلقة" : ""}',
                            style: const TextStyle(
                                fontSize: 11, color: Colors.white54),
                          ),
                        if (news.studios.isNotEmpty) ...[
                          const SizedBox(height: 2),
                          Text(
                            '🎬 ${news.studios}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                                fontSize: 11, color: Colors.white60),
                          ),
                        ],
                        if (news.genres.isNotEmpty) ...[
                          const SizedBox(height: 4),
                          Wrap(
                            spacing: 4,
                            runSpacing: 4,
                            children: news.genres
                                .split('،')
                                .take(3)
                                .map((g) => Container(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 6, vertical: 2),
                                      decoration: BoxDecoration(
                                        color:
                                            primaryColor.withOpacity(0.15),
                                        borderRadius:
                                            BorderRadius.circular(6),
                                        border: Border.all(
                                            color: primaryColor
                                                .withOpacity(0.3)),
                                      ),
                                      child: Text(
                                        g.trim(),
                                        style: const TextStyle(
                                            fontSize: 9,
                                            color: Colors.white70),
                                      ),
                                    ))
                                .toList(),
                          ),
                        ],
                        if (news.synopsis.isNotEmpty) ...[
                          const SizedBox(height: 6),
                          Text(
                            news.synopsis,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                                fontSize: 10,
                                color: Colors.white38,
                                height: 1.4),
                          ),
                        ],
                      ],
                    ),
                  ),
                  // سهم يدل على إمكانية النقر
                  const Padding(
                    padding: EdgeInsets.only(left: 4, top: 40),
                    child: Icon(Icons.arrow_forward_ios,
                        size: 14, color: Colors.white38),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  String _formatDate(DateTime d) {
    final months = [
      'يناير', 'فبراير', 'مارس', 'أبريل', 'مايو', 'يونيو',
      'يوليو', 'أغسطس', 'سبتمبر', 'أكتوبر', 'نوفمبر', 'ديسمبر'
    ];
    return '${d.day} ${months[d.month - 1]} ${d.year}';
  }
}