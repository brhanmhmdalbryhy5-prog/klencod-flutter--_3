import 'dart:io';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/app_events.dart';
import '../main.dart';
import '../models/anime_extra.dart';
import '../models/anime_news.dart';
import '../models/marked_anime.dart';
import '../models/watchlist_item.dart';
import '../services/anime_news_service.dart';
import '../services/marked_anime_service.dart';
import '../services/news_fetch_manager.dart';
import '../services/translation_service.dart';
import '../services/watchlist_service.dart';
import '../widgets/live_countdown.dart';
import 'anime_news_details_screen.dart';
import 'media_preview_screen.dart';
import 'rss_news_screen.dart';
import 'watchlist_item_screen.dart';

class AnimeNewsScreen extends StatefulWidget {
  final int initialTab;

  const AnimeNewsScreen({super.key, this.initialTab = 0});

  @override
  State<AnimeNewsScreen> createState() => _AnimeNewsScreenState();
}

class _AnimeNewsScreenState extends State<AnimeNewsScreen>
    with SingleTickerProviderStateMixin {
  final AnimeNewsService _service = AnimeNewsService();
  final NewsFetchManager _manager = NewsFetchManager();
  final WatchlistService _watchlistService = WatchlistService();
  final MarkedAnimeService _markedService = MarkedAnimeService();

  late TabController _tabController;

  List<AnimeNews> _news = [];
  List<WatchlistItem> _watchlist = [];
  List<MarkedAnime> _markedItems = [];
  Set<int> _markedIds = {};
  DateTime? _lastFetch;
  bool _loading = true;

  static const String _viewModeKey = 'news_view_mode';
  int _viewMode = 0;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(
      length: 3,
      vsync: this,
      initialIndex: widget.initialTab,
    );
    _tabController.addListener(() => setState(() {}));
    _loadViewMode();
    _load();
    _manager.restoreIfAny();
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  Future<void> _loadViewMode() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (!mounted) return;
      setState(() {
        _viewMode = prefs.getInt(_viewModeKey) ?? 0;
      });
    } catch (_) {}
  }

  Future<void> _saveViewMode() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt(_viewModeKey, _viewMode);
    } catch (_) {}
  }

  void _cycleViewMode() {
    HapticFeedback.lightImpact();
    setState(() {
      _viewMode = (_viewMode + 1) % 4;
    });
    _saveViewMode();
  }

  IconData _viewModeIcon() {
    switch (_viewMode) {
      case 1:
        return Icons.grid_view_rounded;
      case 2:
        return Icons.view_carousel_outlined;
      case 3:
        return Icons.view_headline;
      default:
        return Icons.view_agenda_outlined;
    }
  }

  String _viewModeLabel() {
    switch (_viewMode) {
      case 1:
        return 'شبكة 2×2';
      case 2:
        return 'سينمائي';
      case 3:
        return 'مضغوط';
      default:
        return 'قائمة';
    }
  }

  Future<void> _load() async {
    final news = await _service.loadNews();
    final lf = await _service.getLastFetch();
    final watchlist = await _watchlistService.load();

    try {
      await _markedService.syncWithLatestNews(news);
    } catch (_) {}

    final marked = await _markedService.getAll();

    if (!mounted) return;
    setState(() {
      _news = news;
      _lastFetch = lf;
      _watchlist = watchlist;
      _markedItems = marked;
      _markedIds = marked.map((m) => m.malId).toSet();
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
        content: const Text('سيتم حذف كل الأنميات القادمة المحفوظة والصور.'),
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

  Future<void> _toggleMark(AnimeNews news) async {
    HapticFeedback.lightImpact();
    final isCurrentlyMarked = _markedIds.contains(news.malId);

    if (isCurrentlyMarked) {
      await _markedService.unmarkAnime(news.malId);
      if (mounted) {
        setState(() => _markedIds.remove(news.malId));
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('🔕 تم إلغاء التأشير'),
            duration: Duration(seconds: 1),
          ),
        );
      }
      await _load();
      return;
    }

    await _markedService.markAnime(news);
    if (mounted) setState(() => _markedIds.add(news.malId));

    if (news.isReleased) {
      await _markedService.markAsNotified(news.malId);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('✅ "${news.displayTitle}" نزل بالفعل!'),
            backgroundColor: Colors.green,
            duration: const Duration(seconds: 2),
          ),
        );
      }
    } else {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('🔔 سنُشعرك عند نزول "${news.displayTitle}"'),
            backgroundColor: Colors.cyan,
            duration: const Duration(seconds: 2),
          ),
        );
      }
    }
    await _load();
  }

  Future<void> _addNewsToWatchlist(AnimeNews news) async {
    final exists = _watchlist.any((w) => w.malId == news.malId);
    if (exists) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('موجود بالفعل في قائمة المتابعة')),
      );
      return;
    }

    HapticFeedback.lightImpact();

    String? localImage;
    if (news.imagePath != null && File(news.imagePath!).existsSync()) {
      localImage = news.imagePath;
    } else if (news.imageUrl != null && news.imageUrl!.isNotEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
            content: Text('جارٍ تحميل الصورة...'),
            duration: Duration(seconds: 1)),
      );
      localImage = await _watchlistService.downloadImage(news.imageUrl!);
    }

    String? arabicTitle = news.arabicTitle;
    String? arabicSynopsis = news.arabicSynopsis;
    try {
      if (arabicTitle == null || arabicTitle.isEmpty) {
        arabicTitle = await TranslationService.translate(news.title);
      }
      if ((arabicSynopsis == null || arabicSynopsis.isEmpty) &&
          news.synopsis.isNotEmpty) {
        arabicSynopsis =
            await TranslationService.translate(news.synopsis);
      }
    } catch (_) {}

    final item = WatchlistItem(
      id: DateTime.now().microsecondsSinceEpoch.toString(),
      title: news.title,
      arabicTitle: arabicTitle,
      imageUrl: news.imageUrl,
      imagePath: localImage,
      malId: news.malId,
      format: news.format,
      episodes: news.episodes,
      genres: TranslationService.translateGenres(news.genres),
      studios: news.studios,
      synopsis: news.synopsis,
      arabicSynopsis: arabicSynopsis,
      score: news.score,
      releaseDate: news.releaseDate,
      addedAt: DateTime.now(),
    );

    await _watchlistService.add(item);
    await _load();

    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('✅ أضيف إلى قائمة المتابعة'),
        backgroundColor: Colors.green,
      ),
    );
  }

  Future<void> _unmarkItem(MarkedAnime m) async {
    HapticFeedback.lightImpact();
    await _markedService.unmarkAnime(m.malId);
    await _load();
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('🔕 تم إلغاء التأشير'),
          duration: Duration(seconds: 1),
        ),
      );
    }
  }

  void _openMarkedItem(MarkedAnime m) {
    final rec = RecommendationItem(
      malId: m.malId,
      title: m.title,
      imageUrl: m.imageUrl,
      imagePath: m.imagePath,
      mediaType: 'ANIME',
    );
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => MediaPreviewScreen(item: rec)),
    ).then((_) => _load());
  }

  @override
  Widget build(BuildContext context) {
    final primaryColor = primaryColorNotifier.value;

    return Scaffold(
      backgroundColor: const Color(0xFF111318),
      appBar: AppBar(
        backgroundColor: primaryColor,
        foregroundColor: Colors.white,
        title: const Text('أخبار الأنمي',
            style: TextStyle(fontWeight: FontWeight.bold)),
        centerTitle: true,
        actions: [
          // 🆕 زر أخبار RSS (يظهر دائماً في شريط الأدوات)
          IconButton(
            tooltip: 'أخبار من المواقع',
            icon: const Icon(Icons.rss_feed, color: Colors.orangeAccent),
            onPressed: () {
              Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const RssNewsScreen()),
              );
            },
          ),
          if (_tabController.index == 0 && _news.isNotEmpty)
            IconButton(
              tooltip: 'العرض: ${_viewModeLabel()}',
              icon: Icon(_viewModeIcon()),
              onPressed: _cycleViewMode,
            ),
          if (_tabController.index == 0 && _news.isNotEmpty)
            IconButton(
              tooltip: 'مسح الأخبار',
              icon: const Icon(Icons.delete_sweep),
              onPressed: _confirmClear,
            ),
        ],
        bottom: TabBar(
          controller: _tabController,
          indicatorColor: Colors.white,
          labelColor: Colors.white,
          unselectedLabelColor: Colors.white70,
          tabs: [
            Tab(
              icon: const Icon(Icons.newspaper, size: 20),
              text: 'الأخبار (${_news.length})',
            ),
            Tab(
              icon: const Icon(Icons.bookmark, size: 20),
              text: 'المتابعة (${_watchlist.length})',
            ),
            Tab(
              icon: const Icon(Icons.notifications_active, size: 20),
              text: 'التأشيرات (${_markedItems.length})',
            ),
          ],
        ),
      ),
      floatingActionButton: ValueListenableBuilder<NewsProgress?>(
        valueListenable: _manager.progress,
        builder: (context, p, _) {
          if (p != null && p.running) return const SizedBox.shrink();

          if (_tabController.index == 2) return const SizedBox.shrink();

          if (_tabController.index == 1) {
            return FloatingActionButton.extended(
              onPressed: () async {
                await Navigator.push(
                  context,
                  MaterialPageRoute(
                      builder: (_) => const WatchlistItemScreen()),
                );
                _load();
              },
              backgroundColor: primaryColor,
              foregroundColor: Colors.white,
              icon: const Icon(Icons.add),
              label: const Text('إضافة جديد'),
            );
          }

          return FloatingActionButton.extended(
            onPressed: _startFetch,
            backgroundColor: primaryColor,
            foregroundColor: Colors.white,
            icon: const Icon(Icons.download),
            label: const Text('جلب الأخبار'),
          );
        },
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : TabBarView(
              controller: _tabController,
              children: [
                _buildNewsTab(primaryColor),
                _buildWatchlistTab(primaryColor),
                _buildMarkedTab(primaryColor),
              ],
            ),
    );
  }

  // ══════════════════════════════════════════════════════════════
  // تبويب الأخبار
  // ══════════════════════════════════════════════════════════════
  Widget _buildNewsTab(Color primaryColor) {
    return Column(
      children: [
        ValueListenableBuilder<NewsProgress?>(
          valueListenable: _manager.progress,
          builder: (context, p, _) {
            if (p == null) return const SizedBox.shrink();
            return _buildStatusCard(p, primaryColor);
          },
        ),
        if (_news.isNotEmpty)
          Container(
            margin: const EdgeInsets.fromLTRB(14, 8, 14, 0),
            padding:
                const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            decoration: BoxDecoration(
              color: Colors.black26,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: Colors.white10),
            ),
            child: Row(
              children: [
                Icon(_viewModeIcon(), size: 14, color: Colors.white60),
                const SizedBox(width: 6),
                Text('العرض: ${_viewModeLabel()}',
                    style: const TextStyle(
                        fontSize: 10, color: Colors.white60)),
                const Spacer(),
                if (_markedIds.isNotEmpty)
                  Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 8, vertical: 2),
                    decoration: BoxDecoration(
                      color: Colors.amber.withOpacity(0.2),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.notifications_active,
                            size: 10, color: Colors.amber),
                        const SizedBox(width: 3),
                        Text('${_markedIds.length}',
                            style: const TextStyle(
                                fontSize: 10,
                                color: Colors.amber,
                                fontWeight: FontWeight.bold)),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        Expanded(
          child: _news.isEmpty
              ? _buildEmptyNewsState(primaryColor)
              : RefreshIndicator(
                  onRefresh: _load,
                  child: _buildNewsContent(primaryColor),
                ),
        ),
      ],
    );
  }

  Widget _buildNewsContent(Color primaryColor) {
    switch (_viewMode) {
      case 1:
        return _buildGrid2View(primaryColor);
      case 2:
        return _buildCinematicView(primaryColor);
      case 3:
        return _buildCompactView(primaryColor);
      case 0:
      default:
        return _buildListView(primaryColor);
    }
  }

  // ─── قائمة ───
  Widget _buildListView(Color primaryColor) {
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(14, 8, 14, 90),
      itemCount: _news.length,
      itemBuilder: (context, index) =>
          _buildListCard(_news[index], primaryColor),
    );
  }

  Widget _buildListCard(AnimeNews news, Color primaryColor) {
    final hasImage =
        news.imagePath != null && File(news.imagePath!).existsSync();
    final isSoon = news.isSoon;
    final isInWatchlist = _watchlist.any((w) => w.malId == news.malId);
    final isMarked = _markedIds.contains(news.malId);
    final isReleased = news.isReleased;

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: () async {
            await Navigator.push(
              context,
              MaterialPageRoute(
                  builder: (_) => AnimeNewsDetailsScreen(news: news)),
            );
            _load();
          },
          child: Container(
            decoration: BoxDecoration(
              color: const Color(0xFF1B1F28),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: isMarked
                    ? Colors.amber.withOpacity(0.7)
                    : isSoon
                        ? Colors.orangeAccent.withOpacity(0.6)
                        : primaryColor.withOpacity(0.3),
                width: isMarked ? 2 : (isSoon ? 2 : 1),
              ),
              boxShadow: [
                if (isMarked)
                  BoxShadow(
                      color: Colors.amber.withOpacity(0.3),
                      blurRadius: 15,
                      spreadRadius: 2)
                else if (isSoon)
                  BoxShadow(
                      color: Colors.orangeAccent.withOpacity(0.3),
                      blurRadius: 15,
                      spreadRadius: 2),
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
                        ? Image.file(File(news.imagePath!),
                            width: 80, height: 110, fit: BoxFit.cover)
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
                        Row(children: [
                          Expanded(
                            child: Text(news.displayTitle,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                    fontWeight: FontWeight.bold,
                                    fontSize: 14)),
                          ),
                          if (isMarked)
                            Container(
                              margin: const EdgeInsets.only(left: 6),
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 6, vertical: 2),
                              decoration: BoxDecoration(
                                color: Colors.amber.withOpacity(0.2),
                                borderRadius: BorderRadius.circular(6),
                                border: Border.all(
                                    color: Colors.amber.withOpacity(0.5)),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                      isReleased
                                          ? Icons.check_circle
                                          : Icons.notifications_active,
                                      size: 10,
                                      color: isReleased
                                          ? Colors.greenAccent
                                          : Colors.amber),
                                  const SizedBox(width: 3),
                                  Text(isReleased ? 'نزل' : 'مؤشَّر',
                                      style: TextStyle(
                                          fontSize: 8,
                                          fontWeight: FontWeight.bold,
                                          color: isReleased
                                              ? Colors.greenAccent
                                              : Colors.amber)),
                                ],
                              ),
                            ),
                        ]),
                        const SizedBox(height: 6),
                        Row(children: [
                          Icon(Icons.calendar_today,
                              size: 13,
                              color: isSoon
                                  ? Colors.orangeAccent
                                  : Colors.cyan),
                          const SizedBox(width: 4),
                          Text(_formatDate(news.releaseDate),
                              style: TextStyle(
                                  fontSize: 11,
                                  color: isSoon
                                      ? Colors.orangeAccent
                                      : Colors.cyan,
                                  fontWeight: FontWeight.bold)),
                          const SizedBox(width: 8),
                          LiveCountdown(
                              targetDate: news.releaseDate,
                              compact: true,
                              color: isSoon
                                  ? Colors.orangeAccent
                                  : Colors.cyan),
                        ]),
                        const SizedBox(height: 6),
                        if (news.format.isNotEmpty || news.episodes > 0)
                          Text(
                              '${news.format}${news.episodes > 0 ? " • ${news.episodes} حلقة" : ""}',
                              style: const TextStyle(
                                  fontSize: 11,
                                  color: Colors.white54)),
                        if (news.studios.isNotEmpty) ...[
                          const SizedBox(height: 2),
                          Text('🎬 ${news.studios}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                  fontSize: 11,
                                  color: Colors.white60)),
                        ],
                      ],
                    ),
                  ),
                  Column(children: [
                    IconButton(
                      tooltip: isMarked
                          ? 'إلغاء التأشير'
                          : 'ذكّرني عند النزول',
                      icon: Icon(
                          isMarked
                              ? Icons.notifications_active
                              : Icons.notifications_none,
                          color: isMarked
                              ? (isReleased
                                  ? Colors.greenAccent
                                  : Colors.amber)
                              : primaryColor,
                          size: 22),
                      onPressed: () => _toggleMark(news),
                    ),
                    IconButton(
                      tooltip: isInWatchlist
                          ? 'في قائمة المتابعة'
                          : 'أضف لقائمة المتابعة',
                      icon: Icon(
                          isInWatchlist
                              ? Icons.bookmark
                              : Icons.bookmark_border,
                          color: isInWatchlist
                              ? Colors.greenAccent
                              : primaryColor,
                          size: 22),
                      onPressed: isInWatchlist
                          ? null
                          : () => _addNewsToWatchlist(news),
                    ),
                    const Icon(Icons.arrow_forward_ios,
                        size: 12, color: Colors.white38),
                  ]),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  // ─── شبكة 2×2 ───
  Widget _buildGrid2View(Color primaryColor) {
    return GridView.builder(
      padding: const EdgeInsets.fromLTRB(14, 8, 14, 90),
      itemCount: _news.length,
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 2,
        crossAxisSpacing: 10,
        mainAxisSpacing: 12,
        childAspectRatio: 0.62,
      ),
      itemBuilder: (context, index) =>
          _buildGrid2Card(_news[index], primaryColor),
    );
  }

  Widget _buildGrid2Card(AnimeNews news, Color primaryColor) {
    final hasImage =
        news.imagePath != null && File(news.imagePath!).existsSync();
    final isSoon = news.isSoon;
    final isInWatchlist = _watchlist.any((w) => w.malId == news.malId);
    final isMarked = _markedIds.contains(news.malId);
    final isReleased = news.isReleased;

    return Container(
      decoration: BoxDecoration(
        color: const Color(0xFF1B1F28),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: isMarked
              ? Colors.amber.withOpacity(0.7)
              : isSoon
                  ? Colors.orangeAccent.withOpacity(0.6)
                  : primaryColor.withOpacity(0.3),
          width: isMarked ? 2 : (isSoon ? 2 : 1),
        ),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () async {
          await Navigator.push(
            context,
            MaterialPageRoute(
                builder: (_) => AnimeNewsDetailsScreen(news: news)),
          );
          _load();
        },
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: Stack(fit: StackFit.expand, children: [
                ClipRRect(
                  borderRadius: const BorderRadius.vertical(
                      top: Radius.circular(13)),
                  child: hasImage
                      ? Image.file(File(news.imagePath!),
                          fit: BoxFit.cover)
                      : Container(
                          color: primaryColor.withOpacity(0.2),
                          child: Icon(Icons.movie,
                              color: primaryColor, size: 40)),
                ),
                if (isMarked)
                  Positioned(
                    top: 6,
                    right: 6,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 6, vertical: 3),
                      decoration: BoxDecoration(
                        color: Colors.black87,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                            color: isReleased
                                ? Colors.greenAccent
                                : Colors.amber),
                      ),
                      child: Icon(
                          isReleased
                              ? Icons.check_circle
                              : Icons.notifications_active,
                          size: 11,
                          color: isReleased
                              ? Colors.greenAccent
                              : Colors.amber),
                    ),
                  ),
                Positioned(
                  top: 6,
                  left: 6,
                  child: Material(
                    color: Colors.black54,
                    borderRadius: BorderRadius.circular(20),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(20),
                      onTap: isInWatchlist
                          ? null
                          : () => _addNewsToWatchlist(news),
                      child: Padding(
                        padding: const EdgeInsets.all(6),
                        child: Icon(
                            isInWatchlist
                                ? Icons.bookmark
                                : Icons.bookmark_border,
                            color: isInWatchlist
                                ? Colors.greenAccent
                                : Colors.white,
                            size: 16),
                      ),
                    ),
                  ),
                ),
              ]),
            ),
            Padding(
              padding: const EdgeInsets.all(8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(news.displayTitle,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          fontWeight: FontWeight.bold, fontSize: 12)),
                  const SizedBox(height: 4),
                  Row(children: [
                    Icon(Icons.calendar_today,
                        size: 11,
                        color: isSoon
                            ? Colors.orangeAccent
                            : Colors.cyan),
                    const SizedBox(width: 3),
                    Expanded(
                      child: Text(_formatDate(news.releaseDate),
                          style: TextStyle(
                              fontSize: 10,
                              color: isSoon
                                  ? Colors.orangeAccent
                                  : Colors.cyan,
                              fontWeight: FontWeight.bold),
                          overflow: TextOverflow.ellipsis),
                    ),
                  ]),
                  const SizedBox(height: 3),
                  LiveCountdown(
                      targetDate: news.releaseDate,
                      compact: true,
                      color:
                          isSoon ? Colors.orangeAccent : Colors.cyan),
                  const SizedBox(height: 4),
                  Row(children: [
                    Expanded(
                      child: Text(
                          news.format.isNotEmpty ? news.format : '—',
                          style: const TextStyle(
                              fontSize: 9, color: Colors.white54),
                          overflow: TextOverflow.ellipsis),
                    ),
                    IconButton(
                      tooltip: isMarked
                          ? 'إلغاء التأشير'
                          : 'ذكّرني عند النزول',
                      icon: Icon(
                          isMarked
                              ? Icons.notifications_active
                              : Icons.notifications_none,
                          color: isMarked
                              ? (isReleased
                                  ? Colors.greenAccent
                                  : Colors.amber)
                              : primaryColor,
                          size: 18),
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(),
                      onPressed: () => _toggleMark(news),
                    ),
                  ]),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ─── سينمائي ───
  Widget _buildCinematicView(Color primaryColor) {
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(14, 8, 14, 90),
      itemCount: _news.length,
      itemBuilder: (context, index) =>
          _buildCinematicCard(_news[index], primaryColor),
    );
  }

  Widget _buildCinematicCard(AnimeNews news, Color primaryColor) {
    final hasImage =
        news.imagePath != null && File(news.imagePath!).existsSync();
    final isSoon = news.isSoon;
    final isInWatchlist = _watchlist.any((w) => w.malId == news.malId);
    final isMarked = _markedIds.contains(news.malId);
    final isReleased = news.isReleased;

    return GestureDetector(
      onTap: () async {
        await Navigator.push(
          context,
          MaterialPageRoute(
              builder: (_) => AnimeNewsDetailsScreen(news: news)),
        );
        _load();
      },
      child: Container(
        height: 220,
        margin: const EdgeInsets.only(bottom: 14),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(20),
          boxShadow: [
            BoxShadow(
              color: (isMarked
                      ? Colors.amber
                      : isSoon
                          ? Colors.orangeAccent
                          : primaryColor)
                  .withOpacity(0.4),
              blurRadius: 20,
              spreadRadius: 3,
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(20),
          child: Stack(fit: StackFit.expand, children: [
            if (hasImage)
              Image.file(File(news.imagePath!), fit: BoxFit.cover)
            else
              Container(
                  color: primaryColor.withOpacity(0.3),
                  child: Icon(Icons.movie,
                      color: primaryColor, size: 60)),
            Container(
                decoration: const BoxDecoration(
                    gradient: LinearGradient(
                        colors: [
                  Colors.transparent,
                  Colors.black87,
                  Colors.black
                ],
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        stops: [0.3, 0.7, 1.0]))),
            if (isMarked || isSoon)
              Container(
                  decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(
                          color: isMarked
                              ? Colors.amber
                              : Colors.orangeAccent,
                          width: 2.5))),
            if (isMarked)
              Positioned(
                top: 10,
                right: 10,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                      horizontal: 10, vertical: 5),
                  decoration: BoxDecoration(
                    color: Colors.black87,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                        color: isReleased
                            ? Colors.greenAccent
                            : Colors.amber),
                  ),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    Icon(
                        isReleased
                            ? Icons.check_circle
                            : Icons.notifications_active,
                        size: 13,
                        color: isReleased
                            ? Colors.greenAccent
                            : Colors.amber),
                    const SizedBox(width: 4),
                    Text(isReleased ? 'نزل' : 'مؤشَّر',
                        style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.bold,
                            color: isReleased
                                ? Colors.greenAccent
                                : Colors.amber)),
                  ]),
                ),
              ),
            Positioned(
              top: 10,
              left: 10,
              child: Column(children: [
                _cinematicButton(
                  icon: isMarked
                      ? Icons.notifications_active
                      : Icons.notifications_none,
                  color: isMarked
                      ? (isReleased
                          ? Colors.greenAccent
                          : Colors.amber)
                      : Colors.white,
                  onTap: () => _toggleMark(news),
                ),
                const SizedBox(height: 8),
                _cinematicButton(
                  icon: isInWatchlist
                      ? Icons.bookmark
                      : Icons.bookmark_border,
                  color: isInWatchlist
                      ? Colors.greenAccent
                      : Colors.white,
                  onTap: isInWatchlist
                      ? null
                      : () => _addNewsToWatchlist(news),
                ),
              ]),
            ),
            Positioned(
              left: 14,
              right: 14,
              bottom: 14,
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(news.displayTitle,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.bold,
                            color: Colors.white,
                            shadows: [
                              Shadow(
                                  color: Colors.black87,
                                  blurRadius: 10)
                            ])),
                    const SizedBox(height: 6),
                    Row(children: [
                      Icon(Icons.calendar_today,
                          size: 13,
                          color: isSoon
                              ? Colors.orangeAccent
                              : Colors.cyan),
                      const SizedBox(width: 4),
                      Text(_formatDate(news.releaseDate),
                          style: TextStyle(
                              fontSize: 12,
                              color: isSoon
                                  ? Colors.orangeAccent
                                  : Colors.cyan,
                              fontWeight: FontWeight.bold)),
                      const SizedBox(width: 8),
                      LiveCountdown(
                          targetDate: news.releaseDate,
                          compact: true,
                          color: isSoon
                              ? Colors.orangeAccent
                              : Colors.cyan),
                    ]),
                    const SizedBox(height: 4),
                    if (news.format.isNotEmpty || news.episodes > 0)
                      Text(
                          '${news.format}${news.episodes > 0 ? " • ${news.episodes} حلقة" : ""}',
                          style: const TextStyle(
                              fontSize: 11, color: Colors.white70)),
                  ]),
            ),
          ]),
        ),
      ),
    );
  }

  Widget _cinematicButton(
      {required IconData icon,
      required Color color,
      VoidCallback? onTap}) {
    return Material(
      color: Colors.black54,
      borderRadius: BorderRadius.circular(30),
      child: InkWell(
        borderRadius: BorderRadius.circular(30),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(8),
          child: Icon(icon, color: color, size: 20),
        ),
      ),
    );
  }

  // ─── مضغوط ───
  Widget _buildCompactView(Color primaryColor) {
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(14, 8, 14, 90),
      itemCount: _news.length,
      itemBuilder: (context, index) =>
          _buildCompactCard(_news[index], primaryColor),
    );
  }

  Widget _buildCompactCard(AnimeNews news, Color primaryColor) {
    final hasImage =
        news.imagePath != null && File(news.imagePath!).existsSync();
    final isSoon = news.isSoon;
    final isInWatchlist = _watchlist.any((w) => w.malId == news.malId);
    final isMarked = _markedIds.contains(news.malId);
    final isReleased = news.isReleased;

    return Container(
      margin: const EdgeInsets.only(bottom: 6),
      decoration: BoxDecoration(
        color: const Color(0xFF1B1F28),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: isMarked
              ? Colors.amber.withOpacity(0.7)
              : isSoon
                  ? Colors.orangeAccent.withOpacity(0.6)
                  : Colors.white10,
          width: isMarked ? 2 : 1,
        ),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: () async {
          await Navigator.push(
            context,
            MaterialPageRoute(
                builder: (_) => AnimeNewsDetailsScreen(news: news)),
          );
          _load();
        },
        child: Padding(
          padding: const EdgeInsets.all(6),
          child: Row(children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: hasImage
                  ? Image.file(File(news.imagePath!),
                      width: 44, height: 56, fit: BoxFit.cover)
                  : Container(
                      width: 44,
                      height: 56,
                      color: primaryColor.withOpacity(0.2),
                      child: Icon(Icons.movie,
                          color: primaryColor, size: 20),
                    ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(children: [
                      Expanded(
                        child: Text(news.displayTitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 12)),
                      ),
                      if (isMarked)
                        Padding(
                          padding: const EdgeInsets.only(left: 4),
                          child: Icon(
                              isReleased
                                  ? Icons.check_circle
                                  : Icons.notifications_active,
                              size: 13,
                              color: isReleased
                                  ? Colors.greenAccent
                                  : Colors.amber),
                        ),
                    ]),
                    const SizedBox(height: 2),
                    Row(children: [
                      Icon(Icons.calendar_today,
                          size: 10,
                          color: isSoon
                              ? Colors.orangeAccent
                              : Colors.cyan),
                      const SizedBox(width: 3),
                      Text(_formatDate(news.releaseDate),
                          style: TextStyle(
                              fontSize: 10,
                              color: isSoon
                                  ? Colors.orangeAccent
                                  : Colors.cyan)),
                      const SizedBox(width: 6),
                      if (news.format.isNotEmpty)
                        Text(news.format,
                            style: const TextStyle(
                                fontSize: 9, color: Colors.white54)),
                    ]),
                  ]),
            ),
            IconButton(
              icon: Icon(
                  isMarked
                      ? Icons.notifications_active
                      : Icons.notifications_none,
                  color: isMarked
                      ? (isReleased
                          ? Colors.greenAccent
                          : Colors.amber)
                      : primaryColor,
                  size: 18),
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints(),
              onPressed: () => _toggleMark(news),
            ),
            IconButton(
              icon: Icon(
                  isInWatchlist
                      ? Icons.bookmark
                      : Icons.bookmark_border,
                  color: isInWatchlist
                      ? Colors.greenAccent
                      : primaryColor,
                  size: 18),
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints(),
              onPressed: isInWatchlist
                  ? null
                  : () => _addNewsToWatchlist(news),
            ),
          ]),
        ),
      ),
    );
  }

  // ══════════════════════════════════════════════════════════════
  // تبويب التأشيرات
  // ══════════════════════════════════════════════════════════════
  Widget _buildMarkedTab(Color primaryColor) {
    if (_markedItems.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(30),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.notifications_none,
                  size: 80, color: Colors.amber),
              const SizedBox(height: 16),
              const Text('لا توجد تأشيرات',
                  style: TextStyle(
                      fontSize: 18, fontWeight: FontWeight.bold)),
              const SizedBox(height: 8),
              const Text(
                'اضغط 🔔 في أي بطاقة خبر\nلتصلك هنا التنبيهات عند نزول الأنمي',
                textAlign: TextAlign.center,
                style: TextStyle(color: Colors.white54, height: 1.6),
              ),
              const SizedBox(height: 20),
              OutlinedButton.icon(
                onPressed: () {
                  _tabController.animateTo(0);
                },
                icon: const Icon(Icons.newspaper),
                label: const Text('اذهب للأخبار'),
              ),
            ],
          ),
        ),
      );
    }

    final pending = _markedItems
        .where((m) => m.isReleased && !m.isNotified)
        .toList()
      ..sort((a, b) => b.releaseDate.compareTo(a.releaseDate));
    final upcoming = _markedItems
        .where((m) => !m.isReleased)
        .toList()
      ..sort((a, b) => a.releaseDate.compareTo(b.releaseDate));
    final notified = _markedItems
        .where((m) => m.isNotified)
        .toList()
      ..sort((a, b) => b.releaseDate.compareTo(a.releaseDate));

    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(14, 10, 14, 90),
        children: [
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [
                  Colors.amber.withOpacity(0.2),
                  Colors.amber.withOpacity(0.05)
                ],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                  color: Colors.amber.withOpacity(0.4)),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: [
                _statBadge(Icons.notifications_active,
                    '${_markedItems.length}', 'الكل', Colors.amber),
                _statBadge(Icons.celebration, '${pending.length}',
                    'نزل حديثاً', Colors.greenAccent),
                _statBadge(Icons.event, '${upcoming.length}',
                    'قادم', Colors.cyan),
              ],
            ),
          ),
          const SizedBox(height: 14),
          if (pending.isNotEmpty) ...[
            _sectionHeader(
                '🎉 نزل حديثاً', Colors.greenAccent, pending.length),
            const SizedBox(height: 8),
            ...pending.map(
                (m) => _buildMarkedCard(m, primaryColor, highlight: true)),
            const SizedBox(height: 14),
          ],
          if (upcoming.isNotEmpty) ...[
            _sectionHeader('📅 قادم', Colors.cyan, upcoming.length),
            const SizedBox(height: 8),
            ...upcoming.map((m) => _buildMarkedCard(m, primaryColor)),
            const SizedBox(height: 14),
          ],
          if (notified.isNotEmpty) ...[
            _sectionHeader(
                '✅ تم التنبيه', Colors.white54, notified.length),
            const SizedBox(height: 8),
            ...notified
                .map((m) => _buildMarkedCard(m, primaryColor, dimmed: true)),
          ],
        ],
      ),
    );
  }

  Widget _sectionHeader(String title, Color color, int count) {
    return Row(children: [
      Text(title,
          style: TextStyle(
              color: color, fontSize: 14, fontWeight: FontWeight.bold)),
      const SizedBox(width: 6),
      Text('($count)',
          style: const TextStyle(color: Colors.white54, fontSize: 12)),
    ]);
  }

  Widget _buildMarkedCard(MarkedAnime m, Color primaryColor,
      {bool highlight = false, bool dimmed = false}) {
    final hasImage =
        m.imagePath != null && File(m.imagePath!).existsSync();
    final daysDiff = m.releaseDate.difference(DateTime.now()).inDays;
    final daysAgo = -daysDiff;

    String dateText;
    Color dateColor;
    IconData dateIcon;

    if (m.isReleased) {
      if (daysAgo == 0) {
        dateText = 'نزل اليوم';
        dateColor = Colors.greenAccent;
        dateIcon = Icons.celebration;
      } else if (daysAgo == 1) {
        dateText = 'نزل أمس';
        dateColor = Colors.greenAccent;
        dateIcon = Icons.celebration;
      } else {
        dateText = 'نزل قبل $daysAgo يوم';
        dateColor = Colors.greenAccent.withOpacity(0.7);
        dateIcon = Icons.check_circle;
      }
    } else {
      if (daysDiff == 0) {
        dateText = 'اليوم';
        dateColor = Colors.orange;
        dateIcon = Icons.event;
      } else if (daysDiff == 1) {
        dateText = 'غداً';
        dateColor = Colors.orange;
        dateIcon = Icons.event;
      } else {
        dateText = 'بعد $daysDiff يوم';
        dateColor = Colors.cyan;
        dateIcon = Icons.event;
      }
    }

    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        color: dimmed
            ? const Color(0xFF1B1F28).withOpacity(0.6)
            : const Color(0xFF1B1F28),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: highlight
              ? Colors.greenAccent.withOpacity(0.6)
              : Colors.amber.withOpacity(dimmed ? 0.2 : 0.4),
          width: highlight ? 2 : 1,
        ),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () => _openMarkedItem(m),
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Row(children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: hasImage
                  ? Image.file(File(m.imagePath!),
                      width: 55, height: 70, fit: BoxFit.cover)
                  : m.imageUrl != null
                      ? CachedNetworkImage(
                          imageUrl: m.imageUrl!,
                          width: 55,
                          height: 70,
                          fit: BoxFit.cover,
                          errorWidget: (_, __, ___) => Container(
                              width: 55,
                              height: 70,
                              color: primaryColor.withOpacity(0.2),
                              child:
                                  Icon(Icons.movie, color: primaryColor)),
                        )
                      : Container(
                          width: 55,
                          height: 70,
                          color: primaryColor.withOpacity(0.2),
                          child: Icon(Icons.movie, color: primaryColor),
                        ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(m.displayTitle,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 13,
                            color: dimmed
                                ? Colors.white70
                                : Colors.white)),
                    const SizedBox(height: 4),
                    Row(children: [
                      Icon(dateIcon, size: 12, color: dateColor),
                      const SizedBox(width: 4),
                      Text(dateText,
                          style: TextStyle(
                              color: dateColor,
                              fontSize: 11,
                              fontWeight: FontWeight.bold)),
                    ]),
                    const SizedBox(height: 2),
                    Text(_formatDate(m.releaseDate),
                        style: const TextStyle(
                            color: Colors.white54, fontSize: 10)),
                  ]),
            ),
            Column(children: [
              IconButton(
                tooltip: 'إلغاء التأشير',
                icon: const Icon(Icons.notifications_off,
                    color: Colors.redAccent, size: 20),
                onPressed: () => _unmarkItem(m),
              ),
              const Icon(Icons.arrow_forward_ios,
                  size: 12, color: Colors.white38),
            ]),
          ]),
        ),
      ),
    );
  }

  // ══════════════════════════════════════════════════════════════
  // بطاقة الحالة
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
                primaryColor.withOpacity(0.05)
              ],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: primaryColor.withOpacity(0.5)),
          boxShadow: [
            BoxShadow(
                color: primaryColor.withOpacity(0.3),
                blurRadius: 15,
                spreadRadius: 2)
          ],
        ),
        child: Column(children: [
          Row(children: [
            const SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(
                    strokeWidth: 2, color: Colors.cyan)),
            const SizedBox(width: 10),
            Expanded(
                child: Text(p.stage,
                    style: const TextStyle(
                        fontWeight: FontWeight.bold, fontSize: 13))),
            IconButton(
                tooltip: 'إلغاء',
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(),
                icon: const Icon(Icons.close,
                    color: Colors.redAccent, size: 20),
                onPressed: () => _manager.cancel()),
          ]),
          const SizedBox(height: 10),
          ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: LinearProgressIndicator(
                  value: p.total > 0 ? p.percent : null,
                  minHeight: 8,
                  backgroundColor: Colors.white12,
                  valueColor:
                      AlwaysStoppedAnimation<Color>(primaryColor))),
          const SizedBox(height: 8),
          Row(children: [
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
                        color: Colors.white70, fontSize: 11))),
            if (p.eta.inSeconds > 0)
              Text('~${p.eta.inSeconds}ث',
                  style:
                      const TextStyle(color: Colors.cyan, fontSize: 11)),
          ]),
          if (p.currentTitle != null && p.currentTitle!.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text('الآن: ${p.currentTitle}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                    color: Colors.white38, fontSize: 10)),
          ],
        ]),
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
              Row(children: [
                Icon(success ? Icons.check_circle : Icons.info,
                    color: color, size: 22),
                const SizedBox(width: 8),
                Expanded(
                    child: Text('تقرير آخر عملية',
                        style: TextStyle(
                            color: color,
                            fontWeight: FontWeight.bold,
                            fontSize: 13))),
                TextButton(
                  style: TextButton.styleFrom(
                      padding:
                          const EdgeInsets.symmetric(horizontal: 8),
                      minimumSize: const Size(0, 28)),
                  onPressed: () => _manager.clearState(),
                  child: const Text('إخفاء',
                      style: TextStyle(fontSize: 11)),
                ),
              ]),
              const SizedBox(height: 8),
              Wrap(spacing: 12, runSpacing: 6, children: [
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
              ]),
            ]),
      );
    }

    return const SizedBox.shrink();
  }

  Widget _statChip(
      IconData icon, String label, String value, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: color.withOpacity(0.12),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: color.withOpacity(0.3)),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(icon, size: 12, color: color),
        const SizedBox(width: 4),
        Text('$label: ',
            style: const TextStyle(
                color: Colors.white54, fontSize: 10)),
        Text(value,
            style: TextStyle(
                color: color,
                fontWeight: FontWeight.bold,
                fontSize: 11)),
      ]),
    );
  }

  String _fmtDuration(Duration d) {
    if (d.inMinutes > 0) return '${d.inMinutes}د ${d.inSeconds % 60}ث';
    return '${d.inSeconds}ث';
  }

  // ══════════════════════════════════════════════════════════════
  // تبويب قائمة المتابعة
  // ══════════════════════════════════════════════════════════════
  Widget _buildWatchlistTab(Color primaryColor) {
    if (_watchlist.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(30),
          child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(Icons.bookmark_border,
                    size: 80, color: primaryColor),
                const SizedBox(height: 16),
                const Text('قائمة المتابعة فارغة',
                    style: TextStyle(
                        fontSize: 18, fontWeight: FontWeight.bold)),
                const SizedBox(height: 8),
                const Text(
                  'أضف أسماء الأنميات التي تخطط لمشاهدتها\nواجلب صورها وبياناتها بضغطة زر',
                  textAlign: TextAlign.center,
                  style:
                      TextStyle(color: Colors.white54, height: 1.6),
                ),
                const SizedBox(height: 20),
                FilledButton.icon(
                  onPressed: () async {
                    await Navigator.push(
                        context,
                        MaterialPageRoute(
                            builder: (_) =>
                                const WatchlistItemScreen()));
                    _load();
                  },
                  style: FilledButton.styleFrom(
                      backgroundColor: primaryColor,
                      padding: const EdgeInsets.symmetric(
                          horizontal: 24, vertical: 12)),
                  icon: const Icon(Icons.add),
                  label: const Text('إضافة أول أنمي'),
                ),
              ]),
        ),
      );
    }

    final highPriority =
        _watchlist.where((i) => i.priority == 2).length;
    final totalViews =
        _watchlist.fold<int>(0, (s, i) => s + i.openCount);

    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(14, 10, 14, 90),
        children: [
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                  colors: [
                    primaryColor.withOpacity(0.2),
                    primaryColor.withOpacity(0.05)
                  ],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight),
              borderRadius: BorderRadius.circular(16),
              border:
                  Border.all(color: primaryColor.withOpacity(0.4)),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: [
                _statBadge(Icons.bookmark,
                    '${_watchlist.length}', 'الكل', primaryColor),
                _statBadge(Icons.priority_high, '$highPriority',
                    'أولوية عالية', Colors.orangeAccent),
                _statBadge(Icons.visibility, '$totalViews',
                    'مشاهدات', Colors.cyan),
              ],
            ),
          ),
          const SizedBox(height: 14),
          ..._watchlist
              .map((item) => _buildWatchlistCard(item, primaryColor)),
        ],
      ),
    );
  }

  Widget _statBadge(
      IconData icon, String value, String label, Color color) {
    return Column(children: [
      Icon(icon, color: color, size: 22),
      const SizedBox(height: 4),
      Text(value,
          style: TextStyle(
              color: color, fontSize: 18, fontWeight: FontWeight.w900)),
      Text(label,
          style: const TextStyle(
              color: Colors.white54, fontSize: 10)),
    ]);
  }

  Widget _buildWatchlistCard(WatchlistItem item, Color primaryColor) {
    final hasImage =
        item.imagePath != null && File(item.imagePath!).existsSync();

    Color priorityColor;
    switch (item.priority) {
      case 2:
        priorityColor = Colors.orangeAccent;
        break;
      case 0:
        priorityColor = Colors.white38;
        break;
      default:
        priorityColor = primaryColor;
    }

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: () async {
            await Navigator.push(
                context,
                MaterialPageRoute(
                    builder: (_) => WatchlistItemScreen(item: item)));
            _load();
          },
          child: Container(
            decoration: BoxDecoration(
              color: const Color(0xFF1B1F28),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                  color: priorityColor.withOpacity(0.4)),
            ),
            padding: const EdgeInsets.all(10),
            child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: hasImage
                        ? Image.file(File(item.imagePath!),
                            width: 70, height: 100, fit: BoxFit.cover)
                        : Container(
                            width: 70,
                            height: 100,
                            color: primaryColor.withOpacity(0.2),
                            child: Icon(Icons.movie,
                                color: primaryColor, size: 30)),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(item.displayTitle,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 13)),
                          const SizedBox(height: 4),
                          Row(children: [
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 6, vertical: 2),
                              decoration: BoxDecoration(
                                  color:
                                      priorityColor.withOpacity(0.15),
                                  borderRadius:
                                      BorderRadius.circular(6),
                                  border: Border.all(
                                      color: priorityColor
                                          .withOpacity(0.5))),
                              child: Text(item.priorityLabel,
                                  style: TextStyle(
                                      fontSize: 9,
                                      color: priorityColor,
                                      fontWeight: FontWeight.bold)),
                            ),
                            const SizedBox(width: 4),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 6, vertical: 2),
                              decoration: BoxDecoration(
                                  color: Colors.white10,
                                  borderRadius:
                                      BorderRadius.circular(6)),
                              child: Text(item.statusLabel,
                                  style: const TextStyle(
                                      fontSize: 9,
                                      color: Colors.white70,
                                      fontWeight: FontWeight.bold)),
                            ),
                            if (item.openCount > 0) ...[
                              const SizedBox(width: 6),
                              const Icon(Icons.visibility,
                                  size: 11, color: Colors.white38),
                              Text(' ${item.openCount}',
                                  style: const TextStyle(
                                      fontSize: 9,
                                      color: Colors.white38)),
                            ],
                          ]),
                          const SizedBox(height: 6),
                          if (item.format != null &&
                              item.format!.isNotEmpty)
                            Text(
                                '${item.format}${item.episodes != null && item.episodes! > 0 ? " • ${item.episodes} حلقة" : ""}',
                                style: const TextStyle(
                                    fontSize: 10,
                                    color: Colors.white54)),
                        ]),
                  ),
                  const Icon(Icons.arrow_forward_ios,
                      size: 12, color: Colors.white38),
                ]),
          ),
        ),
      ),
    );
  }

  Widget _buildEmptyNewsState(Color primaryColor) {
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
                'اضغط "جلب الأخبار" في الأسفل\nلبدء جلب الأنميات القادمة',
                textAlign: TextAlign.center,
                style: TextStyle(color: Colors.white54, height: 1.6),
              ),
            ]),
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