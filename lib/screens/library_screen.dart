import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/app_events.dart';
import '../main.dart';
import '../models/anime.dart';
import '../models/anime_extra.dart';
import '../services/storage_service.dart';
import '../services/anime_api_service.dart';
import '../services/anime_extra_service.dart';
import 'anime_details_screen.dart';

class LibraryScreen extends StatefulWidget {
  const LibraryScreen({super.key});
  @override
  State<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends State<LibraryScreen> {
  final StorageService storage = StorageService();
  final AnimeApiService apiService = AnimeApiService();
  final TextEditingController searchController = TextEditingController();
  final ImagePicker imagePicker = ImagePicker();

  final ScrollController _scrollController = ScrollController();
  bool _showBackToTop = false;

  static const String _sortKey = 'anime_library_sort';
  static const String _viewKey = 'anime_library_view';
  static const String _cinematicKey = 'anime_cinematic_enabled';

  bool _selectionMode = false;
  final Set<String> _selectedAnimeIds = {};
  bool _cinematicEnabled = false;

  bool _fetchingAllRecs = false;
  int _recsFetchProgress = 0;
  int _recsFetchTotal = 0;
  String _currentRecFetchTitle = '';
  bool _recCancelRequested = false;

  StreamSubscription? _eventSub;

  final List<String> allGenres = const [
    'أكشن', 'مغامرة', 'كوميدي', 'دراما', 'فانتازيا', 'رعب',
    'إيتشي', 'ميكا', 'غموض', 'رومانسي', 'خيال علمي', 'شريحة من الحياة',
    'رياضة', 'إثارة', 'حريم', 'مدرسي', 'شونين', 'سينين',
    'جوسي', 'شوجو', 'قوى خارقة', 'تاريخي', 'موسيقي', 'نفسي',
    'فامباير', 'سحر', 'حربي', 'فضاء', 'بوليسي', 'عائلي',
    'ألعاب', 'فنون قتالية', 'ساموراي', 'شياطين', 'إيسيكاي',
  ];

  List<Anime> animes = [];
  List<Anime> _allAnimes = [];
  String selectedStatus = 'الكل';
  String selectedType = 'الكل';
  String selectedMediaType = 'الكل';
  double selectedRatingFilter = 0;
  String searchText = '';
  String sortMode = 'newest';
  int viewMode = 0;
  bool loading = true;

  int? _advFromYear;
  int? _advToYear;
  List<String> _advGenres = [];

  final List<Color> colors = const [
    Color(0xFF741C2B), Color(0xFF247BA0), Color(0xFF8B65C6),
    Color(0xFFB87928), Color(0xFF27866F), Color(0xFFB34E68),
  ];

  @override
  void initState() {
    super.initState();
    loadAnimes();
    _loadLibraryPreferences();
    _subscribeToEvents();
    _scrollController.addListener(() {
      if (_scrollController.offset > 300 && !_showBackToTop) {
        setState(() => _showBackToTop = true);
      } else if (_scrollController.offset <= 300 && _showBackToTop) {
        setState(() => _showBackToTop = false);
      }
    });
  }

  void _subscribeToEvents() {
    _eventSub = AppEvents.stream.listen((event) {
      if (event == 'settings_changed' || event == 'continue_prefs_changed') {
        _loadLibraryPreferences();
      }
    });
  }

  @override
  void dispose() {
    _eventSub?.cancel();
    searchController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  void _onSearchChanged(String value) => setState(() => searchText = value);

  Future<void> _loadLibraryPreferences() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (!mounted) return;
      setState(() {
        sortMode = prefs.getString(_sortKey) ?? 'newest';
        viewMode = prefs.getInt(_viewKey) ?? 0;
        _cinematicEnabled = prefs.getBool(_cinematicKey) ?? false;
        if (!_cinematicEnabled && viewMode == 3) viewMode = 0;
      });
    } catch (_) {}
  }

