import 'dart:convert';
import 'dart:io';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../main.dart';
import '../models/anime_extra.dart';
import '../services/anime_extra_service.dart';
import '../services/watchlist_service.dart';
import '../widgets/live_countdown.dart';
import 'media_preview_screen.dart';

class WeeklyScheduleScreen extends StatefulWidget {
  const WeeklyScheduleScreen({super.key});

  @override
  State<WeeklyScheduleScreen> createState() => _WeeklyScheduleScreenState();
}

class _WeeklyScheduleScreenState extends State<WeeklyScheduleScreen> {
  static const String _cacheKey = 'weekly_schedule_cache';
  static const String _cacheTimeKey = 'weekly_schedule_cache_time';
  static const String _viewModeKey = 'weekly_schedule_view_mode';

  List<AiringItem> _items = [];
  bool _loading = true;
  bool _onlyMine = false;
  DateTime? _lastUpdate;
  bool _fromCache = false;
  Set<int> _watchlistMalIds = {};
  int _viewMode = 0; // 0=list, 1=grid2, 2=cinematic, 3=compact

  @override
  void initState() {
    super.initState();
    _loadViewMode();
    _init();
  }

  Future<void> _loadViewMode() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (mounted) {
        setState(() {
          _viewMode = prefs.getInt(_viewModeKey) ?? 0;
        });
      }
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
    setState(() => _viewMode = (_viewMode + 1) % 4);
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

  Future<void> _init() async {
    await _loadWatchlist();
    await _loadFromCache();
    _loadFromApi();
  }

  Future<void> _loadWatchlist() async {
    try {
      final wl = await WatchlistService().load();
      _watchlistMalIds =
          wl.map((w) => w.malId ?? 0).where((x) => x > 0).toSet();
    } catch (_) {}
  }

