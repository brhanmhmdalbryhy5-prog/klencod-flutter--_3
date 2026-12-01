import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../main.dart';
import '../models/anime_extra.dart';
import '../models/watchlist_item.dart';
import '../services/anime_extra_service.dart';
import '../services/watchlist_service.dart';
import '../widgets/live_countdown.dart';

class WeeklyScheduleScreen extends StatefulWidget {
  const WeeklyScheduleScreen({super.key});

  @override
  State<WeeklyScheduleScreen> createState() => _WeeklyScheduleScreenState();
}

class _WeeklyScheduleScreenState extends State<WeeklyScheduleScreen> {
  List<AiringItem> _items = [];
  bool _loading = true;
  bool _onlyMine = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    Set<int>? only;
    if (_onlyMine) {
      final wl = await WatchlistService().load();
      only = wl.map((w) => w.malId ?? 0).where((x) => x > 0).toSet();
    }
    final items = await AnimeExtraService().fetchWeeklySchedule(onlyMalIds: only);
    if (!mounted) return;
    setState(() { _items = items; _loading = false; });
  }

  Map<String, List<AiringItem>> get _grouped {
    final g = <String, List<AiringItem>>{};
    for (final i in _items) {
      g.putIfAbsent(i.dayLabel, () => []).add(i);
    }
    return g;
  }

  @override
  Widget build(BuildContext context) {
    final c = primaryColorNotifier.value;
    return Scaffold(
      backgroundColor: const Color(0xFF111318),
      appBar: AppBar(
        backgroundColor: c,
        foregroundColor: Colors.white,
        title: const Text('جدول الحلقات الأسبوعي'),
        centerTitle: true,
        actions: [
          IconButton(
            tooltip: _onlyMine ? 'إظهار الكل' : 'قائمة متابعتي فقط',
            icon: Icon(_onlyMine ? Icons.star : Icons.star_border),
            onPressed: () { setState(() => _onlyMine = !_onlyMine); _load(); },
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _items.isEmpty
              ? Center(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(Icons.event_busy, size: 70, color: Colors.white24),
                      const SizedBox(height: 16),
                      Text(_onlyMine ? 'لا توجد حلقات لقائمة متابعتك' : 'لا توجد حلقات هذا الأسبوع', style: const TextStyle(fontSize: 16, color: Colors.white70)),
                    ],
                  ),
                )
              : RefreshIndicator(
                  onRefresh: _load,
                  child: ListView(
                    padding: const EdgeInsets.all(14),
                    children: _grouped.entries.map((e) {
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 10),
                            child: Row(children: [
                              Container(width: 4, height: 20, color: c),
                              const SizedBox(width: 8),
                              Text(e.key, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                              const SizedBox(width: 6),
                              Text('(${e.value.length})', style: const TextStyle(fontSize: 12, color: Colors.white54)),
                            ]),
                          ),
                          ...e.value.map((i) => _card(i, c)),
                        ],
                      );
                    }).toList(),
                  ),
                ),
    );
  }

  Widget _card(AiringItem item, Color c) {
    final isToday = item.isToday;
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        color: const Color(0xFF1B1F28),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: isToday ? c.withOpacity(0.5) : Colors.white10, width: isToday ? 2 : 1),
      ),
      padding: const EdgeInsets.all(10),
      child: Row(children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: item.imageUrl != null
              ? CachedNetworkImage(imageUrl: item.imageUrl!, width: 55, height: 55, fit: BoxFit.cover)
              : Container(width: 55, height: 55, color: Colors.black26, child: Icon(Icons.movie, color: c)),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(item.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
              const SizedBox(height: 4),
              Row(children: [
                const Icon(Icons.play_circle, size: 12, color: Colors.cyan),
                const SizedBox(width: 3),
                Text('الحلقة ${item.episode}', style: const TextStyle(fontSize: 11, color: Colors.cyan)),
                const SizedBox(width: 8),
                Text(_time(item.airingAt), style: const TextStyle(fontSize: 11, color: Colors.white54)),
              ]),
            ],
          ),
        ),
        if (isToday) LiveCountdown(targetDate: item.airingAt, compact: true, color: c),
      ]),
    );
  }

  String _time(DateTime d) => '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
}