import 'dart:io';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import '../main.dart';
import '../models/anime.dart';
import '../models/anime_extra.dart';
import '../models/watchlist_item.dart';
import '../services/anime_extra_service.dart';
import '../services/marked_anime_service.dart';
import '../services/storage_service.dart';
import '../services/watchlist_service.dart';

class MediaPreviewScreen extends StatefulWidget {
  final RecommendationItem item;
  final bool showAddToWatchlist;

  const MediaPreviewScreen({
    super.key,
    required this.item,
    this.showAddToWatchlist = true,
  });

  @override
  State<MediaPreviewScreen> createState() => _MediaPreviewScreenState();
}

class _MediaPreviewScreenState extends State<MediaPreviewScreen> {
  static const Color background = Color(0xFF111318);
  static const Color panel = Color(0xFF1B1F28);

  RecommendationItem? _fullItem;
  bool _loading = true;
  bool _inLibrary = false;
  bool _inWatchlist = false;
  bool _addingToLibrary = false;
  bool _addingToWatchlist = false;

  @override
  void initState() {
    super.initState();
    _loadFullData();
    _checkStatus();
  }

  Future<void> _loadFullData() async {
    if (widget.item.characters.isNotEmpty) {
      setState(() {
        _fullItem = widget.item;
        _loading = false;
      });
      return;
    }
    try {
      final full = await AnimeExtraService().fetchFullMediaDetails(
        idMal: widget.item.malId,
        type: widget.item.mediaType,
      );
      if (mounted) {
        setState(() {
          _fullItem = full ?? widget.item;
          _loading = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _fullItem = widget.item;
          _loading = false;
        });
      }
    }
  }

  Future<void> _checkStatus() async {
    final animes = await StorageService().loadAnimes();
    final inLib = animes.any((a) =>
        a.idMal == widget.item.malId &&
        a.mediaType == widget.item.mediaType.toLowerCase());
    final watchlist = await WatchlistService().load();
    final inWL = watchlist.any((w) => w.malId == widget.item.malId);
    if (mounted) {
      setState(() {
        _inLibrary = inLib;
        _inWatchlist = inWL;
      });
    }
  }

  Future<void> _addToLibrary() async {
    if (_inLibrary || _addingToLibrary) return;
    HapticFeedback.mediumImpact();
    setState(() => _addingToLibrary = true);
    try {
      final item = _fullItem ?? widget.item;
      String? localImagePath;
      if (item.imageUrl != null && item.imageUrl!.isNotEmpty) {
        localImagePath = await _downloadImage(item.imageUrl!);
      }
      final newAnime = Anime(
        id: DateTime.now().microsecondsSinceEpoch.toString(),
        title: item.title,
        imageUrl: item.imageUrl,
        imagePath: localImagePath,
        summary: item.summary ?? '',
        genre: item.genres ?? '',
        format: item.format,
        episodes: item.isManga
            ? (item.chapters ?? item.volumes ?? 0)
            : (item.episodes ?? 0),
        globalRating: item.score,
        releaseYear: item.seasonYear,
        studios: item.studios,
        idMal: item.malId,
        mediaType: item.isManga ? 'manga' : 'anime',
        status: _translateStatus(item.status),
        characters: item.characters
            .map((c) => Map<String, dynamic>.from(c))
            .toList(),
      );
      final animes = await StorageService().loadAnimes();
      animes.add(newAnime);
      await StorageService().saveAnimes(animes);
      try {
        await MarkedAnimeService().unmarkAnime(item.malId);
      } catch (_) {}
      if (mounted) {
        setState(() {
          _inLibrary = true;
          _addingToLibrary = false;
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('✅ أضيف "${item.title}" إلى مكتبتك'),
            backgroundColor: Colors.green,
            duration: const Duration(seconds: 2),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() => _addingToLibrary = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('فشل: $e')),
        );
      }
    }
  }

