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

  // 🆕 حالة تحميل التوصيات للجميع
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

  // ══════════════════════════════════════════════════════════════
  // 🆕 تحميل التوصيات للجميع
  // ══════════════════════════════════════════════════════════════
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
    final allAnimes = await storage.loadAnimes();
    final idx = allAnimes.indexWhere((a) => a.id == anime.id);
    if (idx == -1) return;
    allAnimes[idx].rating = newRating;
    await storage.saveAnimes(allAnimes);
    await loadAnimes();
    if (newRating >= 8) AppEvents.fire('high_rate');
    else if (newRating > 0 && newRating < 5) AppEvents.fire('low_rate');
    else if (newRating > 0) AppEvents.fire('rated');
  }

  Widget _buildQuickRating(Anime anime, {bool lightText = false}) {
    return GestureDetector(
      onTap: () => _openRatingDialog(anime),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          color: Colors.black.withOpacity(0.4),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: const Color(0xFFFFC857).withOpacity(0.5)),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          const Icon(Icons.star_rounded, size: 14, color: Color(0xFFFFC857)),
          const SizedBox(width: 4),
          Text(anime.rating > 0 ? '${anime.rating.toStringAsFixed(1)} / 10' : 'قيّم',
            style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold,
              color: anime.rating > 0 ? Colors.white : Colors.white60)),
        ]),
      ),
    );
  }

  Widget _buildMediaTypeLabel(Anime anime, {bool compact = false}) {
    final isManga = anime.isManga;
    final color = isManga ? Colors.orange : Colors.cyan;
    final label = isManga ? 'مانغا' : 'أنمي';
    final icon = isManga ? Icons.menu_book : Icons.movie;
    return Row(mainAxisSize: MainAxisSize.min, children: [
      Icon(icon, size: compact ? 10 : 11, color: color),
      const SizedBox(width: 3),
      Text(label, style: TextStyle(color: color, fontSize: compact ? 9 : 10, fontWeight: FontWeight.bold)),
    ]);
  }

  void _toggleSelectionMode() {
    HapticFeedback.selectionClick();
    setState(() {
      _selectionMode = !_selectionMode;
      if (!_selectionMode) _selectedAnimeIds.clear();
    });
  }

  void _toggleAnimeSelection(String id) {
    HapticFeedback.selectionClick();
    setState(() {
      if (_selectedAnimeIds.contains(id)) _selectedAnimeIds.remove(id);
      else _selectedAnimeIds.add(id);
    });
  }

  void _selectAllVisible() {
    HapticFeedback.lightImpact();
    setState(() { for (final a in filteredAnimes) _selectedAnimeIds.add(a.id); });
  }

  void _clearSelection() {
    HapticFeedback.lightImpact();
    setState(() => _selectedAnimeIds.clear());
  }

  Future<void> _markSelectedAsCompleted() async {
    if (_selectedAnimeIds.isEmpty) return;
    final count = _selectedAnimeIds.length;
    final confirm = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: const Color(0xFF1B1F28),
        title: const Text('تحديد كمكتمل'),
        content: Text('سيتم تحديد $count عمل كمكتمل.\n\n• سيتم ضبط التقدم = الإجمالي (إن وُجد)\n• سيتم تغيير الحالة إلى "مكتمل"\n\nهل تريد المتابعة؟'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('إلغاء')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: primaryColorNotifier.value),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('تأكيد'),
          ),
        ],
      ),
    );
    if (confirm != true || !mounted) return;
    try {
      final allAnimes = await storage.loadAnimes();
      int updated = 0;
      for (final anime in allAnimes) {
        if (_selectedAnimeIds.contains(anime.id)) {
          if (anime.episodes > 0) anime.watchedEpisodes = anime.episodes;
          anime.status = 'مكتمل';
          updated++;
        }
      }
      final saved = await storage.saveAnimes(allAnimes);
      if (!mounted) return;
      setState(() { _selectionMode = false; _selectedAnimeIds.clear(); });
      if (saved) {
        await loadAnimes();
        if (!mounted) return;
        AppEvents.fire('anime_completed');
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('✅ تم تحديد $updated عمل كمكتمل.'), backgroundColor: Colors.green),
        );
      }
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('حدث خطأ: $e')));
    }
  }

  List<Anime> get filteredAnimes {
    final query = searchText.trim().toLowerCase();
    final List<Anime> sourceList;
    if (selectedStatus == 'قيد المشاهدة (تقدم)') {
      sourceList = _allAnimes.where((a) {
        final hasProgress = a.watchedEpisodes > 0 && (a.episodes == 0 || a.watchedEpisodes < a.episodes);
        if (!hasProgress) return false;
        if (a.parentId != null) return true;
        final hasChildren = _allAnimes.any((s) => s.parentId == a.id);
        return !hasChildren;
      }).toList();
    } else {
      sourceList = animes;
    }

    final result = sourceList.where((anime) {
      final matchesSearch = anime.title.toLowerCase().contains(query) ||
          anime.genre.toLowerCase().contains(query) ||
          anime.character.toLowerCase().contains(query);

      bool matchesMediaType = true;
      if (selectedMediaType == 'أنمي') matchesMediaType = !anime.isManga;
      else if (selectedMediaType == 'مانغا') matchesMediaType = anime.isManga;

      bool matchesType = true;
      if (selectedType == 'أفلام') matchesType = anime.format == 'MOVIE';
      else if (selectedType == 'مسلسلات') matchesType = anime.format != 'MOVIE';

      bool matchesStatus = true;
      if (selectedStatus != 'قيد المشاهدة (تقدم)') {
        if (selectedStatus == 'الكل') matchesStatus = true;
        else if (selectedStatus == 'المفضلة') matchesStatus = anime.favorite;
        else if (selectedStatus == 'جُلب تلقائياً') matchesStatus = anime.genre.isNotEmpty && !anime.genre.contains('، ');
        else if (selectedStatus == 'بدون تصنيف') matchesStatus = anime.genre.trim().isEmpty;
        else matchesStatus = anime.status == selectedStatus;
      }

      bool matchesRating = true;
      if (selectedRatingFilter > 0) matchesRating = anime.rating == selectedRatingFilter;

      bool matchesAdvanced = true;
      if (_advFromYear != null && (anime.releaseYear ?? 0) < _advFromYear!) matchesAdvanced = false;
      if (_advToYear != null && (anime.releaseYear ?? 9999) > _advToYear!) matchesAdvanced = false;
      if (_advGenres.isNotEmpty) {
        final animeGenres = anime.genre.split('،').map((e) => e.trim()).toList();
        if (!_advGenres.any((g) => animeGenres.contains(g))) matchesAdvanced = false;
      }

      return matchesSearch && matchesType && matchesStatus && matchesRating && matchesAdvanced && matchesMediaType;
    }).toList();

    switch (sortMode) {
      case 'oldest': result.sort((a, b) => _dateOf(a).compareTo(_dateOf(b))); break;
      case 'titleAsc': result.sort((a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase())); break;
      case 'titleDesc': result.sort((a, b) => b.title.toLowerCase().compareTo(a.title.toLowerCase())); break;
      case 'rating': result.sort((a, b) => b.rating.compareTo(a.rating)); break;
      case 'favorites':
        result.sort((a, b) {
          final favoriteOrder = (b.favorite ? 1 : 0).compareTo(a.favorite ? 1 : 0);
          if (favoriteOrder != 0) return favoriteOrder;
          return _dateOf(b).compareTo(_dateOf(a));
        });
        break;
      case 'random': result.shuffle(Random()); break;
      case 'newest':
      default: result.sort((a, b) => _dateOf(b).compareTo(_dateOf(a))); break;
    }
    return result;
  }

  DateTime _dateOf(Anime anime) {
    final index = _allAnimes.indexWhere((item) => item.id == anime.id);
    return DateTime.fromMillisecondsSinceEpoch(index < 0 ? 0 : index);
  }

  String get sortLabel {
    switch (sortMode) {
      case 'oldest': return 'الأقدم إضافة';
      case 'titleAsc': return 'الاسم: أ ← ي';
      case 'titleDesc': return 'الاسم: ي ← أ';
      case 'rating': return 'الأعلى تقييمًا';
      case 'favorites': return 'المفضلة أولًا';
      case 'random': return 'عشوائي';
      default: return 'الأحدث إضافة';
    }
  }

  Future<void> _showAdvancedSearch() async {
    final fromYearController = TextEditingController(text: _advFromYear?.toString() ?? '');
    final toYearController = TextEditingController(text: _advToYear?.toString() ?? '');
    List<String> tempGenres = List.from(_advGenres);
    await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(builder: (context, setDialogState) => AlertDialog(
        backgroundColor: const Color(0xFF1B1F28),
        title: const Row(children: [
          Icon(Icons.tune, color: Colors.cyan), SizedBox(width: 8),
          Text('البحث المتقدم'),
        ]),
        content: SizedBox(width: double.maxFinite, child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('نطاق السنة', style: TextStyle(fontWeight: FontWeight.bold, color: Colors.white70)),
            const SizedBox(height: 8),
            Row(children: [
              Expanded(child: TextField(controller: fromYearController, keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'من', prefixIcon: Icon(Icons.calendar_today, size: 18)))),
              const SizedBox(width: 10),
              Expanded(child: TextField(controller: toYearController, keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'إلى', prefixIcon: Icon(Icons.calendar_today, size: 18)))),
            ]),
            const SizedBox(height: 16),
            const Text('التصنيفات', style: TextStyle(fontWeight: FontWeight.bold, color: Colors.white70)),
            const SizedBox(height: 8),
            Wrap(spacing: 6, runSpacing: 6, children: allGenres.take(20).map((genre) {
              final selected = tempGenres.contains(genre);
              return FilterChip(
                label: Text(genre, style: TextStyle(fontSize: 11, color: selected ? Colors.white : Colors.white70)),
                selected: selected,
                selectedColor: primaryColorNotifier.value,
                backgroundColor: const Color(0xFF111318),
                side: BorderSide(color: selected ? primaryColorNotifier.value : Colors.white24),
                onSelected: (v) => setDialogState(() {
                  if (v) tempGenres.add(genre);
                  else tempGenres.remove(genre);
                }),
              );
            }).toList()),
          ]),
        )),
        actions: [
          TextButton(
            onPressed: () {
              setState(() { _advFromYear = null; _advToYear = null; _advGenres = []; });
              Navigator.pop(dialogContext, false);
            },
            child: const Text('مسح الكل'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: primaryColorNotifier.value),
            onPressed: () {
              setState(() {
                _advFromYear = int.tryParse(fromYearController.text);
                _advToYear = int.tryParse(toYearController.text);
                _advGenres = tempGenres;
              });
              Navigator.pop(dialogContext, true);
            },
            child: const Text('تطبيق'),
          ),
        ],
      )),
    );
  }

  Future<String> _saveImageLocally(String sourcePath) async {
    final directory = await getApplicationDocumentsDirectory();
    final imagesDirectory = Directory('${directory.path}/anime_images');
    if (!await imagesDirectory.exists()) await imagesDirectory.create(recursive: true);
    final extension = sourcePath.contains('.') ? sourcePath.substring(sourcePath.lastIndexOf('.')) : '.jpg';
    final destinationPath = '${imagesDirectory.path}/${DateTime.now().microsecondsSinceEpoch}$extension';
    return (await File(sourcePath).copy(destinationPath)).path;
  }

  Future<String?> _pickAndSaveImage() async {
    try {
      final picked = await imagePicker.pickImage(source: ImageSource.gallery, imageQuality: 85);
      if (picked == null) return null;
      return await _saveImageLocally(picked.path);
    } catch (_) {
      if (!mounted) return null;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('تعذر اختيار الصورة أو حفظها.')));
      return null;
    }
  }

  Widget _animeImage(Anime anime, Color color, {bool compact = false}) {
    final path = anime.imagePath;
    Widget imageWidget;
    if (path != null && path.isNotEmpty) {
      imageWidget = Image.file(File(path),
        width: compact ? double.infinity : 76, height: compact ? 160 : 96,
        fit: BoxFit.cover, errorBuilder: (_, __, ___) => _imagePlaceholder(color, compact: compact));
    } else {
      imageWidget = _imagePlaceholder(color, compact: compact);
    }
    return ClipRRect(borderRadius: BorderRadius.circular(13),
      child: Hero(tag: 'anime_image_${anime.id}', child: imageWidget));
  }

  Widget _imagePlaceholder(Color color, {bool compact = false}) {
    return Container(width: compact ? double.infinity : 76, height: compact ? 160 : 96,
      decoration: BoxDecoration(color: color.withOpacity(0.2), borderRadius: BorderRadius.circular(13)),
      child: Icon(Icons.movie_creation_outlined, color: color, size: 32));
  }

  void _onCardTap(Anime anime) {
    if (_selectionMode) _toggleAnimeSelection(anime.id);
    else openAnimeDetails(anime);
  }

  Future<void> openAnimeDetails(Anime anime) async {
    HapticFeedback.lightImpact();
    await Navigator.push(context, _createAnimatedRoute(AnimeDetailsScreen(anime: anime)));
    if (mounted) await loadAnimes();
  }

  Widget _selectionCheckbox(Anime anime) {
    final isSelected = _selectedAnimeIds.contains(anime.id);
    return Container(width: 30, height: 30,
      decoration: BoxDecoration(
        color: isSelected ? primaryColorNotifier.value : Colors.black.withOpacity(0.7),
        shape: BoxShape.circle, border: Border.all(color: Colors.white, width: 2)),
      child: isSelected ? const Icon(Icons.check, color: Colors.white, size: 20) : null);
  }

  Future<void> moveToTrash(Anime anime) async {
    HapticFeedback.mediumImpact();
    final confirm = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: const Color(0xFF1B1F28),
        title: const Text('نقل إلى سلة المهملات؟'),
        content: Text('هل تريد نقل "${anime.title.isEmpty ? 'عمل بدون اسم' : anime.title}" إلى سلة المهملات؟'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('إلغاء')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: primaryColorNotifier.value),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('نقل'),
          ),
        ],
      ),
    );
    if (confirm != true) return;
    final allAnimes = await storage.loadAnimes();
    final saved = await storage.moveToTrash(allAnimes, anime.id);
    if (!mounted) return;
    if (saved) { AppEvents.fire('anime_deleted'); await loadAnimes(); }
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(saved ? 'تم نقل العمل إلى السلة' : 'تعذر حفظ العملية')));
  }

  Future<void> toggleFavorite(Anime anime) async {
    HapticFeedback.selectionClick();
    final allAnimes = await storage.loadAnimes();
    final idx = allAnimes.indexWhere((a) => a.id == anime.id);
    if (idx == -1) return;
    allAnimes[idx].favorite = !allAnimes[idx].favorite;
    final isFav = allAnimes[idx].favorite;
    final saved = await storage.saveAnimes(allAnimes);
    await loadAnimes();
    if (saved) AppEvents.fire(isFav ? 'favorite_added' : 'favorite_removed');
    if (!mounted) return;
    if (saved) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(isFav ? '❤️ أضيف إلى المفضلة' : 'أزيل من المفضلة'),
        duration: const Duration(milliseconds: 1000)));
    }
  }

  Future<void> toggleMovieFormat(Anime anime) async {
    HapticFeedback.selectionClick();
    final allAnimes = await storage.loadAnimes();
    final idx = allAnimes.indexWhere((a) => a.id == anime.id);
    if (idx == -1) return;
    final wasMovie = allAnimes[idx].format == 'MOVIE';
    allAnimes[idx].format = wasMovie ? 'TV' : 'MOVIE';
    final saved = await storage.saveAnimes(allAnimes);
    if (!mounted) return;
    if (saved) {
      AppEvents.fire('anime_edited');
      await loadAnimes();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(wasMovie ? '📺 تم نقل "${anime.title}" إلى تبويب المسلسلات'
            : '🎬 تم نقل "${anime.title}" إلى تبويب الأفلام'),
        backgroundColor: wasMovie ? Colors.blue : Colors.orange,
        duration: const Duration(seconds: 2),
      ));
    }
  }

  Future<void> _fetchDataManually(Anime anime) async {
    if (anime.title.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('العمل لا يملك اسماً، لا يمكن البحث عنه.')));
      return;
    }
    showDialog(context: context, barrierDismissible: false,
      builder: (_) => const Center(child: CircularProgressIndicator()));
    final data = await apiService.fetchAnimeData(anime.title, downloadImages: true);
    if (!mounted) return;
    Navigator.pop(context);
    final List<String> genres = data['genres'];
    final String summary = data['summary'];
    final int episodes = data['episodes'];
    final double? globalRating = data['globalRating'];
    final int? releaseYear = data['releaseYear'];
    final String? imagePath = data['imagePath'];
    final String? fetchedFormat = data['format'];
    final String? studios = data['studios'];
    if (genres.isNotEmpty || summary.isNotEmpty || episodes > 0 || globalRating != null || releaseYear != null || imagePath != null) {
      final allAnimes = await storage.loadAnimes();
      final idx = allAnimes.indexWhere((a) => a.id == anime.id);
      if (idx != -1) {
        final target = allAnimes[idx];
        if (genres.isNotEmpty) target.genre = genres.join('، ');
        if (summary.isNotEmpty) target.summary = summary;
        if (episodes > 0) target.episodes = episodes;
        if (globalRating != null) target.globalRating = globalRating;
        if (releaseYear != null) target.releaseYear = releaseYear;
        if (imagePath != null) target.imagePath = imagePath;
        if (fetchedFormat != null) target.format = fetchedFormat;
        if (studios != null) target.studios = studios;
        if ((data['characters'] as List).isNotEmpty) {
          target.characters = List<Map<String, dynamic>>.from(data['characters']);
        }
      }
      final saved = await storage.saveAnimes(allAnimes);
      if (!mounted) return;
      if (saved) {
        await loadAnimes();
        AppEvents.fire('anime_edited');
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('تم جلب البيانات والصور وحفظها محلياً!')));
      }
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('لم يتم العثور على بيانات. تأكد من كتابة الاسم بالإنجليزية.')));
    }
  }

  Future<List<String>?> _showGenrePicker(List<String> currentGenres) async {
    final selected = Set<String>.from(currentGenres);
    return showDialog<List<String>>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(builder: (context, setDialogState) => AlertDialog(
        backgroundColor: const Color(0xFF1B1F28),
        title: const Text('اختر التصنيفات'),
        content: SizedBox(width: double.maxFinite, child: ListView.builder(
          shrinkWrap: true, itemCount: allGenres.length,
          itemBuilder: (context, index) {
            final genre = allGenres[index];
            return CheckboxListTile(title: Text(genre), value: selected.contains(genre),
              activeColor: primaryColorNotifier.value, checkColor: Colors.white,
              onChanged: (value) => setDialogState(() {
                if (value == true) selected.add(genre); else selected.remove(genre);
              }));
          },
        )),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('إلغاء')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: primaryColorNotifier.value),
            onPressed: () => Navigator.pop(dialogContext, selected.toList()),
            child: const Text('تأكيد'),
          ),
        ],
      )),
    );
  }

  Future<void> editAnime(Anime anime) async {
    HapticFeedback.lightImpact();
    final titleController = TextEditingController(text: anime.title);
    final characterController = TextEditingController(text: anime.character);
    final episodesController = TextEditingController(text: anime.episodes == 0 ? '' : '${anime.episodes}');
    final watchedController = TextEditingController(text: anime.watchedEpisodes == 0 ? '' : '${anime.watchedEpisodes}');
    final summaryController = TextEditingController(text: anime.summary);
    final memoryController = TextEditingController(text: anime.memory);
    final yearController = TextEditingController(text: anime.releaseYear?.toString() ?? '');
    String status = anime.status;
    double rating = anime.rating;
    String? imagePath = anime.imagePath;
    bool imageChanged = false;
    String? selectedFormat = anime.format;
    String selectedMediaType = anime.mediaType;
    List<String> selectedGenres = anime.genre.split('،').map((e) => e.trim()).where((e) => e.isNotEmpty).toList();

    try {
      final result = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => StatefulBuilder(builder: (context, setDialogState) {
          final isManga = selectedMediaType == 'manga';
          return AlertDialog(
            backgroundColor: const Color(0xFF1B1F28),
            title: Text('تعديل ${isManga ? "المانغا" : "الأنمي"}'),
            content: SizedBox(width: 420, child: SingleChildScrollView(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                GestureDetector(
                  onTap: () async {
                    final pickedPath = await _pickAndSaveImage();
                    if (pickedPath != null) {
                      setDialogState(() { imagePath = pickedPath; imageChanged = true; });
                    }
                  },
                  child: Container(height: 145, width: double.infinity,
                    decoration: BoxDecoration(color: const Color(0xFF111318),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: primaryColorNotifier.value)),
                    clipBehavior: Clip.antiAlias,
                    child: imagePath != null && File(imagePath!).existsSync()
                        ? Image.file(File(imagePath!), fit: BoxFit.cover)
                        : const Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                            Icon(Icons.add_photo_alternate_outlined, size: 36),
                            SizedBox(height: 8), Text('اختيار صورة (اختياري)'),
                          ])),
                ),
                if (imagePath != null)
                  TextButton.icon(
                    onPressed: () => setDialogState(() { imagePath = null; imageChanged = true; }),
                    icon: const Icon(Icons.delete_outline),
                    label: const Text('إزالة الصورة'),
                  ),
                const SizedBox(height: 12),
                TextField(controller: titleController,
                  decoration: const InputDecoration(labelText: 'الاسم (اختياري)')),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  value: selectedMediaType, isExpanded: true,
                  decoration: const InputDecoration(labelText: 'النوع (أنمي / مانغا)', prefixIcon: Icon(Icons.category)),
                  items: const [
                    DropdownMenuItem(value: 'anime', child: Row(children: [
                      Icon(Icons.movie, size: 16, color: Colors.cyan),
                      SizedBox(width: 8), Text('🎬 أنمي'),
                    ])),
                    DropdownMenuItem(value: 'manga', child: Row(children: [
                      Icon(Icons.menu_book, size: 16, color: Colors.orange),
                      SizedBox(width: 8), Text('📖 مانغا'),
                    ])),
                  ],
                  onChanged: (v) => setDialogState(() => selectedMediaType = v ?? 'anime'),
                ),
                const SizedBox(height: 10),
                InkWell(
                  onTap: () async {
                    final newGenres = await _showGenrePicker(selectedGenres);
                    if (newGenres != null) setDialogState(() => selectedGenres = newGenres);
                  },
                  child: InputDecorator(
                    decoration: const InputDecoration(labelText: 'التصنيفات (اختياري)', suffixIcon: Icon(Icons.arrow_drop_down)),
                    child: Text(selectedGenres.isEmpty ? 'لم يتم اختيار تصنيف' : selectedGenres.join('، '),
                      style: TextStyle(color: selectedGenres.isEmpty ? Colors.white38 : Colors.white)),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(controller: characterController,
                  decoration: const InputDecoration(labelText: 'الشخصية المفضلة (اختياري)')),
                const SizedBox(height: 10),
                DropdownButtonFormField<String?>(
                  value: selectedFormat, isExpanded: true,
                  decoration: const InputDecoration(labelText: 'نوع العمل (اختياري)',
                    helperText: 'الأفلام تظهر في تبويب "أفلام"'),
                  items: const [
                    DropdownMenuItem<String?>(value: null, child: Text('غير محدد')),
                    DropdownMenuItem<String?>(value: 'TV', child: Text('مسلسل تلفزيوني (TV)')),
                    DropdownMenuItem<String?>(value: 'TV_SHORT', child: Text('مسلسل قصير (TV Short)')),
                    DropdownMenuItem<String?>(value: 'MOVIE', child: Text('فيلم (Movie)')),
                    DropdownMenuItem<String?>(value: 'OVA', child: Text('OVA')),
                    DropdownMenuItem<String?>(value: 'ONA', child: Text('ONA')),
                    DropdownMenuItem<String?>(value: 'SPECIAL', child: Text('حلقة خاصة (Special)')),
                  ],
                  onChanged: (value) => setDialogState(() => selectedFormat = value),
                ),
                const SizedBox(height: 10),
                Row(children: [
                  Expanded(child: TextField(controller: episodesController, keyboardType: TextInputType.number,
                    decoration: InputDecoration(labelText: isManga ? 'إجمالي الفصول' : 'إجمالي الحلقات'))),
                  const SizedBox(width: 10),
                  Expanded(child: TextField(controller: watchedController, keyboardType: TextInputType.number,
                    decoration: InputDecoration(labelText: isManga ? 'قرأت' : 'شاهدت منها',
                      prefixIcon: const Icon(Icons.play_arrow, size: 16)))),
                ]),
                const SizedBox(height: 10),
                TextField(controller: yearController, keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'سنة النزول')),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  value: ['', 'مكتمل', 'أتابعه', 'مخطط له', 'متوقف'].contains(status) ? status : '',
                  isExpanded: true,
                  decoration: InputDecoration(labelText: isManga ? 'حالة القراءة (اختياري)' : 'حالة المشاهدة (اختياري)'),
                  items: const [
                    DropdownMenuItem(value: '', child: Text('لم أحدد')),
                    DropdownMenuItem(value: 'مكتمل', child: Text('مكتمل')),
                    DropdownMenuItem(value: 'أتابعه', child: Text('أتابعه')),
                    DropdownMenuItem(value: 'مخطط له', child: Text('مخطط له')),
                    DropdownMenuItem(value: 'متوقف', child: Text('متوقف')),
                  ],
                  onChanged: (value) { if (value != null) setDialogState(() => status = value); },
                ),
                const SizedBox(height: 14),
                Column(children: [
                  Text('تقييمك: ${rating.toStringAsFixed(1)} / 10',
                    style: TextStyle(fontWeight: FontWeight.bold, color: primaryColorNotifier.value, fontSize: 16)),
                  Slider(value: rating, min: 0, max: 10, divisions: 20,
                    label: rating.toStringAsFixed(1), activeColor: const Color(0xFFFFC857),
                    onChanged: (value) => setDialogState(() => rating = value)),
                ]),
                const SizedBox(height: 10),
                TextField(controller: summaryController, maxLines: 3,
                  decoration: const InputDecoration(labelText: 'ملخص القصة (اختياري)')),
                const SizedBox(height: 10),
                TextField(controller: memoryController, maxLines: 3,
                  decoration: const InputDecoration(labelText: 'ذكرياتك (اختياري)')),
              ]),
            )),
            actions: [
              TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('إلغاء')),
              FilledButton(
                style: FilledButton.styleFrom(backgroundColor: primaryColorNotifier.value),
                onPressed: () { HapticFeedback.lightImpact(); Navigator.pop(dialogContext, true); },
                child: const Text('حفظ التعديلات'),
              ),
            ],
          );
        }),
      );

      if (result != true) {
        if (imageChanged && imagePath != null && imagePath != anime.imagePath) {
          try { final file = File(imagePath!); if (await file.exists()) await file.delete(); } catch (_) {}
        }
        return;
      }

      final allAnimes = await storage.loadAnimes();
      final idx = allAnimes.indexWhere((a) => a.id == anime.id);
      if (idx == -1) return;
      final oldImagePath = allAnimes[idx].imagePath;
      allAnimes[idx]
        ..title = titleController.text.trim()
        ..genre = selectedGenres.join('، ')
        ..character = characterController.text.trim()
        ..episodes = int.tryParse(episodesController.text) ?? 0
        ..watchedEpisodes = int.tryParse(watchedController.text) ?? 0
        ..releaseYear = int.tryParse(yearController.text)
        ..status = status
        ..rating = rating
        ..summary = summaryController.text.trim()
        ..memory = memoryController.text.trim()
        ..imagePath = imagePath
        ..format = selectedFormat
        ..mediaType = selectedMediaType;

      final saved = await storage.saveAnimes(allAnimes);
      if (!mounted) return;
      if (saved) {
        if (imageChanged && oldImagePath != null && oldImagePath.isNotEmpty && oldImagePath != imagePath) {
          try { final oldFile = File(oldImagePath); if (await oldFile.exists()) await oldFile.delete(); } catch (_) {}
        }
        await loadAnimes();
        if (!mounted) return;
        AppEvents.fire('anime_edited');
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('تم حفظ التعديلات')));
      }
    } finally {
      titleController.dispose();
      characterController.dispose();
      episodesController.dispose();
      watchedController.dispose();
      summaryController.dispose();
      memoryController.dispose();
      yearController.dispose();
    }
  }
