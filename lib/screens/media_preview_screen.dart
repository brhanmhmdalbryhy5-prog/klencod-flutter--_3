import 'dart:io';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import '../main.dart';
import '../models/anime.dart';
import '../models/anime_extra.dart';
import '../models/watchlist_item.dart';
import '../services/anime_extra_service.dart';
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
    // إذا كانت البيانات كاملة أصلاً، لا نحتاج جلب
    if (widget.item.summary != null &&
        widget.item.summary!.isNotEmpty) {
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
    final inWL =
        watchlist.any((w) => w.malId == widget.item.malId);

    if (mounted) {
      setState(() {
        _inLibrary = inLib;
        _inWatchlist = inWL;
      });
    }
  }

  Future<void> _addToLibrary() async {
    if (_inLibrary || _addingToLibrary) return;
    setState(() => _addingToLibrary = true);

    try {
      final item = _fullItem ?? widget.item;

      String? localImagePath;
      if (item.imageUrl != null &&
          item.imageUrl!.isNotEmpty) {
        localImagePath = await _downloadImage(item.imageUrl!);
      }

      final newAnime = Anime(
        id: DateTime.now()
            .microsecondsSinceEpoch
            .toString(),
        title: item.title,
        imageUrl: item.imageUrl,
        imagePath: localImagePath,
        summary: item.summary ?? '',
        genre: item.genres ?? '',
        format: item.format,
        // 🆕 للمانغا: نخزن الفصول في حقل episodes (سنعيد التسمية للعرض)
        episodes: item.isManga
            ? (item.chapters ?? item.volumes ?? 0)
            : (item.episodes ?? 0),
        globalRating: item.score,
        releaseYear: item.seasonYear,
        studios: item.studios,
        idMal: item.malId,
        mediaType: item.isManga ? 'manga' : 'anime',
        status: _translateStatus(item.status),
      );

      final animes = await StorageService().loadAnimes();
      animes.add(newAnime);
      await StorageService().saveAnimes(animes);

      if (mounted) {
        setState(() {
          _inLibrary = true;
          _addingToLibrary = false;
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('✅ أضيف "${item.title}" إلى مكتبتك'),
            backgroundColor: Colors.green,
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
    setState(() => _addingToWatchlist = true);

    try {
      final item = _fullItem ?? widget.item;
      final wl = WatchlistService();

      final String? img = item.imageUrl != null
          ? await wl.downloadImage(item.imageUrl!)
          : null;

      final watchlistItem =
          WatchlistItemFactory.create(item, img);
      await wl.add(watchlistItem);

      if (mounted) {
        setState(() {
          _inWatchlist = true;
          _addingToWatchlist = false;
        });
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('✅ أضيف لقائمة المتابعة'),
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
      if (!await folder.exists()) {
        await folder.create(recursive: true);
      }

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
      case 'FINISHED':
        return 'مكتمل';
      case 'RELEASING':
        return 'يُعرض';
      case 'NOT_YET_RELEASED':
        return 'قادم';
      case 'CANCELLED':
        return 'ملغي';
      case 'HIATUS':
        return 'متوقف';
      default:
        return '';
    }
  }

  @override
  Widget build(BuildContext context) {
    final item = _fullItem ?? widget.item;
    final c = primaryColorNotifier.value;
    final isManga = item.isManga;
    final mediaColor =
        isManga ? Colors.orange : Colors.cyan;

    return Scaffold(
      backgroundColor: const Color(0xFF111318),
      appBar: AppBar(
        backgroundColor: const Color(0xFF111318),
        foregroundColor: Colors.white,
        title: Text(
          isManga ? 'معاينة مانغا' : 'معاينة أنمي',
        ),
        actions: [
          if (_inLibrary)
            const Padding(
              padding: EdgeInsets.all(12),
              child: Icon(
                Icons.check_circle,
                color: Colors.greenAccent,
              ),
            ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Center(
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(16),
                      child: item.imageUrl != null
                          ? CachedNetworkImage(
                              imageUrl: item.imageUrl!,
                              width: 200,
                              height: 300,
                              fit: BoxFit.cover,
                            )
                          : Container(
                              width: 200,
                              height: 300,
                              color: Colors.black26,
                              child: Icon(
                                isManga
                                    ? Icons.menu_book
                                    : Icons.movie,
                                size: 60,
                                color: Colors.white24,
                              ),
                            ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    item.title,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    alignment: WrapAlignment.center,
                    children: [
                      _chip(
                        isManga ? '📖 مانغا' : '🎬 أنمي',
                        mediaColor,
                      ),
                      if (item.score != null)
                        _chip(
                          '⭐ ${item.score!.toStringAsFixed(1)}',
                          Colors.amber,
                        ),
                      if (item.seasonYear != null)
                        _chip(
                          '📅 ${item.seasonYear}',
                          Colors.blueGrey,
                        ),
                      if (item.format != null)
                        _chip(
                          '📺 ${item.format}',
                          Colors.purpleAccent,
                        ),
                      if (isManga &&
                          item.chapters != null &&
                          item.chapters! > 0)
                        _chip(
                          '📑 ${item.chapters} فصل',
                          Colors.pink,
                        ),
                      if (!isManga &&
                          item.episodes != null &&
                          item.episodes! > 0)
                        _chip(
                          '📺 ${item.episodes} حلقة',
                          Colors.pink,
                        ),
                      if (item.studios != null &&
                          item.studios!.isNotEmpty)
                        _chip(
                          '🏢 ${item.studios}',
                          Colors.teal,
                        ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      Expanded(
                        child: ElevatedButton.icon(
                          onPressed:
                              _inLibrary || _addingToLibrary
                                  ? null
                                  : _addToLibrary,
                          style: ElevatedButton.styleFrom(
                            backgroundColor: _inLibrary
                                ? Colors.green
                                : c,
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(
                                vertical: 14),
                          ),
                          icon: _addingToLibrary
                              ? const SizedBox(
                                  width: 16,
                                  height: 16,
                                  child:
                                      CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: Colors.white,
                                  ),
                                )
                              : Icon(
                                  _inLibrary
                                      ? Icons.check
                                      : Icons.library_add,
                                ),
                          label: Text(
                            _inLibrary
                                ? 'في مكتبتك'
                                : (_addingToLibrary
                                    ? 'جاري الإضافة...'
                                    : 'أضف إلى مكتبتي'),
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
                              foregroundColor: Colors.amber,
                              side: BorderSide(
                                color: _inWatchlist
                                    ? Colors.green
                                    : Colors.amber,
                              ),
                              padding: const EdgeInsets.symmetric(
                                  vertical: 14),
                            ),
                            icon: _addingToWatchlist
                                ? const SizedBox(
                                    width: 16,
                                    height: 16,
                                    child:
                                        CircularProgressIndicator(
                                      strokeWidth: 2,
                                      color: Colors.amber,
                                    ),
                                  )
                                : Icon(
                                    _inWatchlist
                                        ? Icons.bookmark
                                        : Icons
                                            .bookmark_add_outlined,
                                  ),
                            label: Text(
                              _inWatchlist
                                  ? 'في المتابعة'
                                  : 'قائمة المتابعة',
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 20),
                  if (item.genres != null &&
                      item.genres!.isNotEmpty) ...[
                    const Text(
                      'التصنيفات',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: item.genres!
                          .split('،')
                          .map((g) => g.trim())
                          .where((g) => g.isNotEmpty)
                          .map((g) => Container(
                                padding:
                                    const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 4,
                                ),
                                decoration: BoxDecoration(
                                  color: c.withOpacity(0.2),
                                  borderRadius:
                                      BorderRadius.circular(20),
                                  border: Border.all(
                                    color: c.withOpacity(0.4),
                                  ),
                                ),
                                child: Text(
                                  g,
                                  style: const TextStyle(
                                      fontSize: 11),
                                ),
                              ))
                          .toList(),
                    ),
                    const SizedBox(height: 16),
                  ],
                  if (item.summary != null &&
                      item.summary!.isNotEmpty) ...[
                    const Text(
                      'ملخص القصة',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: const Color(0xFF1B1F28),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Text(
                        item.summary!,
                        style: const TextStyle(
                          color: Colors.white70,
                          fontSize: 13,
                          height: 1.6,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
    );
  }

  Widget _chip(String label, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: 10,
        vertical: 5,
      ),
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
}