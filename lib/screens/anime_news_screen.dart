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
import 'watchlist_item_screen.dart';

class AnimeNewsScreen extends StatefulWidget {
  /// 🆕 التبويب الافتراضي (0=الأخبار, 1=المتابعة, 2=التأشيرات)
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
      case 1: return Icons.grid_view_rounded;
      case 2: return Icons.view_carousel_outlined;
      case 3: return Icons.view_headline;
      default: return Icons.view_agenda_outlined;
    }
  }

  String _viewModeLabel() {
    switch (_viewMode) {
      case 1: return 'شبكة 2×2';
      case 2: return 'سينمائي';
      case 3: return 'مضغوط';
      default: return 'قائمة';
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

  // 🆕 إلغاء التأشير من تبويب التأشيرات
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

  // 🆕 فتح صفحة المعاينة
  void _openMarkedItem(MarkedAnime m) {
    final rec = RecommendationItem(
      malId: m.malId,
      title: m.title,
      imageUrl: m.imageUrl,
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
          if (_tabController.index == 0 && _news.isNotEmpty)
            IconButton(
              tooltip: 'العرض: ${_viewModeLabel()}',
              icon: Icon(_