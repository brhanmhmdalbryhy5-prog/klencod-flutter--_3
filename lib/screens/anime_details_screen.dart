import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:chewie/chewie.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:video_player/video_player.dart';

import '../core/app_events.dart';
import '../main.dart';
import '../models/anime.dart';
import '../models/anime_extra.dart';
import '../services/anime_api_service.dart';
import '../services/anime_extra_service.dart';
import '../services/mal_stats_service.dart';
import '../services/storage_service.dart';
import '../widgets/mal_stats_card.dart';
import 'media_preview_screen.dart';
import 'trailer_screen.dart';

class AnimeDetailsScreen extends StatefulWidget {
  final Anime anime;
  const AnimeDetailsScreen({super.key, required this.anime});
  @override
  State<AnimeDetailsScreen> createState() => _AnimeDetailsScreenState();
}

class _AnimeDetailsScreenState extends State<AnimeDetailsScreen>
    with SingleTickerProviderStateMixin {
  static const Color background = Color(0xFF111318);
  static const Color panel = Color(0xFF1B1F28);

  final ImagePicker _picker = ImagePicker();
  final AnimeApiService apiService = AnimeApiService();
  final StorageService storage = StorageService();
  final GlobalKey _cardKey = GlobalKey();

  late Anime currentAnime;
  String? _characterImagePath;
  bool _loading = true;
  bool _fetchingScenes = false;
  bool _refreshingRecs = false;

  final ScrollController _scrollController = ScrollController();
  late AnimationController _rotationController;
  late Animation<double> _rotationAnimation;

  List<Anime> subAnimes = [];
  bool _isSeasonGridView = false;
  static const String _seasonViewKey = 'season_view_grid';

  List<RecommendationItem> _recommendations = [];
  bool _loadingRecs = true;

  final Map<String, VideoPlayerController> _videoControllers = {};
  final Map<String, ChewieController> _chewieControllers = {};
  final Set<String> _failedVideos = {};
  final Map<String, Timer> _initTimers = {};

  String get preferenceKey => 'anime_character_image${currentAnime.id}';
  String get _episodeWord => currentAnime.isManga ? 'فصل' : 'حلقة';
  String get _watchedVerb => currentAnime.isManga ? 'قرأت' : 'شاهدت';

  @override
  void initState() {
    super.initState();
    _rotationController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 8),
    )..repeat();
    _rotationAnimation = Tween<double>(begin: 0, end: 2 * pi).animate(
      CurvedAnimation(parent: _rotationController, curve: Curves.linear),
    );
    currentAnime = widget.anime;
    _loadData();
  }

  Future<void> _loadData() async {
    final prefs = await SharedPreferences.getInstance();
    final path = prefs.getString(preferenceKey);
    final savedView = prefs.getBool(_seasonViewKey);
    final allAnimes = await storage.loadAnimes();
    final index = allAnimes.indexWhere((a) => a.id == currentAnime.id);
    if (index != -1) currentAnime = allAnimes[index];

    if (currentAnime.videoPaths.isEmpty &&
        currentAnime.videoPath != null &&
        currentAnime.videoPath!.isNotEmpty) {
      currentAnime.videoPaths = [currentAnime.videoPath!];
      if (index != -1) {
        allAnimes[index].videoPaths = currentAnime.videoPaths;
        await storage.saveAnimes(allAnimes);
      }
    }

    List<Anime> relatedAnimes;
    if (currentAnime.parentId == null) {
      relatedAnimes = allAnimes.where((a) => a.parentId == currentAnime.id).toList();
    } else {
      final parent = allAnimes.where((a) => a.id == currentAnime.parentId).toList();
      final siblings = allAnimes
          .where((a) => a.parentId == currentAnime.parentId && a.id != currentAnime.id)
          .toList();
      relatedAnimes = [...parent, ...siblings];
    }
    if (!mounted) return;
    setState(() {
      _characterImagePath = path;
      if (savedView != null) _isSeasonGridView = savedView;
      subAnimes = relatedAnimes;
      _loading = false;
    });

    for (final videoPath in currentAnime.videoPaths) {
      if (File(videoPath).existsSync()) {
        _initializeVideo(videoPath);
      } else {
        _failedVideos.add(videoPath);
      }
    }
    if (_failedVideos.isNotEmpty && mounted) setState(() {});

    _loadRecommendations();
  }

  Future<void> _loadRecommendations() async {
    if (currentAnime.hasCachedRecommendations) {
      if (!mounted) return;
      setState(() {
        _recommendations = currentAnime.cachedRecommendations
            .map((e) => RecommendationItem.fromMap(e))
            .toList();
        _loadingRecs = false;
      });
      return;
    }
    try {
      final recs = await AnimeExtraService().fetchRecommendations(
        currentAnime,
        downloadImages: true,
      );
      if (!mounted) return;
      setState(() {
        _recommendations = recs;
        _loadingRecs = false;
      });
      if (recs.isNotEmpty) await _saveRecommendationsLocally(recs);
    } catch (_) {
      if (mounted) setState(() => _loadingRecs = false);
    }
  }

  Future<void> _saveRecommendationsLocally(List<RecommendationItem> recs) async {
    final allAnimes = await storage.loadAnimes();
    final idx = allAnimes.indexWhere((a) => a.id == currentAnime.id);
    if (idx == -1) return;
    allAnimes[idx].cachedRecommendations = recs.map((r) => r.toMap()).toList();
    allAnimes[idx].recommendationsUpdatedAt = DateTime.now().millisecondsSinceEpoch;
    currentAnime.cachedRecommendations = allAnimes[idx].cachedRecommendations;
    currentAnime.recommendationsUpdatedAt = allAnimes[idx].recommendationsUpdatedAt;
    await storage.saveAnimes(allAnimes);
  }

  Future<void> _refreshRecommendations() async {
    if (_refreshingRecs) return;
    HapticFeedback.lightImpact();
    setState(() => _refreshingRecs = true);
    try {
      final recs = await AnimeExtraService().fetchRecommendations(
        currentAnime,
        downloadImages: true,
      );
      if (!mounted) return;
      if (recs.isNotEmpty) {
        await _saveRecommendationsLocally(recs);
        setState(() {
          _recommendations = recs;
          _loadingRecs = false;
          _refreshingRecs = false;
        });
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('✅ تم تحديث التوصيات'),
            backgroundColor: Colors.green,
          ),
        );
      } else {
        setState(() => _refreshingRecs = false);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('لم يتم العثور على توصيات جديدة')),
        );
      }
    } catch (_) {
      if (mounted) {
        setState(() => _refreshingRecs = false);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('فشل التحديث. تحقق من الإنترنت.')),
        );
      }
    }
  }

  Future<void> _toggleSeasonView() async {
    HapticFeedback.selectionClick();
    setState(() => _isSeasonGridView = !_isSeasonGridView);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_seasonViewKey, _isSeasonGridView);
  }

  @override
  void dispose() {
    _rotationController.dispose();
    _scrollController.dispose();
    for (final t in _initTimers.values) {
      t.cancel();
    }
    _initTimers.clear();
    for (final c in _chewieControllers.values) {
      c.dispose();
    }
    for (final c in _videoControllers.values) {
      c.dispose();
    }
    _chewieControllers.clear();
    _videoControllers.clear();
    super.dispose();
  }

  Future<bool> hasInternet() async {
    try {
      final result = await InternetAddress.lookup('google.com')
          .timeout(const Duration(seconds: 5));
      return result.isNotEmpty && result[0].rawAddress.isNotEmpty;
    } catch (_) {
      return false;
    }
  }

  Future<bool> _hasInternet() => hasInternet();

  void _initializeVideo(String path) {
    if (_videoControllers.containsKey(path)) return;
    if (_failedVideos.contains(path)) return;

    final controller = VideoPlayerController.file(File(path));
    _videoControllers[path] = controller;

    _initTimers[path]?.cancel();
    _initTimers[path] = Timer(const Duration(seconds: 15), () {
      final vc = _videoControllers[path];
      final isInit = vc?.value.isInitialized ?? false;
      if (!isInit) {
        debugPrint('⏱ Video init timeout: $path');
        _failedVideos.add(path);
        _videoControllers[path]?.dispose();
        _videoControllers.remove(path);
        _chewieControllers.remove(path);
        _initTimers.remove(path);
        if (mounted) setState(() {});
      }
    });

    controller.initialize().then((_) {
      _initTimers[path]?.cancel();
      _initTimers.remove(path);
      if (!mounted) return;
      _chewieControllers[path] = ChewieController(
        videoPlayerController: controller,
        autoPlay: false,
        looping: false,
        aspectRatio: controller.value.aspectRatio,
      );
      if (mounted) setState(() {});
    }).catchError((error) {
      _initTimers[path]?.cancel();
      _initTimers.remove(path);
      debugPrint('Video initialization error ($path): $error');
      _failedVideos.add(path);
      _videoControllers[path]?.dispose();
      _videoControllers.remove(path);
      if (mounted) setState(() {});
    });
  }

  Future<void> _pickVideo() async {
    HapticFeedback.lightImpact();
    try {
      final picked = await _picker.pickVideo(source: ImageSource.gallery);
      if (picked == null) return;
      final directory = await getApplicationDocumentsDirectory();
      final folder = Directory('${directory.path}/anime_videos');
      if (!await folder.exists()) await folder.create(recursive: true);
      final destination =
          '${folder.path}/${DateTime.now().microsecondsSinceEpoch}.mp4';
      final savedFile = await File(picked.path).copy(destination);
      final allAnimes = await storage.loadAnimes();
      final index = allAnimes.indexWhere((a) => a.id == currentAnime.id);
      if (index == -1) return;
      final updatedList = [...allAnimes[index].videoPaths, savedFile.path];
      allAnimes[index].videoPaths = updatedList;
      allAnimes[index].videoPath =
          updatedList.isNotEmpty ? updatedList.first : null;
      await storage.saveAnimes(allAnimes);
      if (!mounted) return;
      setState(() {
        currentAnime.videoPaths = updatedList;
        currentAnime.videoPath =
            updatedList.isNotEmpty ? updatedList.first : null;
      });
      _initializeVideo(savedFile.path);
      AppEvents.fire('anime_edited');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('✅ تم إضافة الفيديو'),
            backgroundColor: Colors.green,
            duration: Duration(seconds: 2),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('تعذر اختيار الفيديو: $e')),
        );
      }
    }
  }

  Future<void> _deleteVideo(String path, int index) async {
    HapticFeedback.mediumImpact();
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: panel,
        title: const Text('حذف الفيديو؟'),
        content: Text(
            'هل تريد حذف الفيديو رقم ${index + 1}؟\nلا يمكن التراجع عن هذه العملية.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('إلغاء')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('حذف'),
          ),
        ],
      ),
    );
    if (confirm != true) return;
    try {
      final file = File(path);
      if (await file.exists()) await file.delete();
    } catch (_) {}
    _initTimers[path]?.cancel();
    _initTimers.remove(path);
    _chewieControllers[path]?.dispose();
    _chewieControllers.remove(path);
    _videoControllers[path]?.dispose();
    _videoControllers.remove(path);
    _failedVideos.remove(path);
    final allAnimes = await storage.loadAnimes();
    final idx = allAnimes.indexWhere((a) => a.id == currentAnime.id);
    if (idx == -1) return;
    final updatedList =
        List<String>.from(allAnimes[idx].videoPaths)..removeAt(index);
    allAnimes[idx].videoPaths = updatedList;
    allAnimes[idx].videoPath =
        updatedList.isNotEmpty ? updatedList.first : null;
    await storage.saveAnimes(allAnimes);
    if (!mounted) return;
    setState(() {
      currentAnime.videoPaths = updatedList;
      currentAnime.videoPath =
          updatedList.isNotEmpty ? updatedList.first : null;
    });
    AppEvents.fire('anime_edited');
  }

  Future<void> _toggleContinueWatching() async {
    HapticFeedback.lightImpact();
    final newValue = !currentAnime.manuallyInContinueWatching;
    setState(() => currentAnime.manuallyInContinueWatching = newValue);
    final allAnimes = await storage.loadAnimes();
    final idx = allAnimes.indexWhere((a) => a.id == currentAnime.id);
    if (idx != -1) {
      allAnimes[idx].manuallyInContinueWatching = newValue;
      await storage.saveAnimes(allAnimes);
    }
    AppEvents.fire('anime_edited');
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(newValue
            ? '✅ أضيف إلى "استمر في المشاهدة"'
            : 'تمت الإزالة من "استمر في المشاهدة"'),
        backgroundColor: newValue ? Colors.green : Colors.orange,
        duration: const Duration(seconds: 2),
      ),
    );
  }

  Future<void> _showMediaTypeSelector() async {
    HapticFeedback.lightImpact();
    final result = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: panel,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Row(children: [
          Icon(Icons.category, color: Colors.cyan),
          SizedBox(width: 10),
          Text('تحديد النوع'),
        ]),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _mediaTypeOption(ctx,
                value: 'anime',
                label: '🎬 أنمي',
                icon: Icons.movie,
                color: Colors.cyan),
            const SizedBox(height: 10),
            _mediaTypeOption(ctx,
                value: 'manga',
                label: '📖 مانغا',
                icon: Icons.menu_book,
                color: Colors.orange),
          ],
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('إلغاء')),
        ],
      ),
    );
    if (result == null || result == currentAnime.mediaType) return;
    setState(() => currentAnime.mediaType = result);
    final allAnimes = await storage.loadAnimes();
    final idx = allAnimes.indexWhere((a) => a.id == currentAnime.id);
    if (idx != -1) {
      allAnimes[idx].mediaType = result;
      await storage.saveAnimes(allAnimes);
    }
    AppEvents.fire('anime_edited');
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(result == 'manga'
            ? '📖 تم التحديد كـ مانغا'
            : '🎬 تم التحديد كـ أنمي'),
        backgroundColor: result == 'manga' ? Colors.orange : Colors.cyan,
        duration: const Duration(seconds: 2),
      ),
    );
  }

  Widget _mediaTypeOption(BuildContext ctx,
      {required String value,
      required String label,
      required IconData icon,
      required Color color}) {
    final isSelected = currentAnime.mediaType == value;
    return Material(
      color: isSelected ? color.withOpacity(0.2) : Colors.black26,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () => Navigator.pop(ctx, value),
        child: Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
                color: isSelected ? color : Colors.white12,
                width: isSelected ? 2 : 1),
          ),
          child: Row(children: [
            Icon(icon, color: color, size: 28),
            const SizedBox(width: 12),
            Expanded(
              child: Text(label,
                  style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                      color: isSelected ? color : Colors.white)),
            ),
            if (isSelected)
              Icon(Icons.check_circle, color: color, size: 24),
          ]),
        ),
      ),
    );
  }

  Future<void> _showMalStats() async {
    final primaryColor = primaryColorNotifier.value;
    showDialog(
        context: context,
        barrierDismissible: false,
        builder: (_) => const Center(child: CircularProgressIndicator()));
    final stats = await MalStatsService().fetchStats(
        title: currentAnime.title, malId: currentAnime.idMal);
    if (!mounted) return;
    Navigator.pop(context);
    if (stats == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
            content: Text('تعذر جلب الإحصائيات. تحقق من اتصالك.'),
            backgroundColor: Colors.redAccent),
      );
      return;
    }
    if (!mounted) return;
    showModalBottomSheet(
      context: context,
      backgroundColor: const Color(0xFF111318),
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (ctx) => DraggableScrollableSheet(
        initialChildSize: 0.85,
        minChildSize: 0.5,
        maxChildSize: 0.95,
        expand: false,
        builder: (ctx, sc) => SingleChildScrollView(
          controller: sc,
          padding: const EdgeInsets.all(16),
          child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                    child: Container(
                        width: 40,
                        height: 4,
                        margin: const EdgeInsets.only(bottom: 16),
                        decoration: BoxDecoration(
                            color: Colors.white24,
                            borderRadius: BorderRadius.circular(2)))),
                Text(currentAnime.title,
                    style: const TextStyle(
                        fontSize: 18, fontWeight: FontWeight.bold)),
                const SizedBox(height: 4),
                const Text('إحصائيات من AniList / MAL',
                    style: TextStyle(fontSize: 11, color: Colors.white54)),
                const SizedBox(height: 16),
                MalStatsCard(
                    stats: stats,
                    primaryColor: primaryColor,
                    onRefresh: () async {
                      Navigator.pop(ctx);
                      if (mounted) _showMalStats();
                    }),
                const SizedBox(height: 20),
              ]),
        ),
      ),
    );
  }

  void openTrailer() {
    Navigator.push(
        context,
        MaterialPageRoute(
            builder: (_) => TrailerScreen(anime: currentAnime)));
  }

  void _openTrailer() => openTrailer();

  void showImageZoom() {
    HapticFeedback.lightImpact();
    if (currentAnime.imagePath != null &&
        File(currentAnime.imagePath!).existsSync()) {
      showDialog(
        context: context,
        builder: (_) => Dialog(
          backgroundColor: Colors.transparent,
          insetPadding: EdgeInsets.zero,
          child: InteractiveViewer(
              minScale: 1.0,
              maxScale: 5.0,
              child: Image.file(File(currentAnime.imagePath!),
                  fit: BoxFit.contain)),
        ),
      );
    }
  }

  void _showImageZoom() => showImageZoom();

  void showCharacterImageZoom(String? imagePath, String? imageUrl) {
    HapticFeedback.lightImpact();
    Widget? imageWidget;
    if (imagePath != null && File(imagePath).existsSync()) {
      imageWidget = Image.file(File(imagePath), fit: BoxFit.contain);
    } else if (imageUrl != null && imageUrl.isNotEmpty) {
      imageWidget = CachedNetworkImage(imageUrl: imageUrl, fit: BoxFit.contain);
    }
    if (imageWidget == null) return;
    showDialog(
      context: context,
      builder: (_) => Dialog(
        backgroundColor: Colors.transparent,
        insetPadding: const EdgeInsets.all(10),
        child: InteractiveViewer(
            panEnabled: true,
            minScale: 1.0,
            maxScale: 5.0,
            child: imageWidget!),
      ),
    );
  }

  void _showCharacterImageZoom(String? imagePath, String? imageUrl) =>
      showCharacterImageZoom(imagePath, imageUrl);

  void showSceneZoom(String? imagePath, String? imageUrl) {
    HapticFeedback.lightImpact();
    Widget? imageWidget;
    if (imagePath != null && File(imagePath).existsSync()) {
      imageWidget = Image.file(File(imagePath), fit: BoxFit.contain);
    } else if (imageUrl != null && imageUrl.isNotEmpty) {
      imageWidget = CachedNetworkImage(imageUrl: imageUrl, fit: BoxFit.contain);
    }
    if (imageWidget == null) return;
    showDialog(
      context: context,
      builder: (_) => Dialog(
        backgroundColor: Colors.transparent,
        insetPadding: const EdgeInsets.all(10),
        child: InteractiveViewer(
            panEnabled: true,
            minScale: 1.0,
            maxScale: 5.0,
            child: imageWidget!),
      ),
    );
  }

  void _showSceneZoom(String? imagePath, String? imageUrl) =>
      showSceneZoom(imagePath, imageUrl);

  Future<void> _editAnimeDetails() async {
    HapticFeedback.lightImpact();
    final titleController = TextEditingController(text: currentAnime.title);
    final partNameController =
        TextEditingController(text: currentAnime.partName ?? '');
    final episodesController = TextEditingController(
        text: currentAnime.episodes == 0 ? '' : '${currentAnime.episodes}');
    final watchedController = TextEditingController(
        text: currentAnime.watchedEpisodes == 0
            ? ''
            : '${currentAnime.watchedEpisodes}');
    final studiosController =
        TextEditingController(text: currentAnime.studios ?? '');
    double rating = currentAnime.rating;
    String? newImagePath = currentAnime.imagePath;
    String? newBackImagePath = currentAnime.backImagePath;
    String selectedMediaType = currentAnime.mediaType;

    final result = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return StatefulBuilder(builder: (context, setDialogState) {
          final isManga = selectedMediaType == 'manga';
          return AlertDialog(
            backgroundColor: panel,
            title: Text(currentAnime.parentId != null
                ? 'تعديل الموسم/الفيلم'
                : 'تعديل ${isManga ? "المانغا" : "الأنمي"}'),
            content: SingleChildScrollView(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                GestureDetector(
                  onTap: () async {
                    final picked = await _picker.pickImage(
                        source: ImageSource.gallery, imageQuality: 85);
                    if (picked != null) {
                      final directory =
                          await getApplicationDocumentsDirectory();
                      final folder =
                          Directory('${directory.path}/anime_images');
                      if (!await folder.exists()) {
                        await folder.create(recursive: true);
                      }
                      final dest =
                          '${folder.path}/${DateTime.now().microsecondsSinceEpoch}.jpg';
                      final saved = await File(picked.path).copy(dest);
                      setDialogState(() => newImagePath = saved.path);
                    }
                  },
                  child: Container(
                    height: 120,
                    width: double.infinity,
                    decoration: BoxDecoration(
                        color: Colors.black26,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                            color: primaryColorNotifier.value)),
                    child: newImagePath != null &&
                            File(newImagePath!).existsSync()
                        ? ClipRRect(
                            borderRadius: BorderRadius.circular(11),
                            child: Image.file(File(newImagePath!),
                                fit: BoxFit.cover))
                        : const Center(
                            child: Icon(Icons.add_photo_alternate, size: 30)),
                  ),
                ),
                if (newImagePath != null)
                  TextButton.icon(
                    onPressed: () =>
                        setDialogState(() => newImagePath = null),
                    icon: const Icon(Icons.delete_outline, size: 16),
                    label: const Text('إزالة الصورة'),
                  ),
                const SizedBox(height: 12),
                TextField(
                    controller: titleController,
                    decoration: const InputDecoration(labelText: 'الاسم')),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  value: selectedMediaType,
                  isExpanded: true,
                  decoration: const InputDecoration(
                      labelText: 'النوع (أنمي / مانغا)',
                      prefixIcon: Icon(Icons.category)),
                  items: const [
                    DropdownMenuItem(
                        value: 'anime',
                        child: Row(children: [
                          Icon(Icons.movie, size: 16, color: Colors.cyan),
                          SizedBox(width: 8),
                          Text('🎬 أنمي'),
                        ])),
                    DropdownMenuItem(
                        value: 'manga',
                        child: Row(children: [
                          Icon(Icons.menu_book,
                              size: 16, color: Colors.orange),
                          SizedBox(width: 8),
                          Text('📖 مانغا'),
                        ])),
                  ],
                  onChanged: (v) => setDialogState(
                      () => selectedMediaType = v ?? 'anime'),
                ),
                const SizedBox(height: 10),
                TextField(
                    controller: studiosController,
                    decoration:
                        const InputDecoration(labelText: 'الاستوديو')),
                if (currentAnime.parentId != null) ...[
                  const SizedBox(height: 10),
                  TextField(
                      controller: partNameController,
                      decoration: const InputDecoration(
                          labelText: 'اسم الموسم')),
                ],
                const SizedBox(height: 10),
                Row(children: [
                  Expanded(
                      child: TextField(
                          controller: episodesController,
                          keyboardType: TextInputType.number,
                          decoration: InputDecoration(
                              labelText: isManga
                                  ? 'إجمالي الفصول'
                                  : 'إجمالي الحلقات'))),
                  const SizedBox(width: 10),
                  Expanded(
                      child: TextField(
                          controller: watchedController,
                          keyboardType: TextInputType.number,
                          decoration: InputDecoration(
                              labelText: isManga ? 'قرأت' : 'شاهدت'))),
                ]),
                const SizedBox(height: 10),
                Text('تقييمك: ${rating.toStringAsFixed(1)}'),
                Slider(
                    value: rating,
                    min: 0,
                    max: 10,
                    divisions: 20,
                    onChanged: (v) => setDialogState(() => rating = v)),
              ]),
            ),
            actions: [
              TextButton(
                  onPressed: () =>
                      Navigator.pop(dialogContext, false),
                  child: const Text('إلغاء')),
              FilledButton(
                  onPressed: () =>
                      Navigator.pop(dialogContext, true),
                  child: const Text('حفظ')),
            ],
          );
        });
      },
    );

    if (result == true) {
      final allAnimes = await storage.loadAnimes();
      final index = allAnimes.indexWhere((a) => a.id == currentAnime.id);
      if (index != -1) {
        final oldRating = allAnimes[index].rating;
        allAnimes[index]
          ..title = titleController.text.trim()
          ..partName = partNameController.text.trim()
          ..studios = studiosController.text.trim().isEmpty
              ? null
              : studiosController.text.trim()
          ..episodes = int.tryParse(episodesController.text) ?? 0
          ..watchedEpisodes =
              int.tryParse(watchedController.text) ?? 0
          ..rating = rating
          ..imagePath = newImagePath
          ..backImagePath = newBackImagePath
          ..mediaType = selectedMediaType;
        await storage.saveAnimes(allAnimes);
        await _loadData();
        AppEvents.fire('anime_edited');
        if ((rating - oldRating).abs() > 0.05) {
          if (rating >= 8) AppEvents.fire('high_rate');
          else if (rating > 0 && rating < 5) AppEvents.fire('low_rate');
          else if (rating > 0) AppEvents.fire('rated');
        }
      }
    }
  }

  Future<void> _deleteSubAnime(Anime sub) async {
    HapticFeedback.mediumImpact();
    final confirm = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: panel,
        title: const Text('حذف الموسم/الفيلم؟'),
        content:
            Text('هل أنت متأكد من حذف "${sub.partName}" نهائياً؟'),
        actions: [
          TextButton(
              onPressed: () =>
                  Navigator.pop(dialogContext, false),
              child: const Text('إلغاء')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () =>
                Navigator.pop(dialogContext, true),
            child: const Text('حذف'),
          ),
        ],
      ),
    );
    if (confirm != true) return;
    final allAnimes = await storage.loadAnimes();
    await storage.permanentDelete(sub);
    allAnimes.removeWhere((a) => a.id == sub.id);
    await storage.saveAnimes(allAnimes);
    await _loadData();
    AppEvents.fire('anime_deleted');
  }

  Future<void> _fetchMainImageOnly() async {
    if (currentAnime.title.trim().isEmpty) return;
    final hasNet = await _hasInternet();
    if (!hasNet) return;
    final progressNotifier = ValueNotifier<double>(0.0);
    Timer? timer;
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (_) => AlertDialog(
        backgroundColor: panel,
        content: ValueListenableBuilder<double>(
          valueListenable: progressNotifier,
          builder: (context, value, _) =>
              Column(mainAxisSize: MainAxisSize.min, children: [
            const Icon(Icons.image,
                size: 50, color: Colors.orangeAccent),
            const SizedBox(height: 16),
            const Text('جاري جلب الصورة...',
                style: TextStyle(
                    fontWeight: FontWeight.bold, fontSize: 15)),
            const SizedBox(height: 16),
            ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: LinearProgressIndicator(
                    value: value,
                    minHeight: 10,
                    backgroundColor: Colors.white12,
                    valueColor: AlwaysStoppedAnimation<Color>(
                        primaryColorNotifier.value))),
          ]),
        ),
      ),
    );
    timer = Timer.periodic(const Duration(milliseconds: 200), (t) {
      if (progressNotifier.value < 0.9) progressNotifier.value += 0.03;
    });
    Map<String, dynamic>? data;
    try {
      data = await apiService
          .fetchAnimeData(
            currentAnime.title,
            downloadImages: true,
            mediaType: currentAnime.mediaType,
          )
          .timeout(const Duration(seconds: 60));
    } catch (_) {}
    timer?.cancel();
    progressNotifier.value = 1.0;
    await Future.delayed(const Duration(milliseconds: 300));
    if (mounted) Navigator.pop(context);
    if (data == null) return;
    final imageUrl = data['imageUrl'] as String?;
    final imagePath = data['imagePath'] as String?;
    if (imageUrl != null || imagePath != null) {
      if (!mounted) return;
      setState(() {
        if (imageUrl != null) currentAnime.imageUrl = imageUrl;
        if (imagePath != null) currentAnime.imagePath = imagePath;
      });
      final allAnimes = await storage.loadAnimes();
      final index = allAnimes.indexWhere((a) => a.id == currentAnime.id);
      if (index != -1) {
        if (imageUrl != null) allAnimes[index].imageUrl = imageUrl;
        if (imagePath != null) allAnimes[index].imagePath = imagePath;
        await storage.saveAnimes(allAnimes);
      }
      AppEvents.fire('anime_edited');
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('تم جلب صورة الغلاف محلياً.')),
      );
    }
  }

  Future<void> shareCardImage() async {
    HapticFeedback.mediumImpact();
    try {
      final boundary = _cardKey.currentContext!.findRenderObject()
          as RenderRepaintBoundary;
      final ui.Image image = await boundary.toImage(pixelRatio: 3.0);
      final ByteData? byteData =
          await image.toByteData(format: ui.ImageByteFormat.png);
      if (byteData == null) {
        throw Exception('تعذر تحويل البطاقة إلى صورة');
      }
      final Uint8List pngBytes = byteData.buffer.asUint8List();
      final directory = await getApplicationDocumentsDirectory();
      final file = File(
          '${directory.path}/anime_card${DateTime.now().millisecondsSinceEpoch}.png');
      await file.writeAsBytes(pngBytes);
      await Share.shareXFiles([XFile(file.path)],
          text:
              '${currentAnime.isManga ? "مانغا" : "أنمي"}: ${currentAnime.title}');
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('تعذر مشاركة البطاقة.')),
        );
      }
    }
  }

  // 🆕 بطاقة 4×6 (400×600)
  Widget _buildShareCard() {
    final imagePath = currentAnime.imagePath;
    final fontName = fontNotifier.value;
    final titleColor = titleColorNotifier.value;
    final primaryColor = primaryColorNotifier.value;
    TextStyle titleStyle;
    if (fontName == 'Cairo') {
      titleStyle = GoogleFonts.cairo(
          fontSize: 20, fontWeight: FontWeight.w900, color: titleColor);
    } else if (fontName == 'Tajawal') {
      titleStyle = GoogleFonts.tajawal(
          fontSize: 20, fontWeight: FontWeight.w900, color: titleColor);
    } else if (fontName == 'Almarai') {
      titleStyle = GoogleFonts.almarai(
          fontSize: 20, fontWeight: FontWeight.w900, color: titleColor);
    } else if (fontName == 'Changa') {
      titleStyle = GoogleFonts.changa(
          fontSize: 20, fontWeight: FontWeight.w900, color: titleColor);
    } else if (fontName == 'Noto Kufi Arabic') {
      titleStyle = GoogleFonts.notoKufiArabic(
          fontSize: 20, fontWeight: FontWeight.w900, color: titleColor);
    } else if (fontName == 'Amiri') {
      titleStyle = GoogleFonts.amiri(
          fontSize: 20, fontWeight: FontWeight.w900, color: titleColor);
    } else if (fontName == 'Reem Kufi') {
      titleStyle = GoogleFonts.reemKufi(
          fontSize: 20, fontWeight: FontWeight.w900, color: titleColor);
    } else if (fontName == 'El Messiri') {
      titleStyle = GoogleFonts.elMessiri(
          fontSize: 20, fontWeight: FontWeight.w900, color: titleColor);
    } else if (fontName == 'Lemonada') {
      titleStyle = GoogleFonts.lemonada(
          fontSize: 20, fontWeight: FontWeight.w900, color: titleColor);
    } else if (fontName == 'Mada') {
      titleStyle = GoogleFonts.mada(
          fontSize: 20, fontWeight: FontWeight.w900, color: titleColor);
    } else {
      titleStyle = TextStyle(
          fontSize: 20, fontWeight: FontWeight.w900, color: titleColor);
    }
    final genres = currentAnime.genre
        .split('،')
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList();
    final isManga = currentAnime.isManga;
    final mediaColor = isManga ? Colors.orange : Colors.cyan;

    return RepaintBoundary(
      key: _cardKey,
      child: Container(
        width: 400,
        height: 600,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(28),
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              const Color(0xFF1B1F28),
              const Color(0xFF111318),
              mediaColor.withOpacity(0.25)
            ],
          ),
          boxShadow: [
            BoxShadow(
                color: mediaColor.withOpacity(0.5),
                blurRadius: 30,
                spreadRadius: 5)
          ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(28),
          child: Stack(children: [
            if (imagePath != null && File(imagePath).existsSync())
              Positioned.fill(
                  child: Opacity(
                      opacity: 0.15,
                      child: Image.file(File(imagePath),
                          fit: BoxFit.cover))),
            Positioned.fill(
                child: Container(
                    decoration: BoxDecoration(
                        gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [
                  Colors.transparent,
                  Colors.black.withOpacity(0.3),
                  Colors.black.withOpacity(0.7)
                ])))),
            Positioned(
                top: -40,
                right: -40,
                child: Container(
                    width: 140,
                    height: 140,
                    decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: RadialGradient(colors: [
                          mediaColor.withOpacity(0.4),
                          Colors.transparent
                        ])))),
            Positioned(
                bottom: -60,
                left: -60,
                child: Container(
                    width: 180,
                    height: 180,
                    decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: RadialGradient(colors: [
                          primaryColor.withOpacity(0.3),
                          Colors.transparent
                        ])))),
            Padding(
              padding: const EdgeInsets.all(16),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Container(
                  padding: const EdgeInsets.symmetric(
                      horizontal: 12, vertical: 5),
                  decoration: BoxDecoration(
                      color: mediaColor.withOpacity(0.2),
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(
                          color: mediaColor.withOpacity(0.6),
                          width: 1.5)),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    Icon(isManga ? Icons.menu_book : Icons.movie,
                        color: mediaColor, size: 13),
                    const SizedBox(width: 6),
                    Text(isManga ? 'مانغا' : 'أنمي',
                        style: TextStyle(
                            color: mediaColor,
                            fontSize: 10,
                            fontWeight: FontWeight.bold,
                            letterSpacing: 1.2)),
                  ]),
                ),
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(3),
                  decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(16),
                      gradient: LinearGradient(colors: [
                        mediaColor,
                        primaryColor,
                        mediaColor
                      ])),
                  child: Container(
                    padding: const EdgeInsets.all(2),
                    decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(13),
                        color: Colors.black),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(11),
                      child: imagePath != null &&
                              File(imagePath).existsSync()
                          ? Image.file(File(imagePath),
                              height: 200,
                              width: 140,
                              fit: BoxFit.cover)
                          : Container(
                              height: 200,
                              width: 140,
                              color: Colors.black26,
                              child: Icon(
                                  isManga
                                      ? Icons.menu_book
                                      : Icons.movie,
                                  size: 60,
                                  color: Colors.white24)),
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                Text(currentAnime.title,
                    textAlign: TextAlign.center,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: titleStyle.copyWith(shadows: [
                      Shadow(
                          color: mediaColor.withOpacity(0.6),
                          blurRadius: 12)
                    ])),
                const SizedBox(height: 8),
                Container(
                    width: 60,
                    height: 3,
                    decoration: BoxDecoration(
                        gradient: LinearGradient(colors: [
                          mediaColor,
                          primaryColor,
                          mediaColor
                        ]),
                        borderRadius: BorderRadius.circular(2))),
                const SizedBox(height: 10),
                if ((currentAnime.studios ?? '').isNotEmpty) ...[
                  Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                    const Icon(Icons.business,
                        size: 12, color: Colors.white60),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(currentAnime.studios!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                              color: Colors.white70,
                              fontSize: 11,
                              fontWeight: FontWeight.w600)),
                    ),
                  ]),
                  const SizedBox(height: 8),
                ],
                if (genres.isNotEmpty) ...[
                  Wrap(
                      alignment: WrapAlignment.center,
                      spacing: 5,
                      runSpacing: 5,
                      children: genres.take(3).map((g) {
                        return Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 8, vertical: 3),
                            decoration: BoxDecoration(
                                color: Colors.white.withOpacity(0.08),
                                borderRadius: BorderRadius.circular(16),
                                border: Border.all(
                                    color:
                                        Colors.white.withOpacity(0.15))),
                            child: Text(g,
                                style: const TextStyle(
                                    color: Colors.white70,
                                    fontSize: 9,
                                    fontWeight: FontWeight.w500)));
                      }).toList()),
                  const SizedBox(height: 10),
                ],
                Container(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  decoration: BoxDecoration(
                      color: Colors.black.withOpacity(0.5),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                          color: Colors.white.withOpacity(0.1))),
                  child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                      children: [
                        if (currentAnime.rating > 0)
                          _cardStat(
                              Icons.star,
                              currentAnime.rating.toStringAsFixed(1),
                              'تقييمك',
                              const Color(0xFFFFC857)),
                        if (currentAnime.globalRating != null)
                          _cardStat(
                              Icons.public,
                              currentAnime.globalRating!
                                  .toStringAsFixed(1),
                              'عالمي',
                              Colors.cyan),
                        if (currentAnime.releaseYear != null)
                          _cardStat(
                              Icons.calendar_today,
                              '${currentAnime.releaseYear}',
                              'السنة',
                              Colors.white70),
                        if (currentAnime.episodes > 0)
                          _cardStat(
                              isManga
                                  ? Icons.menu_book
                                  : Icons.play_circle_outline,
                              '${currentAnime.episodes}',
                              _episodeWord,
                              primaryColor),
                      ]),
                ),
                const SizedBox(height: 12),
                Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                  Container(
                      padding: const EdgeInsets.all(5),
                      decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: primaryColor.withOpacity(0.2),
                          border: Border.all(
                              color: primaryColor.withOpacity(0.5))),
                      child:
                          Icon(Icons.shield, size: 12, color: primaryColor)),
                  const SizedBox(width: 6),
                  Text('ذاكرة الأوتاكو',
                      style: TextStyle(
                          color: primaryColor,
                          fontSize: 10,
                          fontWeight: FontWeight.bold,
                          letterSpacing: 1.2)),
                ]),
                const SizedBox(height: 6),
                Text('BURHAN',
                    style: GoogleFonts.greatVibes(
                        fontSize: 30,
                        color: titleColor,
                        shadows: [
                          Shadow(
                              color: titleColor.withOpacity(0.7),
                              blurRadius: 10),
                          Shadow(
                              color: mediaColor.withOpacity(0.4),
                              blurRadius: 18),
                        ])),
              ]),
            ),
          ]),
        ),
      ),
    );
  }

  Widget _cardStat(
      IconData icon, String value, String label, Color color) {
    return Column(children: [
      Icon(icon, color: color, size: 18),
      const SizedBox(height: 3),
      Text(value,
          style: TextStyle(
              color: color, fontWeight: FontWeight.bold, fontSize: 13)),
      Text(label,
          style: const TextStyle(color: Colors.white54, fontSize: 9)),
    ]);
  }

  void _showShareDialog() {
    HapticFeedback.lightImpact();
    showDialog(
      context: context,
      builder: (dialogContext) => Dialog(
        backgroundColor: Colors.transparent,
        insetPadding: const EdgeInsets.all(20),
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            _buildShareCard(),
            const SizedBox(height: 20),
            Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              ElevatedButton.icon(
                onPressed: () {
                  Navigator.pop(dialogContext);
                  _shareCardImage();
                },
                style: ElevatedButton.styleFrom(
                    backgroundColor: primaryColorNotifier.value,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(
                        horizontal: 24, vertical: 12),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12))),
                icon: const Icon(Icons.share),
                label: const Text('مشاركة البطاقة',
                    style: TextStyle(fontWeight: FontWeight.bold)),
              ),
              const SizedBox(width: 12),
              IconButton(
                onPressed: () => Navigator.pop(dialogContext),
                style:
                    IconButton.styleFrom(backgroundColor: Colors.white12),
                icon: const Icon(Icons.close, color: Colors.white),
              ),
            ]),
          ]),
        ),
      ),
    );
  }

  Future<void> _shareCardImage() => shareCardImage();

  Future<void> _incrementWatchedEpisode() async {
    HapticFeedback.lightImpact();
    if (currentAnime.episodes > 0 &&
        currentAnime.watchedEpisodes >= currentAnime.episodes) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
            content: Text(currentAnime.isManga
                ? 'لقد أكملت جميع الفصول!'
                : 'لقد أكملت جميع الحلقات!')),
      );
      return;
    }
    setState(() {
      currentAnime.watchedEpisodes++;
      currentAnime.date = DateTime.now().toIso8601String();
    });
    final allAnimes = await storage.loadAnimes();
    final index = allAnimes.indexWhere((a) => a.id == currentAnime.id);
    if (index != -1) {
      final isNowComplete = currentAnime.episodes > 0 &&
          currentAnime.watchedEpisodes >= currentAnime.episodes;
      final isOneLeft = currentAnime.episodes > 0 &&
          currentAnime.watchedEpisodes == currentAnime.episodes - 1;
      if (isNowComplete) currentAnime.status = 'مكتمل';
      allAnimes[index] = currentAnime;
      await storage.saveAnimes(allAnimes);
      if (isNowComplete) AppEvents.fire('anime_completed');
      else if (isOneLeft) AppEvents.fire('one_episode_left');
      else AppEvents.fire('episode_done');
    }
  }

  Future<void> _fetchDataManually() async {
    if (currentAnime.title.trim().isEmpty) return;
    final hasNet = await _hasInternet();
    if (!hasNet) return;
    final progressNotifier = ValueNotifier<double>(0.0);
    Timer? progressTimer;
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (_) => AlertDialog(
        backgroundColor: panel,
        content: ValueListenableBuilder<double>(
          valueListenable: progressNotifier,
          builder: (context, value, _) =>
              Column(mainAxisSize: MainAxisSize.min, children: [
            const Icon(Icons.cloud_download,
                size: 50, color: Colors.cyan),
            const SizedBox(height: 16),
            const Text('جاري جلب البيانات...',
                style: TextStyle(
                    fontWeight: FontWeight.bold, fontSize: 15)),
            const SizedBox(height: 16),
            ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: LinearProgressIndicator(
                    value: value,
                    minHeight: 10,
                    backgroundColor: Colors.white12,
                    valueColor: AlwaysStoppedAnimation<Color>(
                        primaryColorNotifier.value))),
          ]),
        ),
      ),
    );
    progressTimer =
        Timer.periodic(const Duration(milliseconds: 200), (t) {
      if (progressNotifier.value < 0.9) progressNotifier.value += 0.02;
    });
    Map<String, dynamic>? data;
    try {
      data = await apiService
          .fetchAnimeData(
            currentAnime.title,
            downloadImages: true,
            mediaType: currentAnime.mediaType,
          )
          .timeout(const Duration(seconds: 120));
    } catch (_) {}
    progressTimer?.cancel();
    progressNotifier.value = 1.0;
    await Future.delayed(const Duration(milliseconds: 300));
    if (mounted) Navigator.pop(context);
    if (data == null) return;
    final fetchedData = data;
    final genres = fetchedData['genres'] as List? ?? [];
    final summary = fetchedData['summary'] as String? ?? '';
    final episodes = fetchedData['episodes'] as int? ?? 0;
    final subAnimesData = fetchedData['subAnimes'] as List? ?? [];
    final charactersData = fetchedData['characters'] as List? ?? [];
    final fetchedFormat = fetchedData['format'] as String?;
    final fetchedIdMal = (fetchedData['idMal'] as num?)?.toInt();
    if (!mounted) return;
    setState(() {
      if (genres.isNotEmpty) currentAnime.genre = genres.join('، ');
      if (summary.isNotEmpty) currentAnime.summary = summary;
      if (episodes > 0) currentAnime.episodes = episodes;
      if (fetchedData['globalRating'] != null) {
        currentAnime.globalRating = fetchedData['globalRating'];
      }
      if (fetchedData['releaseYear'] != null) {
        currentAnime.releaseYear = fetchedData['releaseYear'];
      }
      if (fetchedData['studios'] != null) {
        currentAnime.studios = fetchedData['studios'];
      }
      if (fetchedData['imageUrl'] != null) {
        currentAnime.imageUrl = fetchedData['imageUrl'];
      }
      if (fetchedData['imagePath'] != null &&
          currentAnime.imagePath == null) {
        currentAnime.imagePath = fetchedData['imagePath'];
      }
      if (charactersData.isNotEmpty) {
        currentAnime.characters =
            List<Map<String, dynamic>>.from(charactersData);
      }
      if (fetchedFormat != null) {
        currentAnime.format = fetchedFormat;
      }
      if (fetchedIdMal != null) currentAnime.idMal = fetchedIdMal;
    });
    final allAnimes = await storage.loadAnimes();
    final index = allAnimes.indexWhere((a) => a.id == currentAnime.id);
    if (index != -1) allAnimes[index] = currentAnime;
    if (subAnimesData.isNotEmpty) {
      for (var sub in subAnimesData) {
        final existingIndex = allAnimes.indexWhere((a) =>
            a.title == sub['title'] && a.parentId == currentAnime.id);
        if (existingIndex == -1) {
          final newSub = Anime(
            id: DateTime.now().microsecondsSinceEpoch.toString() +
                Random().nextInt(999).toString(),
            title: sub['title'],
            partName: sub['partName'],
            parentId: currentAnime.id,
            episodes: sub['episodes'] ?? 0,
            summary: sub['summary'] ?? '',
            genre: sub['genre'] ?? '',
            globalRating: sub['globalRating'],
            releaseYear: sub['releaseYear'],
            imageUrl: sub['imageUrl'],
            imagePath: sub['imagePath'],
            characters: (sub['characters'] as List?)
                    ?.map((e) => Map<String, dynamic>.from(e))
                    .toList() ??
                [],
            format: sub['format'],
            idMal: sub['idMal'],
            mediaType: currentAnime.mediaType,
          );
          allAnimes.add(newSub);
        }
      }
    }
    await storage.saveAnimes(allAnimes);
    await _loadData();
    AppEvents.fire('anime_edited');
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('تم جلب البيانات وحفظ الصور محلياً!')),
    );
  }

  void _addSubAnime() {
    final controller = TextEditingController();
    showDialog(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: panel,
        title: const Text('إضافة موسم أو فيلم يدوياً'),
        content: TextField(
            controller: controller,
            decoration: const InputDecoration(
                labelText: 'اسم الموسم (مثلاً: الموسم الثاني)')),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('إلغاء')),
          FilledButton(
            onPressed: () async {
              if (controller.text.trim().isEmpty) return;
              final newSub = Anime(
                id: DateTime.now().microsecondsSinceEpoch.toString(),
                title: currentAnime.title,
                partName: controller.text.trim(),
                parentId: currentAnime.id,
                mediaType: currentAnime.mediaType,
              );
              final allAnimes = await storage.loadAnimes();
              allAnimes.add(newSub);
              await storage.saveAnimes(allAnimes);
              if (mounted) Navigator.pop(dialogContext);
              await _loadData();
              AppEvents.fire('anime_edited');
            },
            child: const Text('إضافة'),
          ),
        ],
      ),
    );
  }

  Widget _section(String title, String value, IconData icon) {
    if (value.trim().isEmpty) return const SizedBox.shrink();
    final primaryColor = primaryColorNotifier.value;
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(15),
      decoration: BoxDecoration(
        color: panel,
        borderRadius: BorderRadius.circular(15),
        border: Border.all(
            color: primaryColor.withOpacity(0.3), width: 1),
        boxShadow: [
          BoxShadow(
              color: primaryColor.withOpacity(0.2),
              blurRadius: 15,
              spreadRadius: 2)
        ],
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Icon(icon, color: primaryColor, size: 20),
          const SizedBox(width: 8),
          Text(title,
              style: const TextStyle(
                  fontWeight: FontWeight.bold, fontSize: 15)),
        ]),
        const SizedBox(height: 10),
        Text(value,
            style: const TextStyle(
                height: 1.7, color: Colors.white70, fontSize: 14)),
      ]),
    );
  }

  // 🆕 التوصيات: صور محلية + قابلة للنقر → صفحة المعاينة
  Widget _buildRecommendationsSection(Color primaryColor) {
    if (!_loadingRecs &&
        _recommendations.isEmpty &&
        !currentAnime.hasCachedRecommendations) {
      return const SizedBox.shrink();
    }
    return Container(
      padding: const EdgeInsets.all(15),
      margin: const EdgeInsets.only(bottom: 14),
      decoration: BoxDecoration(
          color: panel,
          borderRadius: BorderRadius.circular(16),
          border:
              Border.all(color: primaryColor.withOpacity(0.3))),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Icon(Icons.recommend, color: primaryColor, size: 20),
          const SizedBox(width: 8),
          const Text('أنميات مشابهة',
              style:
                  TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
          const Spacer(),
          if (_refreshingRecs)
            const SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(strokeWidth: 2))
          else
            IconButton(
                tooltip: 'تحديث التوصيات',
                icon: const Icon(Icons.refresh,
                    color: Colors.cyan, size: 20),
                onPressed: _refreshRecommendations),
        ]),
        const SizedBox(height: 12),
        if (_loadingRecs)
          const Center(
              child: Padding(
                  padding: EdgeInsets.all(16),
                  child: CircularProgressIndicator()))
        else if (_recommendations.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 12),
            child: Center(
                child: Text('لا توجد توصيات محفوظة. اضغط زر التحديث.',
                    style:
                        TextStyle(color: Colors.white54, fontSize: 12))),
          )
        else
          SizedBox(
            height: 180,
            child: ListView.builder(
              scrollDirection: Axis.horizontal,
              itemCount: _recommendations.length,
              itemBuilder: (_, i) {
                final r = _recommendations[i];
                final hasLocalImage =
                    r.imagePath != null && File(r.imagePath!).existsSync();
                return GestureDetector(
                  onTap: () {
                    HapticFeedback.selectionClick();
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                          builder: (_) => MediaPreviewScreen(item: r)),
                    ).then((_) => _loadData());
                  },
                  child: Container(
                    width: 110,
                    margin: const EdgeInsets.only(left: 8),
                    child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          ClipRRect(
                            borderRadius: BorderRadius.circular(8),
                            child: hasLocalImage
                                ? Image.file(File(r.imagePath!),
                                    width: 110,
                                    height: 140,
                                    fit: BoxFit.cover,
                                    errorBuilder: (_, __, ___) =>
                                        _recImagePlaceholder(
                                            r, primaryColor))
                                : r.imageUrl != null
                                    ? CachedNetworkImage(
                                        imageUrl: r.imageUrl!,
                                        width: 110,
                                        height: 140,
                                        fit: BoxFit.cover,
                                        errorWidget: (_, __, ___) =>
                                            _recImagePlaceholder(
                                                r, primaryColor))
                                    : _recImagePlaceholder(
                                        r, primaryColor),
                          ),
                          const SizedBox(height: 4),
                          Text(r.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.bold)),
                          if (r.score != null)
                            Text('⭐ ${r.score!.toStringAsFixed(1)}',
                                style: const TextStyle(
                                    fontSize: 9,
                                    color: Color(0xFFFFC857))),
                        ]),
                  ),
                );
              },
            ),
          ),
      ]),
    );
  }

  Widget _recImagePlaceholder(
      RecommendationItem r, Color primaryColor) {
    return Container(
      width: 110,
      height: 140,
      color: Colors.black26,
      child: Icon(
        r.isManga ? Icons.menu_book : Icons.movie,
        color: primaryColor,
        size: 30,
      ),
    );
  }

  Widget _buildCharacters() {
    if (currentAnime.characters.isEmpty) return const SizedBox.shrink();
    final primaryColor = primaryColorNotifier.value;
    return Container(
      padding: const EdgeInsets.all(15),
      margin: const EdgeInsets.only(bottom: 14),
      decoration: BoxDecoration(
          color: panel,
          borderRadius: BorderRadius.circular(16),
          border:
              Border.all(color: primaryColor.withOpacity(0.3))),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Icon(Icons.people, color: primaryColor, size: 20),
          const SizedBox(width: 8),
          const Text('الشخصيات الرئيسية',
              style:
                  TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
        ]),
        const SizedBox(height: 12),
        SizedBox(
          height: 110,
          child: ListView.builder(
            scrollDirection: Axis.horizontal,
            itemCount: currentAnime.characters.length,
            itemBuilder: (context, index) {
              final char = currentAnime.characters[index];
              final imgPath = char['imagePath'] as String?;
              final imgUrl = char['imageUrl'] as String?;
              ImageProvider? imageProvider;
              if (imgPath != null && File(imgPath).existsSync()) {
                imageProvider = FileImage(File(imgPath));
              } else if (imgUrl != null && imgUrl.isNotEmpty) {
                imageProvider = CachedNetworkImageProvider(imgUrl);
              }
              return Padding(
                padding: const EdgeInsets.only(left: 10),
                child: Column(children: [
                  GestureDetector(
                    onTap: () =>
                        _showCharacterImageZoom(imgPath, imgUrl),
                    child: CircleAvatar(
                      radius: 38,
                      backgroundColor: Colors.white10,
                      backgroundImage: imageProvider,
                      child: imageProvider == null
                          ? const Icon(Icons.person,
                              color: Colors.white54, size: 30)
                          : null,
                    ),
                  ),
                  const SizedBox(height: 6),
                  SizedBox(
                    width: 85,
                    child: Text(char['name'] ?? '',
                        textAlign: TextAlign.center,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            color: Colors.white70, fontSize: 11)),
                  ),
                ]),
              );
            },
          ),
        ),
      ]),
    );
  }

  Widget _buildScenes() {
    final primaryColor = primaryColorNotifier.value;
    final scenes = currentAnime.scenes;
    return Container(
      padding: const EdgeInsets.all(15),
      margin: const EdgeInsets.only(bottom: 14),
      decoration: BoxDecoration(
          color: panel,
          borderRadius: BorderRadius.circular(16),
          border:
              Border.all(color: primaryColor.withOpacity(0.3))),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Icon(Icons.collections, color: primaryColor, size: 20),
          const SizedBox(width: 8),
          Text(
              currentAnime.isManga
                  ? 'صور من المانغا'
                  : 'مشاهد من الأنمي',
              style: const TextStyle(
                  fontWeight: FontWeight.bold, fontSize: 16)),
          const Spacer(),
          if (_fetchingScenes)
            const SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(strokeWidth: 2))
          else
            IconButton(
                tooltip: 'جلب المزيد',
                icon: const Icon(Icons.add_photo_alternate,
                    color: Colors.cyan),
                onPressed: _fetchScenes),
        ]),
        const SizedBox(height: 10),
        if (scenes.isEmpty && !_fetchingScenes)
          Text(currentAnime.isManga ? 'لا توجد صور.' : 'لا توجد مشاهد.',
              style:
                  const TextStyle(color: Colors.white54, fontSize: 12))
        else
          GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: scenes.length,
            gridDelegate:
                const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 3,
                    crossAxisSpacing: 8,
                    mainAxisSpacing: 8,
                    childAspectRatio: 1.45),
            itemBuilder: (context, index) {
              final scene = scenes[index];
              final path = scene['imagePath'] as String?;
              final url = scene['imageUrl'] as String?;
              Widget imgWidget;
              if (path != null && File(path).existsSync()) {
                imgWidget = Image.file(File(path), fit: BoxFit.cover);
              } else if (url != null && url.isNotEmpty) {
                imgWidget =
                    CachedNetworkImage(imageUrl: url, fit: BoxFit.cover);
              } else {
                imgWidget = Container(
                    color: Colors.black26,
                    child: const Icon(Icons.image,
                        color: Colors.white24));
              }
              return Stack(children: [
                GestureDetector(
                  onTap: () => _showSceneZoom(path, url),
                  child: ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: SizedBox.expand(child: imgWidget)),
                ),
                Positioned(
                  top: 2,
                  right: 2,
                  child: Material(
                    color: Colors.black54,
                    borderRadius: BorderRadius.circular(30),
                    child: InkWell(
                      onTap: () => _deleteScene(index),
                      borderRadius: BorderRadius.circular(30),
                      child: const Padding(
                          padding: EdgeInsets.all(4),
                          child: Icon(Icons.close,
                              size: 14, color: Colors.redAccent)),
                    ),
                  ),
                ),
              ]);
            },
          ),
      ]),
    );
  }

  Future<void> _fetchScenes() async {
    if (currentAnime.title.trim().isEmpty) return;
    final hasNet = await _hasInternet();
    if (!hasNet) return;
    setState(() => _fetchingScenes = true);
    try {
      final result = await apiService.fetchAnimeScenes(
        animeTitle: currentAnime.title,
        idMal: currentAnime.idMal,
        downloadImages: true,
        mediaType: currentAnime.mediaType,
      );
      final scenes = result['scenes'] as List? ?? [];
      final newIdMal = result['idMal'] as int?;
      if (scenes.isEmpty) return;
      final existingUrls = currentAnime.scenes
          .map((s) => s['imageUrl']?.toString() ?? '')
          .toSet();
      final newScenes = <Map<String, dynamic>>[];
      for (var s in scenes) {
        final url = s['imageUrl']?.toString() ?? '';
        if (url.isNotEmpty && !existingUrls.contains(url)) {
          newScenes.add(Map<String, dynamic>.from(s));
        }
      }
      currentAnime.scenes = [...currentAnime.scenes, ...newScenes];
      if (newIdMal != null) currentAnime.idMal = newIdMal;
      final allAnimes = await storage.loadAnimes();
      final idx = allAnimes.indexWhere((a) => a.id == currentAnime.id);
      if (idx != -1) {
        allAnimes[idx].scenes = currentAnime.scenes;
        if (newIdMal != null) allAnimes[idx].idMal = newIdMal;
        await storage.saveAnimes(allAnimes);
      }
      if (mounted) {
        setState(() {});
        AppEvents.fire('anime_edited');
      }
    } finally {
      if (mounted) setState(() => _fetchingScenes = false);
    }
  }

  Future<void> deleteScene(int index) async {
    if (index < 0 || index >= currentAnime.scenes.length) return;
    final scene = currentAnime.scenes[index];
    final path = scene['imagePath'] as String?;
    if (path != null && path.isNotEmpty) {
      try {
        final f = File(path);
        if (await f.exists()) await f.delete();
      } catch (_) {}
    }
    currentAnime.scenes.removeAt(index);
    final allAnimes = await storage.loadAnimes();
    final idx = allAnimes.indexWhere((a) => a.id == currentAnime.id);
    if (idx != -1) {
      allAnimes[idx].scenes = currentAnime.scenes;
      await storage.saveAnimes(allAnimes);
    }
    if (mounted) setState(() {});
  }

  Future<void> _deleteScene(int index) => deleteScene(index);

  Widget _coverCard(String? path, {required bool isFront}) {
    final primaryColor = primaryColorNotifier.value;
    return Container(
      width: 240,
      height: 360,
      margin: const EdgeInsets.only(right: 12),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(8),
        boxShadow: [
          BoxShadow(
              color: Colors.black.withOpacity(0.8),
              blurRadius: 20,
              spreadRadius: 2,
              offset: const Offset(5, 15))
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(8),
        child: Container(
          decoration: BoxDecoration(
            border: Border.all(
                color: isFront
                    ? primaryColor.withOpacity(0.8)
                    : Colors.purpleAccent.withOpacity(0.8),
                width: 2.5),
            color: Colors.black,
          ),
          child: path != null && File(path).existsSync()
              ? Image.file(File(path), fit: BoxFit.cover)
              : Container(
                  color: panel,
                  child: const Icon(Icons.movie_creation_outlined,
                      size: 65, color: Colors.white30)),
        ),
      ),
    );
  }

  Widget _coverWith3D() {
    return GestureDetector(
      onTap: _showImageZoom,
      child: AnimatedBuilder(
        animation: _rotationAnimation,
        builder: (context, child) {
          final angle = _rotationAnimation.value;
          final isFront = cos(angle) >= 0;
          final displayImagePath = isFront
              ? currentAnime.imagePath
              : (currentAnime.backImagePath ??
                  currentAnime.imagePath);
          final opacity = cos(angle).abs().clamp(0.1, 1.0);
          return Container(
            height: 420,
            margin:
                const EdgeInsets.symmetric(horizontal: 10, vertical: 15),
            child: Stack(alignment: Alignment.center, children: [
              Positioned(
                bottom: 20,
                child: Transform(
                  transform: Matrix4.identity()
                    ..translate(angle * 20, 0.0)
                    ..scale(cos(angle).abs() * 0.6 + 0.4, 1.0),
                  child: Container(
                    width: 220,
                    height: 25,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(100),
                      boxShadow: [
                        BoxShadow(
                            color: Colors.black.withOpacity(0.7),
                            blurRadius: 25,
                            spreadRadius: 5)
                      ],
                      color: Colors.black87,
                    ),
                  ),
                ),
              ),
              Opacity(
                opacity: opacity.toDouble(),
                child: Transform(
                  alignment: Alignment.center,
                  transform: Matrix4.identity()
                    ..setEntry(3, 2, 0.0015)
                    ..rotateY(angle),
                  child: isFront
                      ? _coverCard(displayImagePath, isFront: true)
                      : Transform(
                          alignment: Alignment.center,
                          transform: Matrix4.identity()
                            ..scale(-1.0, 1.0, 1.0),
                          child: _coverCard(displayImagePath,
                              isFront: false)),
                ),
              ),
            ]),
          );
        },
      ),
    );
  }

  Widget _buildVideosSection() {
    final videos = currentAnime.videoPaths;
    final isManga = currentAnime.isManga;
    return Container(
      padding: const EdgeInsets.all(15),
      margin: const EdgeInsets.only(bottom: 14),
      decoration: BoxDecoration(
          color: panel,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: Colors.white10)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          const Icon(Icons.video_library, color: Colors.cyan),
          const SizedBox(width: 8),
          Expanded(
              child: Text(
            videos.isEmpty
                ? (isManga ? 'فيديوهات المانغا' : 'تذكارات فيديو')
                : (isManga
                    ? 'فيديوهات (${videos.length})'
                    : 'تذكارات فيديو (${videos.length})'),
            style: const TextStyle(
                fontSize: 16, fontWeight: FontWeight.bold),
          )),
          IconButton(
              tooltip: 'إضافة فيديو',
              icon: const Icon(Icons.video_call, color: Colors.cyan),
              onPressed: _pickVideo),
        ]),
        if (videos.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 12),
            child: Center(
                child: Text(
                    'لا يوجد فيديو مضاف. اضغط على الأيقونة لإضافة فيديو من المعرض.',
                    style: TextStyle(
                        color: Colors.white54, fontSize: 12),
                    textAlign: TextAlign.center)),
          ),
        if (videos.isNotEmpty)
          ...videos.asMap().entries.map((entry) =>
              _buildVideoItem(entry.value, entry.key)),
      ]),
    );
  }

  Widget _buildVideoItem(String path, int index) {
    final isFailed = _failedVideos.contains(path);
    final fileExists = File(path).existsSync();
    final chewie = _chewieControllers[path];
    final isReady = chewie != null &&
        chewie.videoPlayerController.value.isInitialized;

    final borderColor =
        isFailed ? Colors.redAccent.withOpacity(0.4) : Colors.white12;
    final labelColor = isFailed ? Colors.redAccent : Colors.cyan;

    return Container(
      margin: const EdgeInsets.only(top: 12),
      decoration: BoxDecoration(
        color: Colors.black26,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: borderColor),
      ),
      child: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 6, 6, 0),
          child: Row(children: [
            Container(
              padding:
                  const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              decoration: BoxDecoration(
                  color: labelColor.withOpacity(0.2),
                  borderRadius: BorderRadius.circular(6)),
              child: Text('فيديو ${index + 1}',
                  style: TextStyle(
                      color: labelColor,
                      fontSize: 11,
                      fontWeight: FontWeight.bold)),
            ),
            if (isFailed) ...[
              const SizedBox(width: 6),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                decoration: BoxDecoration(
                    color: Colors.redAccent.withOpacity(0.2),
                    borderRadius: BorderRadius.circular(4)),
                child: Text(
                  fileExists ? 'فشل' : 'مفقود',
                  style: const TextStyle(
                      color: Colors.redAccent,
                      fontSize: 9,
                      fontWeight: FontWeight.bold),
                ),
              ),
            ],
            const Spacer(),
            if (isFailed && fileExists)
              IconButton(
                tooltip: 'إعادة المحاولة',
                icon: const Icon(Icons.refresh,
                    color: Colors.cyan, size: 20),
                onPressed: () {
                  setState(() => _failedVideos.remove(path));
                  _initializeVideo(path);
                },
              ),
            IconButton(
              tooltip: 'حذف',
              icon: const Icon(Icons.delete_outline,
                  color: Colors.redAccent, size: 20),
              onPressed: () => _deleteVideo(path, index),
            ),
          ]),
        ),
        if (isFailed)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            child: Column(children: [
              Icon(
                fileExists
                    ? Icons.error_outline
                    : Icons.folder_off_outlined,
                color: Colors.redAccent,
                size: 44,
              ),
              const SizedBox(height: 8),
              Text(
                fileExists ? 'تعذر تشغيل الفيديو' : 'الملف غير موجود',
                style: const TextStyle(
                    color: Colors.redAccent,
                    fontWeight: FontWeight.bold,
                    fontSize: 14),
              ),
              const SizedBox(height: 4),
              Text(
                fileExists
                    ? 'قد يكون الملف تالفاً أو بصيغة غير مدعومة'
                    : 'ربما تم حذف الفيديو من الجهاز أو نقل مكانه',
                style: const TextStyle(
                    color: Colors.white54, fontSize: 11),
                textAlign: TextAlign.center,
              ),
              if (fileExists) ...[
                const SizedBox(height: 10),
                TextButton.icon(
                  onPressed: () {
                    setState(() => _failedVideos.remove(path));
                    _initializeVideo(path);
                  },
                  icon: const Icon(Icons.refresh, size: 16),
                  label: const Text('إعادة المحاولة'),
                ),
              ],
            ]),
          )
        else if (isReady)
          ClipRRect(
            borderRadius: const BorderRadius.vertical(
                bottom: Radius.circular(12)),
            child: AspectRatio(
              aspectRatio:
                  chewie.videoPlayerController.value.aspectRatio,
              child: Chewie(controller: chewie),
            ),
          )
        else
          const Padding(
            padding: EdgeInsets.all(24),
            child: Center(
              child: Column(children: [
                CircularProgressIndicator(),
                SizedBox(height: 10),
                Text('جاري تحميل الفيديو...',
                    style: TextStyle(
                        color: Colors.white54, fontSize: 11)),
              ]),
            ),
          ),
      ]),
    );
  }

  Widget _buildSubAnimeGridItem(Anime sub, Color primaryColor) {
    final hasLocalImage = sub.imagePath != null &&
        sub.imagePath!.isNotEmpty &&
        File(sub.imagePath!).existsSync();
    final isOriginal = sub.parentId == null;
    List<String> subtitleParts = [];
    if (isOriginal) subtitleParts.add('العمل الأصلي');
    else if (sub.partName != null) subtitleParts.add(sub.partName!);
    if (sub.releaseYear != null) subtitleParts.add('${sub.releaseYear}');
    if (sub.episodes > 0) {
      final word = sub.isManga ? 'فصل' : 'حلقة';
      subtitleParts.add('${sub.episodes} $word');
    }
    return Container(
      decoration: BoxDecoration(
          color: panel,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
              color: isOriginal
                  ? primaryColor.withOpacity(0.5)
                  : Colors.white12,
              width: isOriginal ? 2 : 1)),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () async {
          await Navigator.push(
              context,
              MaterialPageRoute(
                  builder: (_) => AnimeDetailsScreen(anime: sub)));
          await _loadData();
        },
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Expanded(
              child: Stack(fit: StackFit.expand, children: [
            ClipRRect(
              borderRadius:
                  const BorderRadius.vertical(top: Radius.circular(11)),
              child: hasLocalImage
                  ? Image.file(File(sub.imagePath!), fit: BoxFit.cover)
                  : Container(
                      color: primaryColor.withOpacity(0.2),
                      child: const Icon(Icons.playlist_play,
                          color: Colors.white, size: 40)),
            ),
            Positioned(
              top: 4,
              right: 4,
              child: Material(
                color: Colors.black54,
                borderRadius: BorderRadius.circular(20),
                child: InkWell(
                  borderRadius: BorderRadius.circular(20),
                  onTap: () => _deleteSubAnime(sub),
                  child: const Padding(
                      padding: EdgeInsets.all(6),
                      child: Icon(Icons.delete_outline,
                          size: 16, color: Colors.redAccent)),
                ),
              ),
            ),
            if (isOriginal)
              Positioned(
                top: 4,
                left: 4,
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(
                      color: primaryColor,
                      borderRadius: BorderRadius.circular(4)),
                  child: const Text('الأصلي',
                      style: TextStyle(
                          fontSize: 8,
                          fontWeight: FontWeight.bold,
                          color: Colors.white)),
                ),
              ),
          ])),
          Padding(
            padding: const EdgeInsets.all(8),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(sub.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                      fontWeight: FontWeight.bold, fontSize: 12)),
              const SizedBox(height: 2),
              Text(subtitleParts.join(' • '),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style:
                      const TextStyle(color: Colors.white54, fontSize: 9)),
            ]),
          ),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final title = currentAnime.title.trim().isEmpty
        ? 'عمل بدون اسم'
        : currentAnime.title;
    final genres = currentAnime.genre
        .split('،')
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList();
    final primaryColor = primaryColorNotifier.value;
    double progress = currentAnime.episodes > 0
        ? currentAnime.watchedEpisodes / currentAnime.episodes
        : 0.0;
    if (progress > 1.0) progress = 1.0;
    final isOriginalAnime = currentAnime.parentId == null;
    final sectionTitle = isOriginalAnime
        ? 'المواسم والأفلام المرتبطة'
        : 'الأجزاء الأخرى من السلسلة';
    final isManga = currentAnime.isManga;
    final mediaColor = isManga ? Colors.orange : Colors.cyan;
    final mediaLabel = isManga ? 'مانغا' : 'أنمي';
    final mediaIcon = isManga ? Icons.menu_book : Icons.movie;
    final showContinueButton = !currentAnime.isCompleted ||
        currentAnime.manuallyInContinueWatching;

    return Scaffold(
      backgroundColor: background,
      appBar: AppBar(
        backgroundColor: background,
        title: Text(isOriginalAnime
            ? (isManga ? 'تفاصيل المانغا' : 'تفاصيل الأنمي')
            : 'تفاصيل الموسم/الفيلم'),
        centerTitle: true,
        actions: [
          IconButton(
              tooltip: 'إحصائيات MAL',
              icon: const Icon(Icons.analytics_outlined,
                  color: Colors.cyan),
              onPressed: _showMalStats),
          if (!isManga)
            IconButton(
                tooltip: 'الإعلان الرسمي',
                icon: const Icon(Icons.play_circle_outline,
                    color: Colors.redAccent),
                onPressed: _openTrailer),
          IconButton(
              tooltip:
                  isManga ? 'تحويل إلى أنمي' : 'تحويل إلى مانغا',
              icon: Icon(mediaIcon, color: mediaColor),
              onPressed: _showMediaTypeSelector),
          IconButton(
              tooltip: 'تعديل البيانات',
              icon: const Icon(Icons.edit, color: Colors.white70),
              onPressed: _editAnimeDetails),
          if (isOriginalAnime)
            IconButton(
                tooltip: 'جلب صورة الغلاف',
                icon: const Icon(Icons.image,
                    color: Colors.orangeAccent),
                onPressed: _fetchMainImageOnly),
          IconButton(
              tooltip: 'صنع بطاقة',
              icon: const Icon(Icons.dashboard_customize_outlined,
                  color: Colors.cyan),
              onPressed: _showShareDialog),
        ],
      ),
      body: Scrollbar(
        controller: _scrollController,
        thumbVisibility: true,
        thickness: 5,
        radius: const Radius.circular(4),
        child: ListView(
          controller: _scrollController,
          padding: const EdgeInsets.all(16),
          children: [
            _coverWith3D(),
            const SizedBox(height: 18),
            Text(title,
                textAlign: TextAlign.center,
                style: TextStyle(
                    fontSize: 25,
                    fontWeight: FontWeight.w900,
                    color: titleColorNotifier.value)),
            if (currentAnime.partName != null &&
                currentAnime.partName!.isNotEmpty)
              Text(currentAnime.partName!,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                      fontSize: 16,
                      color: primaryColor,
                      fontWeight: FontWeight.bold)),
            const SizedBox(height: 14),
            Wrap(
                alignment: WrapAlignment.center,
                spacing: 8,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  if (currentAnime.status.isNotEmpty)
                    Chip(
                        avatar: const Icon(Icons.bookmark_outline,
                            size: 18),
                        label: Text(currentAnime.status)),
                  InkWell(
                      onTap: _showMediaTypeSelector,
                      borderRadius: BorderRadius.circular(20),
                      child: Chip(
                        avatar: Icon(mediaIcon,
                            size: 16, color: mediaColor),
                        label: Row(mainAxisSize: MainAxisSize.min, children: [
                          Text(mediaLabel,
                              style: TextStyle(
                                  fontWeight: FontWeight.bold,
                                  color: mediaColor)),
                          const SizedBox(width: 4),
                          Icon(Icons.keyboard_arrow_down,
                              size: 14,
                              color: mediaColor.withOpacity(0.7)),
                        ]),
                        backgroundColor: mediaColor.withOpacity(0.15),
                        side: BorderSide(
                            color: mediaColor.withOpacity(0.5)),
                      )),
                  if (currentAnime.releaseYear != null)
                    Chip(
                        avatar: const Icon(Icons.calendar_today,
                            size: 16),
                        label: Text('${currentAnime.releaseYear}'),
                        backgroundColor: primaryColor.withOpacity(0.2),
                        side: BorderSide(
                            color: primaryColor.withOpacity(0.5))),
                  if (currentAnime.studios != null &&
                      currentAnime.studios!.isNotEmpty)
                    Chip(
                        avatar:
                            const Icon(Icons.business, size: 16),
                        label: Text(currentAnime.studios!),
                        backgroundColor: primaryColor.withOpacity(0.2),
                        side: BorderSide(
                            color: primaryColor.withOpacity(0.5))),
                  ...genres.map((genre) => Chip(
                      avatar: const Icon(Icons.category_outlined,
                          size: 18),
                      label: Text(genre),
                      backgroundColor:
                          primaryColor.withOpacity(0.2),
                      side: BorderSide(
                          color: primaryColor.withOpacity(0.5)))),
                  IconButton(
                      tooltip: 'جلب البيانات والمواسم',
                      onPressed: _fetchDataManually,
                      icon: const Icon(Icons.cloud_download_outlined,
                          color: Colors.cyan)),
                ]),
            if (showContinueButton)
              Padding(
                padding: const EdgeInsets.only(top: 6, bottom: 14),
                child: SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: _toggleContinueWatching,
                    icon: Icon(
                        currentAnime.manuallyInContinueWatching
                            ? Icons.play_circle_filled
                            : Icons.play_circle_outline,
                        size: 18),
                    label: Text(
                        currentAnime.manuallyInContinueWatching
                            ? 'إزالة من "استمر في المشاهدة"'
                            : 'أضف إلى "استمر في المشاهدة"',
                        style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.bold)),
                    style: OutlinedButton.styleFrom(
                      foregroundColor:
                          currentAnime.manuallyInContinueWatching
                              ? Colors.orangeAccent
                              : Colors.cyan,
                      side: BorderSide(
                          color:
                              currentAnime.manuallyInContinueWatching
                                  ? Colors.orangeAccent
                                  : Colors.cyan),
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12)),
                    ),
                  ),
                ),
              ),
            if (subAnimes.isNotEmpty || isOriginalAnime) ...[
              const SizedBox(height: 8),
              Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(sectionTitle,
                        style: const TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.bold,
                            color: Colors.white)),
                    Row(children: [
                      IconButton(
                        tooltip: _isSeasonGridView
                            ? 'عرض قائمة'
                            : 'عرض شبكة',
                        icon: Icon(
                            _isSeasonGridView
                                ? Icons.view_list
                                : Icons.grid_view,
                            color: Colors.white70,
                            size: 20),
                        onPressed: _toggleSeasonView,
                      ),
                      if (isOriginalAnime)
                        TextButton.icon(
                            onPressed: _addSubAnime,
                            icon: const Icon(Icons.add, size: 16),
                            label: const Text('إضافة')),
                    ]),
                  ]),
              const SizedBox(height: 10),
              if (subAnimes.isEmpty)
                const Text(
                    'لا توجد مواسم مضافة. اضغط "جلب البيانات" للبحث عنها.',
                    style: TextStyle(
                        color: Colors.white54, fontSize: 12))
              else if (_isSeasonGridView)
                GridView.builder(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  itemCount: subAnimes.length,
                  gridDelegate:
                      const SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: 2,
                          crossAxisSpacing: 10,
                          mainAxisSpacing: 10,
                          childAspectRatio: 0.72),
                  itemBuilder: (context, index) =>
                      _buildSubAnimeGridItem(
                          subAnimes[index], primaryColor),
                )
              else
                ...subAnimes.map((sub) {
                  final hasLocalImage = sub.imagePath != null &&
                      sub.imagePath!.isNotEmpty &&
                      File(sub.imagePath!).existsSync();
                  final isOriginal = sub.parentId == null;
                  List<String> subtitleParts = [];
                  if (isOriginal) subtitleParts.add('العمل الأصلي');
                  else if (sub.partName != null) {
                    subtitleParts.add(sub.partName!);
                  }
                  if (sub.releaseYear != null) {
                    subtitleParts.add('${sub.releaseYear}');
                  }
                  if (sub.episodes > 0) {
                    final word = sub.isManga ? 'فصل' : 'حلقة';
                    subtitleParts.add('${sub.episodes} $word');
                  }
                  return Container(
                    margin: const EdgeInsets.only(bottom: 8),
                    decoration: BoxDecoration(
                        color: panel,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                            color: isOriginal
                                ? primaryColor.withOpacity(0.5)
                                : Colors.white12,
                            width: isOriginal ? 2 : 1)),
                    child: ListTile(
                      contentPadding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 5),
                      leading: ClipRRect(
                          borderRadius: BorderRadius.circular(8),
                          child: hasLocalImage
                              ? Image.file(File(sub.imagePath!),
                                  width: 50,
                                  height: 50,
                                  fit: BoxFit.cover)
                              : Container(
                                  width: 50,
                                  height: 50,
                                  color:
                                      primaryColor.withOpacity(0.2),
                                  child: const Icon(
                                      Icons.playlist_play,
                                      color: Colors.white))),
                      title: Text(sub.title,
                          style: TextStyle(
                              fontWeight: FontWeight.bold,
                              color: isOriginal
                                  ? primaryColor
                                  : Colors.white)),
                      subtitle: Text(subtitleParts.join(' • '),
                          style: const TextStyle(
                              color: Colors.white54,
                              fontSize: 11)),
                      trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            IconButton(
                                icon: const Icon(
                                    Icons.delete_outline,
                                    color: Colors.redAccent,
                                    size: 20),
                                onPressed: () =>
                                    _deleteSubAnime(sub)),
                            const Icon(Icons.arrow_forward_ios,
                                size: 14, color: Colors.white38),
                          ]),
                      onTap: () async {
                        await Navigator.push(
                            context,
                            MaterialPageRoute(
                                builder: (_) =>
                                    AnimeDetailsScreen(anime: sub)));
                        await _loadData();
                      },
                    ),
                  );
                }),
            ],
            const SizedBox(height: 22),
            if (currentAnime.episodes > 0)
              Container(
                padding: const EdgeInsets.all(15),
                margin: const EdgeInsets.only(bottom: 14),
                decoration: BoxDecoration(
                    color: panel,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(
                        color: primaryColor.withOpacity(0.4))),
                child: Column(children: [
                  Row(
                      mainAxisAlignment:
                          MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                            isManga
                                ? 'تقدم القراءة'
                                : 'تقدم المشاهدة',
                            style: const TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 16)),
                        Text(
                            '${currentAnime.watchedEpisodes} / ${currentAnime.episodes} $_episodeWord',
                            style: TextStyle(
                                color: primaryColor,
                                fontWeight: FontWeight.bold)),
                      ]),
                  const SizedBox(height: 12),
                  ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: LinearProgressIndicator(
                          value: progress,
                          minHeight: 10,
                          backgroundColor: Colors.white12,
                          valueColor:
                              AlwaysStoppedAnimation<Color>(
                                  primaryColor))),
                  const SizedBox(height: 12),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      onPressed: _incrementWatchedEpisode,
                      style: OutlinedButton.styleFrom(
                          foregroundColor: primaryColor,
                          side: BorderSide(color: primaryColor),
                          shape: RoundedRectangleBorder(
                              borderRadius:
                                  BorderRadius.circular(12))),
                      icon: const Icon(Icons.add),
                      label: Text(isManga
                          ? 'قرأت $_episodeWord جديداً (+1)'
                          : 'شاهدت $_episodeWord جديدة (+1)'),
                    ),
                  ),
                ]),
              ),
            _buildCharacters(),
            _buildScenes(),
            _buildRecommendationsSection(primaryColor),
            _buildVideosSection(),
            _section('ملخص القصة', currentAnime.summary,
                Icons.menu_book_outlined),
            _section('ذكرياتك', currentAnime.memory,
                Icons.auto_awesome_outlined),
          ],
        ),
      ),
    );
  }
}