  Future<void> _loadFromCache() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final json = prefs.getString(_cacheKey);
      final time = prefs.getInt(_cacheTimeKey);
      if (json != null && json.isNotEmpty) {
        final list = jsonDecode(json) as List;
        final items = list
            .map((e) => AiringItem.fromMap(Map<String, dynamic>.from(e)))
            .toList();
        if (mounted) {
          setState(() {
            _items = items;
            _loading = false;
            _lastUpdate = time != null
                ? DateTime.fromMillisecondsSinceEpoch(time)
                : null;
            _fromCache = true;
          });
        }
      }
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _saveToCache(List<AiringItem> items) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
          _cacheKey, jsonEncode(items.map((e) => e.toMap()).toList()));
      await prefs.setInt(
          _cacheTimeKey, DateTime.now().millisecondsSinceEpoch);
    } catch (_) {}
  }

  Future<void> _loadFromApi({bool showLoading = false}) async {
    if (showLoading && mounted) setState(() => _loading = true);
    try {
      final items = await AnimeExtraService()
          .fetchWeeklySchedule(downloadImages: true);
      if (!mounted) return;
      if (items.isNotEmpty) {
        await _saveToCache(items);
        setState(() {
          _items = items;
          _loading = false;
          _lastUpdate = DateTime.now();
          _fromCache = false;
        });
      } else if (_items.isEmpty) {
        setState(() => _loading = false);
      }
    } catch (_) {
      if (mounted && _items.isEmpty) {
        setState(() => _loading = false);
      }
    }
  }

  Future<void> _refresh() async {
    HapticFeedback.lightImpact();
    await _loadFromApi(showLoading: false);
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
            content: Text('✅ تم تحديث الجدول'),
            duration: Duration(seconds: 1),
            backgroundColor: Colors.green),
      );
    }
  }

  List<AiringItem> get _displayItems {
    final now = DateTime.now();
    var list = _items
        .where((i) =>
            i.airingAt.isAfter(now.subtract(const Duration(hours: 12))))
        .toList();
    if (_onlyMine) {
      list =
          list.where((i) => _watchlistMalIds.contains(i.mediaId)).toList();
    }
    return list;
  }

  Map<String, List<AiringItem>> get _grouped {
    final g = <String, List<AiringItem>>{};
    for (final i in _displayItems) {
      g.putIfAbsent(i.dayLabel, () => []).add(i);
    }
    return g;
  }

  String _timeAgo(DateTime? d) {
    if (d == null) return 'لم يُحدَّث بعد';
    final diff = DateTime.now().difference(d);
    if (diff.inSeconds < 60) return 'الآن';
    if (diff.inMinutes < 60) return 'قبل ${diff.inMinutes} د';
    if (diff.inHours < 24) return 'قبل ${diff.inHours} س';
    return 'قبل ${diff.inDays} ي';
  }

  void _openPreview(AiringItem item) {
    HapticFeedback.selectionClick();
    final recItem = RecommendationItem(
      malId: item.mediaId,
      title: item.title,
      imageUrl: item.imageUrl,
      imagePath: item.imagePath,
      mediaType: 'ANIME',
    );
    Navigator.push(
      context,
      MaterialPageRoute(
          builder: (_) => MediaPreviewScreen(item: recItem)),
    );
  }

  Widget _buildImage(AiringItem item, {double size = 55, double? width, double? height}) {
    final hasLocalImage =
        item.imagePath != null && File(item.imagePath!).existsSync();

    if (hasLocalImage) {
      return Image.file(
        File(item.imagePath!),
        width: width ?? size,
        height: height ?? size,
        fit: BoxFit.cover,
        errorBuilder: (_, __, ___) => _placeholder(size, width, height),
      );
    }
    if (item.imageUrl != null) {
      return CachedNetworkImage(
        imageUrl: item.imageUrl!,
        width: width ?? size,
        height: height ?? size,
        fit: BoxFit.cover,
        errorWidget: (_, __, ___) => _placeholder(size, width, height),
      );
    }
    return _placeholder(size, width, height);
  }

  Widget _placeholder(double size, double? width, double? height) {
    return Container(
      width: width ?? size,
      height: height ?? size,
      color: Colors.black26,
      child: Icon(Icons.movie, color: primaryColorNotifier.value),
    );
  }

  String _time(DateTime d) =>
      '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    final c = primaryColorNotifier.value;
    final items = _displayItems;

    return Scaffold(
      backgroundColor: const Color(0xFF111318),
      appBar: AppBar(
        backgroundColor: c,
        foregroundColor: Colors.white,
        title: const Text('جدول الحلقات الأسبوعي'),
        centerTitle: true,
        actions: [
          IconButton(
            tooltip: 'العرض: ${_viewModeLabel()}',
            icon: Icon(_viewModeIcon()),
            onPressed: _cycleViewMode,
          ),
          IconButton(
            tooltip: _onlyMine ? 'إظهار الكل' : 'قائمة متابعتي فقط',
            icon: Icon(_onlyMine ? Icons.star : Icons.star_border),
            onPressed: () {
              HapticFeedback.selectionClick();
              setState(() => _onlyMine = !_onlyMine);
            },
          ),
          IconButton(
            tooltip: 'تحديث',
            icon: const Icon(Icons.refresh),
            onPressed: _refresh,
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : Column(
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(
                      horizontal: 14, vertical: 8),
                  color: const Color(0xFF1B1F28),
                  child: Row(
                    children: [
                      Icon(
                        _fromCache ? Icons.offline_pin : Icons.cloud_done,
                        size: 14,
                        color: _fromCache ? Colors.orange : Colors.green,
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          _fromCache
                              ? 'عرض محلي • آخر تحديث: ${_timeAgo(_lastUpdate)}'
                              : 'آخر تحديث: ${_timeAgo(_lastUpdate)}',
                          style: TextStyle(
                            fontSize: 11,
                            color: _fromCache ? Colors.orange : Colors.green,
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      Text('${items.length} حلقة',
                          style: const TextStyle(
                              fontSize: 11, color: Colors.white54)),
                    ],
                  ),
                ),
                Expanded(
                  child: items.isEmpty
                      ? Center(
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              const Icon(Icons.event_busy,
                                  size: 70, color: Colors.white24),
                              const SizedBox(height: 16),
                              Text(
                                _onlyMine
                                    ? 'لا توجد حلقات لقائمة متابعتك'
                                    : 'لا توجد حلقات هذا الأسبوع',
                                style: const TextStyle(
                                    fontSize: 16, color: Colors.white70),
                              ),
                              const SizedBox(height: 12),
                              if (_items.isEmpty)
                                TextButton.icon(
                                  onPressed: _refresh,
                                  icon: const Icon(Icons.refresh),
                                  label: const Text('جلب من الإنترنت'),
                                ),
                            ],
                          ),
                        )
                      : RefreshIndicator(
                          onRefresh: _refresh,
                          child: _buildContent(c),
                        ),
                ),
              ],
            ),
    );
  }

  Widget _buildContent(Color c) {
    switch (_viewMode) {
      case 1: return _buildGrid2View(c);
      case 2: return _buildCinematicView(c);
      case 3: return _buildCompactView(c);
      default: return _buildListView(c);
    }
  }

  // ══ List View ══
  Widget _buildListView(Color c) {
    return ListView(
      padding: const EdgeInsets.all(14),
      children: _grouped.entries.map((e) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _dayHeader(e.key, e.value.length, c),
            ...e.value.map((i) => _listCard(i, c)),
          ],
        );
      }).toList(),
    );
  }

  Widget _dayHeader(String day, int count, Color c) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(children: [
        Container(width: 4, height: 20, color: c),
        const SizedBox(width: 8),
        Text(day,
            style: const TextStyle(
                fontSize: 16, fontWeight: FontWeight.bold)),
        const SizedBox(width: 6),
        Text('($count)',
            style: const TextStyle(fontSize: 12, color: Colors.white54)),
      ]),
    );
  }

  Widget _listCard(AiringItem item, Color c) {
    final isToday = item.isToday;
    return GestureDetector(
      onTap: () => _openPreview(item),
      child: Container(
        margin: const EdgeInsets.only(bottom: 8),
        decoration: BoxDecoration(
          color: const Color(0xFF1B1F28),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
              color: isToday ? c.withOpacity(0.5) : Colors.white10,
              width: isToday ? 2 : 1),
        ),
        padding: const EdgeInsets.all(10),
        child: Row(children: [
          ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: _buildImage(item)),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(item.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                        fontWeight: FontWeight.bold, fontSize: 13)),
                const SizedBox(height: 4),
                Row(children: [
                  const Icon(Icons.play_circle,
                      size: 12, color: Colors.cyan),
                  const SizedBox(width: 3),
                  Text('الحلقة ${item.episode}',
                      style: const TextStyle(
                          fontSize: 11, color: Colors.cyan)),
                  const SizedBox(width: 8),
                  Text(_time(item.airingAt),
                      style: const TextStyle(
                          fontSize: 11, color: Colors.white54)),
                ]),
              ],
            ),
          ),
          if (isToday)
            LiveCountdown(
                targetDate: item.airingAt, compact: true, color: c),
          const SizedBox(width: 4),
          const Icon(Icons.arrow_back_ios_new,
              size: 12, color: Colors.white38),
        ]),
      ),
    );
  }

  // ══ Grid 2×2 View ══
  Widget _buildGrid2View(Color c) {
    return GridView.builder(
      padding: const EdgeInsets.all(14),
      itemCount: _displayItems.length,
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 2,
        crossAxisSpacing: 10,
        mainAxisSpacing: 10,
        childAspectRatio: 0.65,
      ),
      itemBuilder: (_, i) => _gridCard(_displayItems[i], c),
    );
  }

  Widget _gridCard(AiringItem item, Color c) {
    final isToday = item.isToday;
    return GestureDetector(
      onTap: () => _openPreview(item),
      child: Container(
        decoration: BoxDecoration(
          color: const Color(0xFF1B1F28),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
              color: isToday ? c.withOpacity(0.5) : Colors.white10,
              width: isToday ? 2 : 1),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: Stack(fit: StackFit.expand, children: [
                ClipRRect(
                  borderRadius:
                      const BorderRadius.vertical(top: Radius.circular(13)),
                  child: _buildImage(item,
                      width: double.infinity, height: double.infinity),
                ),
                if (isToday)
                  Positioned(
                    top: 6, right: 6,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(
                          color: Colors.black87,
                          borderRadius: BorderRadius.circular(6)),
                      child: Text('اليوم',
                          style: TextStyle(
                              color: c,
                              fontSize: 9,
                              fontWeight: FontWeight.bold)),
                    ),
                  ),
              ]),
            ),
            Padding(
              padding: const EdgeInsets.all(8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(item.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          fontSize: 11, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 4),
                  Row(children: [
                    const Icon(Icons.play_circle,
                        size: 10, color: Colors.cyan),
                    const SizedBox(width: 3),
                    Text('${item.episode}',
                        style: const TextStyle(
                            fontSize: 10, color: Colors.cyan)),
                    const SizedBox(width: 6),
                    Text(_time(item.airingAt),
                        style: const TextStyle(
                            fontSize: 10, color: Colors.white54)),
                  ]),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ══ Cinematic View ══
  Widget _buildCinematicView(Color c) {
    return ListView.builder(
      padding: const EdgeInsets.all(14),
      itemCount: _displayItems.length,
      itemBuilder: (_, i) => _cinematicCard(_displayItems[i], c),
    );
  }

  Widget _cinematicCard(AiringItem item, Color c) {
    final isToday = item.isToday;
    return GestureDetector(
      onTap: () => _openPreview(item),
      child: Container(
        height: 200,
        margin: const EdgeInsets.only(bottom: 12),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(18),
          boxShadow: [
            BoxShadow(
                color: (isToday ? c : Colors.black).withOpacity(0.5),
                blurRadius: 15,
                spreadRadius: 2),
          ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(18),
          child: Stack(fit: StackFit.expand, children: [
            _buildImage(item,
                width: double.infinity, height: double.infinity),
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
                    stops: [0.3, 0.7, 1.0]),
              ),
            ),
            if (isToday)
              Positioned(
                top: 10, right: 10,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                      horizontal: 10, vertical: 5),
                  decoration: BoxDecoration(
                      color: Colors.black87,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: c)),
                  child: Text('اليوم',
                      style: TextStyle(
                          color: c,
                          fontSize: 10,
                          fontWeight: FontWeight.bold)),
                ),
              ),
            Positioned(
              left: 14, right: 14, bottom: 14,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(item.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                          color: Colors.white,
                          shadows: [
                            Shadow(color: Colors.black87, blurRadius: 10)
                          ])),
                  const SizedBox(height: 6),
                  Row(children: [
                    const Icon(Icons.play_circle,
                        size: 13, color: Colors.cyan),
                    const SizedBox(width: 4),
                    Text('الحلقة ${item.episode}',
                        style: const TextStyle(
                            fontSize: 12,
                            color: Colors.cyan,
                            fontWeight: FontWeight.bold)),
                    const SizedBox(width: 10),
                    Text(_time(item.airingAt),
                        style: const TextStyle(
                            fontSize: 12, color: Colors.white70)),
                    const Spacer(),
                    if (isToday)
                      LiveCountdown(
                          targetDate: item.airingAt,
                          compact: true,
                          color: c),
                  ]),
                ],
              ),
            ),
          ]),
        ),
      ),
    );
  }

  // ══ Compact View ══
  Widget _buildCompactView(Color c) {
    return ListView.builder(
      padding: const EdgeInsets.all(10),
      itemCount: _displayItems.length,
      itemBuilder: (_, i) => _compactCard(_displayItems[i], c),
    );
  }

  Widget _compactCard(AiringItem item, Color c) {
    final isToday = item.isToday;
    return GestureDetector(
      onTap: () => _openPreview(item),
      child: Container(
        margin: const EdgeInsets.only(bottom: 6),
        decoration: BoxDecoration(
          color: const Color(0xFF1B1F28),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
              color: isToday ? c.withOpacity(0.5) : Colors.white10,
              width: isToday ? 2 : 1),
        ),
        padding: const EdgeInsets.all(6),
        child: Row(children: [
          ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: _buildImage(item, size: 44)),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(item.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                        fontSize: 12, fontWeight: FontWeight.bold)),
                const SizedBox(height: 2),
                Row(children: [
                  const Icon(Icons.play_circle,
                      size: 10, color: Colors.cyan),
                  const SizedBox(width: 3),
                  Text('${item.episode}',
                      style: const TextStyle(
                          fontSize: 10, color: Colors.cyan)),
                  const SizedBox(width: 6),
                  Text(_time(item.airingAt),
                      style: const TextStyle(
                          fontSize: 10, color: Colors.white54)),
                ]),
              ],
            ),
          ),
          if (isToday)
            LiveCountdown(
                targetDate: item.airingAt, compact: true, color: c),
        ]),
      ),
    );
  }
}