  Future<void> _saveLibraryPreferences() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_sortKey, sortMode);
      await prefs.setInt(_viewKey, viewMode);
    } catch (_) {}
  }

  void _cycleViewMode() {
    HapticFeedback.lightImpact();
    setState(() {
      if (_cinematicEnabled) {
        viewMode = (viewMode + 1) % 5;
      } else {
        const modes = [0, 1, 2, 4];
        final idx = modes.indexOf(viewMode);
        viewMode = idx == -1 ? 0 : modes[(idx + 1) % modes.length];
      }
    });
    _saveLibraryPreferences();
  }

  Future<void> loadAnimes() async {
    try {
      final data = await storage.loadAnimes();
      if (!mounted) return;
      setState(() {
        _allAnimes = data;
        animes = data.where((a) => a.parentId == null).toList();
        loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => loading = false);
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('تعذر تحميل مكتبة الأنمي')));
    }
  }

  Route _createAnimatedRoute(Widget page) {
    return PageRouteBuilder(
      pageBuilder: (context, animation, secondaryAnimation) => page,
      transitionsBuilder: (context, animation, secondaryAnimation, child) {
        const begin = Offset(0.0, 1.0);
        const end = Offset.zero;
        const curve = Curves.easeInOutCubic;
        var tween = Tween(begin: begin, end: end).chain(CurveTween(curve: curve));
        return SlideTransition(position: animation.drive(tween),
          child: FadeTransition(opacity: animation, child: child));
      },
      transitionDuration: const Duration(milliseconds: 400),
    );
  }

  Future<void> _fetchAllRecommendations() async {
    if (_fetchingAllRecs) return;
    HapticFeedback.lightImpact();

    final allAnimes = await storage.loadAnimes();
    final missing = allAnimes
        .where((a) => !a.hasCachedRecommendations && a.title.trim().isNotEmpty)
        .toList();

    if (missing.isEmpty) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('✅ كل الأعمال لديها توصيات محفوظة'), backgroundColor: Colors.green),
        );
      }
      return;
    }

    final estimatedSeconds = (missing.length * 0.75).round();
    final estimateText = estimatedSeconds < 60
        ? '~$estimatedSeconds ثانية'
        : '~${(estimatedSeconds / 60).toStringAsFixed(1)} دقيقة';

    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF1B1F28),
        title: const Row(children: [
          Icon(Icons.recommend, color: Colors.cyan),
          SizedBox(width: 8),
          Text('تحميل التوصيات للجميع'),
        ]),
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('سيتم جلب التوصيات لـ ${missing.length} عمل.'),
          const SizedBox(height: 10),
          Text('⏱️ الوقت المتوقع: $estimateText', style: const TextStyle(color: Colors.white70)),
          const SizedBox(height: 6),
          const Text('💾 سيتم حفظ كل توصية محلياً بعد نجاحها', style: TextStyle(color: Colors.white70)),
          const SizedBox(height: 6),
          const Text('⚠️ يمكنك الإلغاء في أي وقت', style: TextStyle(color: Colors.orange, fontSize: 12)),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: primaryColorNotifier.value),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('ابدأ التحميل'),
          ),
        ],
      ),
    );

    if (confirm != true) return;

    setState(() {
      _fetchingAllRecs = true;
      _recsFetchProgress = 0;
      _recsFetchTotal = missing.length;
      _currentRecFetchTitle = '';
      _recCancelRequested = false;
    });

    if (!mounted) return;
    showDialog(
      context: context, barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          backgroundColor: const Color(0xFF1B1F28),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            const Icon(Icons.recommend, size: 50, color: Colors.cyan),
            const SizedBox(height: 16),
            const Text('جاري جلب التوصيات...', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
            const SizedBox(height: 12),
            Text(_currentRecFetchTitle.isEmpty ? 'جاري التحضير...' : _currentRecFetchTitle,
              style: const TextStyle(color: Colors.white60, fontSize: 12),
              maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center),
            const SizedBox(height: 12),
            ClipRRect(borderRadius: BorderRadius.circular(8),
              child: LinearProgressIndicator(
                value: _recsFetchTotal > 0 ? _recsFetchProgress / _recsFetchTotal : 0,
                minHeight: 10, backgroundColor: Colors.white12,
                valueColor: AlwaysStoppedAnimation<Color>(primaryColorNotifier.value),
              ),
            ),
            const SizedBox(height: 8),
            Text('$_recsFetchProgress / $_recsFetchTotal',
              style: const TextStyle(color: Colors.white54, fontSize: 12)),
            const SizedBox(height: 16),
            if (!_recCancelRequested)
              TextButton.icon(
                onPressed: () {
                  setState(() => _recCancelRequested = true);
                  setDialogState(() {});
                },
                icon: const Icon(Icons.cancel, color: Colors.redAccent),
                label: const Text('إلغاء', style: TextStyle(color: Colors.redAccent)),
              )
            else
              const Text('سيتم الإلغاء بعد العمل الحالي...',
                style: TextStyle(color: Colors.orange, fontSize: 11)),
          ]),
        ),
      ),
    );

    int successCount = 0;
    int failCount = 0;
    final service = AnimeExtraService();
    final allList = await storage.loadAnimes();

    for (int i = 0; i < missing.length; i++) {
      if (_recCancelRequested) break;
      final anime = missing[i];
      if (mounted) setState(() => _currentRecFetchTitle = anime.title);
      try {
        final recs = await service.fetchRecommendations(anime);
        if (recs.isNotEmpty) {
          final idx = allList.indexWhere((a) => a.id == anime.id);
          if (idx != -1) {
            allList[idx].cachedRecommendations = recs.map((r) => r.toMap()).toList();
            allList[idx].recommendationsUpdatedAt = DateTime.now().millisecondsSinceEpoch;
            await storage.saveAnimes(allList);
            successCount++;
          }
        } else {
          failCount++;
        }
      } catch (_) {
        failCount++;
      }
      if (mounted) setState(() => _recsFetchProgress = i + 1);
    }

    if (mounted) Navigator.pop(context);
    if (mounted) {
      setState(() { _fetchingAllRecs = false; _currentRecFetchTitle = ''; });
      await loadAnimes();
      if (mounted) {
        final wasCancelled = _recCancelRequested;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(wasCancelled
                ? 'ألغي. تم حفظ $successCount توصية.'
                : '✅ $successCount توصية محفوظة • $failCount فشل'),
            backgroundColor: wasCancelled ? Colors.orange : Colors.green,
            duration: const Duration(seconds: 4),
          ),
        );
      }
    }
  }

  Future<void> _incrementWatched(Anime anime) async {
    if (anime.episodes > 0 && anime.watchedEpisodes >= anime.episodes) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('✅ هذا ${anime.isManga ? "العمل" : "الأنمي"} مكتمل بالفعل'),
            duration: const Duration(seconds: 1)),
        );
      }
      return;
    }
    HapticFeedback.lightImpact();
    final allAnimes = await storage.loadAnimes();
    final idx = allAnimes.indexWhere((a) => a.id == anime.id);
    if (idx == -1) return;
    allAnimes[idx].watchedEpisodes++;
    allAnimes[idx].date = DateTime.now().toIso8601String();
    final isNowComplete = anime.episodes > 0 && allAnimes[idx].watchedEpisodes >= anime.episodes;
    final isOneLeft = anime.episodes > 0 && allAnimes[idx].watchedEpisodes == anime.episodes - 1;
    if (isNowComplete) allAnimes[idx].status = 'مكتمل';
    await storage.saveAnimes(allAnimes);
    await loadAnimes();
    if (isNowComplete) AppEvents.fire('anime_completed');
    else if (isOneLeft) AppEvents.fire('one_episode_left');
    else AppEvents.fire('episode_done');
    if (mounted) {
      final verb = anime.isManga ? 'قرأت' : 'شاهدت';
      final unit = anime.isManga ? 'فصل' : 'حلقة';
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(isNowComplete
              ? '🎉 اكتمل ${anime.title}!'
              : '➕ ${anime.title}: $verb ${allAnimes[idx].watchedEpisodes}/${anime.episodes} $unit'),
          duration: const Duration(milliseconds: 1200),
          backgroundColor: isNowComplete ? Colors.green : Colors.blue,
        ),
      );
    }
  }

  Widget _plusOneButton(Anime anime, Color primaryColor, {bool mini = false}) {
    final isComplete = anime.isCompleted;
    return Material(
      color: isComplete ? Colors.white12 : primaryColor.withOpacity(0.9),
      borderRadius: BorderRadius.circular(mini ? 8 : 10),
      child: InkWell(
        borderRadius: BorderRadius.circular(mini ? 8 : 10),
        onTap: isComplete ? null : () => _incrementWatched(anime),
        child: Padding(padding: EdgeInsets.all(mini ? 6 : 8),
          child: Icon(isComplete ? Icons.check : Icons.add,
            color: isComplete ? Colors.greenAccent : Colors.white, size: mini ? 16 : 18)),
      ),
    );
  }

  Future<void> _openRatingDialog(Anime anime) async {
    HapticFeedback.selectionClick();
    double tempRating = anime.rating;
    final newRating = await showDialog<double>(
      context: context,
      builder: (ctx) => StatefulBuilder(builder: (ctx, setSt) => AlertDialog(
        backgroundColor: const Color(0xFF1B1F28),
        title: Row(children: [
          const Icon(Icons.star, color: Color(0xFFFFC857)),
          const SizedBox(width: 8),
          Expanded(child: Text('تقييم "${anime.title}"', style: const TextStyle(fontSize: 15),
            maxLines: 1, overflow: TextOverflow.ellipsis)),
        ]),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          Text(tempRating > 0 ? '${tempRating.toStringAsFixed(1)} / 10' : 'لم يتم التقييم',
            style: TextStyle(fontSize: 28, fontWeight: FontWeight.w900, color: primaryColorNotifier.value)),
          const SizedBox(height: 16),
          Slider(value: tempRating, min: 0, max: 10, divisions: 20,
            label: tempRating.toStringAsFixed(1), activeColor: const Color(0xFFFFC857),
            onChanged: (v) => setSt(() => tempRating = v)),
          const SizedBox(height: 4),
          Wrap(spacing: 2, children: List.generate(10, (i) {
            final val = (i + 1).toDouble();
            return GestureDetector(onTap: () => setSt(() => tempRating = val),
              child: Icon(tempRating >= val - 0.5 ? Icons.star : Icons.star_border,
                color: const Color(0xFFFFC857), size: 22));
          })),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء')),
          if (anime.rating > 0)
            TextButton(onPressed: () => Navigator.pop(ctx, 0.0),
              child: const Text('مسح التقييم', style: TextStyle(color: Colors.redAccent))),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: primaryColorNotifier.value),
            onPressed: () => Navigator.pop(ctx, tempRating),
            child: const Text('حفظ'),
          ),
        ],
      )),
    );
    if (newRating == null) return;
    final allAnimes = await storage.load