  Future<void> _addToWatchlist() async {
    if (_inWatchlist || _addingToWatchlist) return;
    HapticFeedback.mediumImpact();
    setState(() => _addingToWatchlist = true);
    try {
      final item = _fullItem ?? widget.item;
      final wl = WatchlistService();
      final String? img = item.imageUrl != null
          ? await wl.downloadImage(item.imageUrl!)
          : null;
      final watchlistItem = WatchlistItemFactory.create(item, img);
      await wl.add(watchlistItem);
      if (mounted) {
        setState(() {
          _inWatchlist = true;
          _addingToWatchlist = false;
        });
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('✅ أضيف لقائمة المتابعة'),
            duration: Duration(seconds: 2),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() => _addingToWatchlist = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('فشل: $e')),
        );
      }
    }
  }

  Future<String?> _downloadImage(String url) async {
    try {
      final res = await http.get(Uri.parse(url));
      if (res.statusCode != 200) return null;
      final dir = await getApplicationDocumentsDirectory();
      final folder = Directory('${dir.path}/anime_images');
      if (!await folder.exists()) await folder.create(recursive: true);
      final path =
          '${folder.path}/${DateTime.now().microsecondsSinceEpoch}.jpg';
      await File(path).writeAsBytes(res.bodyBytes);
      return path;
    } catch (_) {
      return null;
    }
  }

  String _translateStatus(String? status) {
    switch (status) {
      case 'FINISHED': return 'مكتمل';
      case 'RELEASING': return 'يُعرض';
      case 'NOT_YET_RELEASED': return 'قادم';
      case 'CANCELLED': return 'ملغي';
      case 'HIATUS': return 'متوقف';
      default: return '';
    }
  }

  String _formatLabel(String? format) {
    switch (format) {
      case 'TV': return 'مسلسل';
      case 'TV_SHORT': return 'مسلسل قصير';
      case 'MOVIE': return 'فيلم';
      case 'OVA': return 'OVA';
      case 'ONA': return 'ONA';
      case 'SPECIAL': return 'خاص';
      case 'MANGA': return 'مانغا';
      case 'ONE_SHOT': return 'قصة قصيرة';
      case 'NOVEL': return 'رواية';
      default: return '';
    }
  }

  // 🆕 صورة الغلاف — يفحص imagePath أولاً (محلي) ثم imageUrl
  Widget _buildCoverImage(RecommendationItem item, Color mediaColor, bool isManga) {
    final hasLocalImage = item.imagePath != null &&
        item.imagePath!.isNotEmpty &&
        File(item.imagePath!).existsSync();

    if (hasLocalImage) {
      return Image.file(
        File(item.imagePath!),
        width: 180,
        height: 260,
        fit: BoxFit.cover,
        errorBuilder: (_, __, ___) => _coverPlaceholder(isManga),
      );
    }

    if (item.imageUrl != null && item.imageUrl!.isNotEmpty) {
      return CachedNetworkImage(
        imageUrl: item.imageUrl!,
        width: 180,
        height: 260,
        fit: BoxFit.cover,
        placeholder: (_, __) => Container(
          width: 180,
          height: 260,
          color: Colors.black26,
          child: const Center(
            child: SizedBox(
              width: 24,
              height: 24,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
          ),
        ),
        errorWidget: (_, __, ___) => _coverPlaceholder(isManga),
      );
    }

    return _coverPlaceholder(isManga);
  }

  Widget _coverPlaceholder(bool isManga) {
    return Container(
      width: 180,
      height: 260,
      color: Colors.black26,
      child: Icon(
        isManga ? Icons.menu_book : Icons.movie,
        size: 70,
        color: Colors.white24,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final item = _fullItem ?? widget.item;
    final c = primaryColorNotifier.value;
    final isManga = item.isManga;
    final mediaColor = isManga ? Colors.orange : Colors.cyan;
    final statusText = _translateStatus(item.status);
    final formatText = _formatLabel(item.format);

    return Scaffold(
      backgroundColor: background,
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : CustomScrollView(
              slivers: [
                SliverAppBar(
                  backgroundColor: background,
                  pinned: true,
                  expandedHeight: item.bannerUrl != null ? 220 : 0,
                  leading: IconButton(
                    icon: const Icon(Icons.arrow_back, color: Colors.white),
                    onPressed: () => Navigator.pop(context),
                  ),
                  title: Text(
                    isManga ? 'معاينة مانغا' : 'معاينة أنمي',
                    style: const TextStyle(
                        color: Colors.white, fontWeight: FontWeight.bold),
                  ),
                  actions: [
                    if (_inLibrary)
                      const Padding(
                        padding: EdgeInsets.all(12),
                        child:
                            Icon(Icons.check_circle, color: Colors.greenAccent),
                      ),
                    if (_inWatchlist)
                      const Padding(
                        padding: EdgeInsets.all(12),
                        child: Icon(Icons.bookmark, color: Colors.amber),
                      ),
                  ],
                  flexibleSpace: item.bannerUrl != null
                      ? FlexibleSpaceBar(
                          background: Stack(
                            fit: StackFit.expand,
                            children: [
                              CachedNetworkImage(
                                imageUrl: item.bannerUrl!,
                                fit: BoxFit.cover,
                                errorWidget: (_, __, ___) => Container(
                                  color: mediaColor.withOpacity(0.2),
                                ),
                              ),
                              Container(
                                decoration: BoxDecoration(
                                  gradient: LinearGradient(
                                    begin: Alignment.topCenter,
                                    end: Alignment.bottomCenter,
                                    colors: [
                                      Colors.black.withOpacity(0.3),
                                      Colors.transparent,
                                      background.withOpacity(0.9),
                                      background,
                                    ],
                                    stops: const [0.0, 0.3, 0.8, 1.0],
                                  ),
                                ),
                              ),
                            ],
                          ),
                        )
                      : null,
                ),
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Center(
                          child: Container(
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(20),
                              boxShadow: [
                                BoxShadow(
                                  color: mediaColor.withOpacity(0.5),
                                  blurRadius: 30,
                                  spreadRadius: 5,
                                ),
                                BoxShadow(
                                  color: Colors.black.withOpacity(0.5),
                                  blurRadius: 20,
                                  spreadRadius: 3,
                                  offset: const Offset(0, 8),
                                ),
                              ],
                            ),
                            child: Container(
                              padding: const EdgeInsets.all(3),
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(20),
                                gradient: LinearGradient(
                                    colors: [mediaColor, c, mediaColor]),
                              ),
                              child: Container(
                                padding: const EdgeInsets.all(2),
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(17),
                                  color: Colors.black,
                                ),
                                child: ClipRRect(
                                  borderRadius: BorderRadius.circular(15),
                                  // 🆕 يستخدم الدالة الجديدة
                                  child: _buildCoverImage(
                                      item, mediaColor, isManga),
                                ),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 20),
                        Center(
                          child: Text(
                            item.title,
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 24,
                              fontWeight: FontWeight.w900,
                              color: titleColorNotifier.value,
                              shadows: [
                                Shadow(
                                    color: mediaColor.withOpacity(0.5),
                                    blurRadius: 12),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(height: 12),
                        Center(
                          child: Wrap(
                            spacing: 8,
                            runSpacing: 6,
                            alignment: WrapAlignment.center,
                            children: [
                              _chip(isManga ? '📖 مانغا' : '🎬 أنمي', mediaColor),
                              if (statusText.isNotEmpty)
                                _chip('📌 $statusText', Colors.blueGrey),
                              if (item.seasonYear != null)
                                _chip('📅 ${item.seasonYear}',
                                    Colors.purpleAccent),
                            ],
                          ),
                        ),
                        const SizedBox(height: 20),
                        Container(
                          padding: const EdgeInsets.symmetric(vertical: 16),
                          decoration: BoxDecoration(
                            color: panel,
                            borderRadius: BorderRadius.circular(18),
                            border: Border.all(
                              color: mediaColor.withOpacity(0.3),
                              width: 1.5,
                            ),
                            boxShadow: [
                              BoxShadow(
                                color: mediaColor.withOpacity(0.2),
                                blurRadius: 15,
                                spreadRadius: 2,
                              ),
                            ],
                          ),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                            children: [
                              if (item.score != null)
                                _bigStat(Icons.star_rounded,
                                    item.score!.toStringAsFixed(1), 'التقييم',
                                    const Color(0xFFFFC857)),
                              if (item.format != null && formatText.isNotEmpty)
                                _bigStat(Icons.tv, formatText, 'الصيغة',
                                    Colors.purpleAccent),
                              if (isManga &&
                                  item.chapters != null &&
                                  item.chapters! > 0)
                                _bigStat(Icons.menu_book, '${item.chapters}',
                                    'فصل', Colors.pink),
                              if (!isManga &&
                                  item.episodes != null &&
                                  item.episodes! > 0)
                                _bigStat(Icons.play_circle_outline,
                                    '${item.episodes}', 'حلقة', Colors.pink),
                              if (isManga &&
                                  item.volumes != null &&
                                  item.volumes! > 0)
                                _bigStat(Icons.library_books,
                                    '${item.volumes}', 'مجلد',
                                    Colors.deepPurpleAccent),
                            ],
                          ),
                        ),
                        const SizedBox(height: 20),
                        if ((item.studios ?? '').isNotEmpty) ...[
                          Center(
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 16, vertical: 8),
                              decoration: BoxDecoration(
                                color: panel,
                                borderRadius: BorderRadius.circular(20),
                                border: Border.all(color: Colors.white12),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Icon(Icons.business,
                                      size: 16, color: Colors.white60),
                                  const SizedBox(width: 6),
                                  Text(
                                    item.studios!,
                                    style: const TextStyle(
                                      color: Colors.white70,
                                      fontSize: 13,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(height: 16),
                        ],
                        Row(
                          children: [
                            Expanded(
                              child: ElevatedButton.icon(
                                onPressed: _inLibrary || _addingToLibrary
                                    ? null
                                    : _addToLibrary,
                                style: ElevatedButton.styleFrom(
                                  backgroundColor:
                                      _inLibrary ? Colors.green : c,
                                  foregroundColor: Colors.white,
                                  padding: const EdgeInsets.symmetric(
                                      vertical: 14),
                                  elevation: _inLibrary ? 0 : 8,
                                  shadowColor: c.withOpacity(0.5),
                                ),
                                icon: _addingToLibrary
                                    ? const SizedBox(
                                        width: 16,
                                        height: 16,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2,
                                          color: Colors.white,
                                        ),
                                      )
                                    : Icon(_inLibrary
                                        ? Icons.check
                                        : Icons.library_add),
                                label: Text(
                                  _inLibrary
                                      ? 'في مكتبتك'
                                      : (_addingToLibrary
                                          ? 'جاري الإضافة...'
                                          : 'أضف إلى مكتبتي'),
                                  style: const TextStyle(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 14),
                                ),
                              ),
                            ),
                            if (widget.showAddToWatchlist) ...[
                              const SizedBox(width: 10),
                              Expanded(
                                child: OutlinedButton.icon(
                                  onPressed: _inWatchlist ||
                                          _addingToWatchlist
                                      ? null
                                      : _addToWatchlist,
                                  style: OutlinedButton.styleFrom(
                                    foregroundColor: _inWatchlist
                                        ? Colors.green
                                        : Colors.amber,
                                    side: BorderSide(
                                      color: _inWatchlist
                                          ? Colors.green
                                          : Colors.amber,
                                      width: 1.5,
                                    ),
                                    padding: const EdgeInsets.symmetric(
                                        vertical: 14),
                                  ),
                                  icon: _addingToWatchlist
                                      ? const SizedBox(
                                          width: 16,
                                          height: 16,
                                          child: CircularProgressIndicator(
                                            strokeWidth: 2,
                                            color: Colors.amber,
                                          ),
                                        )
                                      : Icon(_inWatchlist
                                          ? Icons.bookmark
                                          : Icons.bookmark_add_outlined),
                                  label: Text(
                                    _inWatchlist
                                        ? 'في المتابعة'
                                        : 'قائمة المتابعة',
                                    style: const TextStyle(
                                        fontWeight: FontWeight.bold,
                                        fontSize: 13),
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                        const SizedBox(height: 24),
                        if (item.characters.isNotEmpty) ...[
                          _sectionHeader(Icons.people, 'الشخصيات الرئيسية',
                              Colors.purpleAccent),
                          const SizedBox(height: 12),
                          SizedBox(
                            height: 115,
                            child: ListView.builder(
                              scrollDirection: Axis.horizontal,
                              itemCount: item.characters.length,
                              itemBuilder: (context, index) =>
                                  _buildCharacterCard(
                                      item.characters[index], mediaColor),
                            ),
                          ),
                          const SizedBox(height: 20),
                        ],
                        if (item.genres != null && item.genres!.isNotEmpty) ...[
                          _sectionHeader(Icons.category_outlined, 'التصنيفات',
                              Colors.orangeAccent),
                          const SizedBox(height: 12),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: item.genres!
                                .split('،')
                                .map((g) => g.trim())
                                .where((g) => g.isNotEmpty)
                                .map((g) => Container(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 12, vertical: 6),
                                      decoration: BoxDecoration(
                                        color: c.withOpacity(0.2),
                                        borderRadius:
                                            BorderRadius.circular(20),
                                        border: Border.all(
                                            color: c.withOpacity(0.4)),
                                      ),
                                      child: Text(
                                        g,
                                        style: const TextStyle(
                                          color: Colors.white,
                                          fontSize: 12,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ))
                                .toList(),
                          ),
                          const SizedBox(height: 20),
                        ],
                        if (item.summary != null &&
                            item.summary!.isNotEmpty) ...[
                          _sectionHeader(Icons.menu_book_outlined, 'ملخص القصة',
                              Colors.tealAccent),
                          const SizedBox(height: 12),
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.all(16),
                            decoration: BoxDecoration(
                              color: panel,
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(
                                color: Colors.tealAccent.withOpacity(0.3),
                                width: 1,
                              ),
                              boxShadow: [
                                BoxShadow(
                                  color:
                                      Colors.tealAccent.withOpacity(0.15),
                                  blurRadius: 15,
                                  spreadRadius: 2,
                                ),
                              ],
                            ),
                            child: Text(
                              item.summary!,
                              style: const TextStyle(
                                color: Colors.white70,
                                fontSize: 14,
                                height: 1.7,
                              ),
                            ),
                          ),
                          const SizedBox(height: 20),
                        ],
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: Colors.blueGrey.withOpacity(0.1),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                                color: Colors.blueGrey.withOpacity(0.3)),
                          ),
                          child: Row(
                            children: [
                              const Icon(Icons.info_outline,
                                  color: Colors.blueGrey, size: 18),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  'هذه الصفحة للمعاينة فقط ولا تُحتسب في مكتبتك حتى تضغط "أضف إلى مكتبتي".',
                                  style: TextStyle(
                                    color: Colors.blueGrey.shade200,
                                    fontSize: 11,
                                    height: 1.5,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 30),
                      ],
                    ),
                  ),
                ),
              ],
            ),
    );
  }

  Widget _chip(String label, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: color.withOpacity(0.15),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: color.withOpacity(0.5)),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: color,
          fontSize: 11,
          fontWeight: FontWeight.bold,
        ),
      ),
    );
  }

  Widget _bigStat(IconData icon, String value, String label, Color color) {
    return Column(
      children: [
        Icon(icon, color: color, size: 28),
        const SizedBox(height: 6),
        Text(
          value,
          style: TextStyle(
            color: color,
            fontSize: 18,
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

  Widget _sectionHeader(IconData icon, String title, Color color) {
    return Row(
      children: [
        Icon(icon, color: color, size: 20),
        const SizedBox(width: 8),
        Text(
          title,
          style: const TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.bold,
            color: Colors.white,
          ),
        ),
      ],
    );
  }

  Widget _buildCharacterCard(Map<String, dynamic> char, Color mediaColor) {
    final name = char['name']?.toString() ?? '';
    final imageUrl = char['imageUrl']?.toString() ?? '';
    final imagePath = char['imagePath']?.toString() ?? '';
    final hasLocal = imagePath.isNotEmpty && File(imagePath).existsSync();

    Widget imageWidget;
    if (hasLocal) {
      imageWidget = Image.file(
        File(imagePath),
        width: 80,
        height: 80,
        fit: BoxFit.cover,
        errorBuilder: (_, __, ___) => Container(
          color: Colors.white10,
          child: const Icon(Icons.person, color: Colors.white54, size: 30),
        ),
      );
    } else if (imageUrl.isNotEmpty) {
      imageWidget = CachedNetworkImage(
        imageUrl: imageUrl,
        width: 80,
        height: 80,
        fit: BoxFit.cover,
        placeholder: (_, __) => Container(
          color: Colors.white10,
          child: const Center(
            child: SizedBox(
              width: 20,
              height: 20,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
          ),
        ),
        errorWidget: (_, __, ___) => Container(
          color: Colors.white10,
          child: const Icon(Icons.person, color: Colors.white54, size: 30),
        ),
      );
    } else {
      imageWidget = Container(
        color: Colors.white10,
        child: const Icon(Icons.person, color: Colors.white54, size: 30),
      );
    }

    return Padding(
      padding: const EdgeInsets.only(left: 10),
      child: Column(
        children: [
          Container(
            width: 80,
            height: 80,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              boxShadow: [
                BoxShadow(
                  color: mediaColor.withOpacity(0.4),
                  blurRadius: 15,
                  spreadRadius: 2,
                ),
              ],
            ),
            child: ClipOval(child: imageWidget),
          ),
          const SizedBox(height: 6),
          SizedBox(
            width: 90,
            child: Text(
              name,
              textAlign: TextAlign.center,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: Colors.white70,
                fontSize: 11,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        ],
      ),
    );
  }
}