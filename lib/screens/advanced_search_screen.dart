
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../main.dart';
import '../models/anime_extra.dart';
import '../models/watchlist_item.dart';
import '../services/anime_extra_service.dart';
import '../services/watchlist_service.dart';

class AdvancedSearchScreen extends StatefulWidget {
  const AdvancedSearchScreen({super.key});

  @override
  State<AdvancedSearchScreen> createState() => _AdvancedSearchScreenState();
}

class _AdvancedSearchScreenState extends State<AdvancedSearchScreen> {
  final _service = AnimeExtraService();
  final Set<String> _genres = {};

  String? _format;
  String? _status;
  int? _year;
  double? _minScore;
  String _sortBy = 'POPULARITY_DESC';

  List<RecommendationItem> _results = [];
  bool _loading = false;
  bool _hasSearched = false;

  static const _allGenres = [
    'Action',
    'Adventure',
    'Comedy',
    'Drama',
    'Fantasy',
    'Horror',
    'Mahou Shoujo',
    'Mecha',
    'Music',
    'Mystery',
    'Psychological',
    'Romance',
    'Sci-Fi',
    'Slice of Life',
    'Sports',
    'Supernatural',
    'Thriller',
    'Ecchi',
    'School',
  ];

  static const _genreLabels = {
    'Action': 'أكشن',
    'Adventure': 'مغامرة',
    'Comedy': 'كوميدي',
    'Drama': 'دراما',
    'Fantasy': 'فانتازيا',
    'Horror': 'رعب',
    'Mahou Shoujo': 'فتيات سحر',
    'Mecha': 'ميكا',
    'Music': 'موسيقي',
    'Mystery': 'غموض',
    'Psychological': 'نفسي',
    'Romance': 'رومانسي',
    'Sci-Fi': 'خيال علمي',
    'Slice of Life': 'شريحة حياة',
    'Sports': 'رياضة',
    'Supernatural': 'قوى خارقة',
    'Thriller': 'إثارة',
    'Ecchi': 'إيتشي',
    'School': 'مدرسي',
  };

  Future<void> _search() async {
    setState(() {
      _loading = true;
      _hasSearched = true;
    });

    final f = SearchFilters(
      genres: _genres,
      format: _format,
      status: _status,
      seasonYear: _year,
      minScore: _minScore,
      sortBy: _sortBy,
    );

    final res = await _service.advancedSearch(f);

    if (!mounted) return;

    setState(() {
      _results = res;
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = primaryColorNotifier.value;

    return Scaffold(
      backgroundColor: const Color(0xFF111318),
      appBar: AppBar(
        backgroundColor: c,
        foregroundColor: Colors.white,
        title: const Text('محرك البحث المتقدم'),
        centerTitle: true,
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            onPressed: () {
              setState(() {
                _genres.clear();
                _format = null;
                _status = null;
                _year = null;
                _minScore = null;
                _results = [];
                _hasSearched = false;
              });
            },
          ),
        ],
      ),
      body: Column(
        children: [
          Container(
            padding: const EdgeInsets.all(12),
            color: const Color(0xFF1B1F28),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'التصنيفات',
                  style: TextStyle(
                    fontSize: 12,
                    color: c,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: _allGenres.map((g) {
                    final sel = _genres.contains(g);

                    return FilterChip(
                      label: Text(
                        _genreLabels[g] ?? g,
                        style: const TextStyle(fontSize: 11),
                      ),
                      selected: sel,
                      selectedColor: c,
                      backgroundColor: const Color(0xFF111318),
                      side: BorderSide(
                        color: sel ? c : Colors.white24,
                      ),
                      onSelected: (v) {
                        setState(() {
                          if (v) {
                            _genres.add(g);
                          } else {
                            _genres.remove(g);
                          }
                        });
                      },
                    );
                  }).toList(),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: _dropdown<String>(
                        'الصيغة',
                        _format,
                        ['TV', 'MOVIE', 'OVA', 'ONA', 'SPECIAL'],
                        (v) => setState(() => _format = v),
                        label: _fmtLabel,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: _dropdown<String>(
                        'الحالة',
                        _status,
                        [
                          'FINISHED',
                          'RELEASING',
                          'NOT_YET_RELEASED',
                        ],
                        (v) => setState(() => _status = v),
                        label: _statusLabel,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    Expanded(
                      child: _dropdown<String>(
                        'الترتيب',
                        _sortBy,
                        [
                          'POPULARITY_DESC',
                          'SCORE_DESC',
                          'START_DATE_DESC',
                          'TITLE_ROMAJI',
                        ],
                        (v) {
                          if (v != null) {
                            setState(() => _sortBy = v);
                          }
                        },
                        label: _sortLabel,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: _dropdown<double>(
                        'أدنى تقييم',
                        _minScore,
                        [5.0, 6.0, 7.0, 8.0, 9.0],
                        (v) => setState(() => _minScore = v),
                        label: (x) =>
                            x == null ? 'بدون' : x.toStringAsFixed(1),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: _loading ? null : _search,
                    style: FilledButton.styleFrom(
                      backgroundColor: c,
                      padding: const EdgeInsets.symmetric(vertical: 12),
                    ),
                    icon: _loading
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : const Icon(Icons.search),
                    label: const Text('بحث'),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: !_hasSearched
                ? Center(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          Icons.tune,
                          size: 70,
                          color: Colors.white24,
                        ),
                        const SizedBox(height: 16),
                        const Text(
                          'اختر التصنيفات والإعدادات ثم اضغط بحث',
                          style: TextStyle(color: Colors.white54),
                        ),
                      ],
                    ),
                  )
                : _loading
                    ? const Center(
                        child: CircularProgressIndicator(),
                      )
                    : _results.isEmpty
                        ? const Center(
                            child: Text(
                              'لا توجد نتائج',
                              style: TextStyle(color: Colors.white70),
                            ),
                          )
                        : ListView.builder(
                            padding: const EdgeInsets.all(12),
                            itemCount: _results.length,
                            itemBuilder: (_, i) =>
                                _resultCard(_results[i], c),
                          ),
          ),
        ],
      ),
    );
  }

  Widget _dropdown<T>(
    String title,
    T? value,
    List<T> options,
    ValueChanged<T?> onChange, {
    required String Function(T?) label,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: BoxDecoration(
        color: const Color(0xFF111318),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: Colors.white10),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<T?>(
          value: value,
          isExpanded: true,
          dropdownColor: const Color(0xFF1B1F28),
          hint: Text(
            title,
            style: const TextStyle(
              fontSize: 11,
              color: Colors.white54,
            ),
          ),
          style: const TextStyle(
            fontSize: 11,
            color: Colors.white,
          ),
          items: [
            null,
            ...options,
          ].map((o) {
            return DropdownMenuItem<T?>(
              value: o,
              child: Text(
                label(o),
                style: const TextStyle(fontSize: 11),
              ),
            );
          }).toList(),
          onChanged: onChange,
        ),
      ),
    );
  }

  Widget _resultCard(RecommendationItem item, Color c) {
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: const Color(0xFF1B1F28),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: Colors.white10),
      ),
      child: Row(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: item.imageUrl != null
                ? CachedNetworkImage(
                    imageUrl: item.imageUrl!,
                    width: 50,
                    height: 70,
                    fit: BoxFit.cover,
                  )
                : Container(
                    width: 50,
                    height: 70,
                    color: Colors.black26,
                  ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  item.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 13,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  '${item.format ?? ""}${item.episodes != null && item.episodes! > 0 ? " • ${item.episodes} حلقة" : ""}',
                  style: const TextStyle(
                    fontSize: 10,
                    color: Colors.white54,
                  ),
                ),
                if (item.score != null)
                  Text(
                    '⭐ ${item.score!.toStringAsFixed(1)}',
                    style: const TextStyle(
                      fontSize: 11,
                      color: Color(0xFFFFC857),
                    ),
                  ),
              ],
            ),
          ),
          IconButton(
            icon: Icon(Icons.bookmark_add, color: c),
            onPressed: () async {
              final wl = WatchlistService();

              final exists = (await wl.load()).any(
                (w) => w.malId == item.malId,
              );

              if (exists) {
                if (mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('هذا الأنمي موجود بالفعل في قائمة المتابعة'),
                    ),
                  );
                }
                return;
              }

              final String? img = item.imageUrl != null
                  ? await wl.downloadImage(item.imageUrl!)
                  : null;

              final watchlistItem = WatchlistItemFactory.create(item, img);

              await wl.add(watchlistItem);

              if (mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content: Text('✅ أضيف لقائمة المتابعة'),
                  ),
                );
              }
            },
          ),
        ],
      ),
    );
  }

  String _fmtLabel(String? v) => v == null
      ? 'الكل'
      : {
            'TV': 'مسلسل',
            'MOVIE': 'فيلم',
            'OVA': 'OVA',
            'ONA': 'ONA',
            'SPECIAL': 'خاص',
          }[v] ??
          v;

  String _statusLabel(String? v) => v == null
      ? 'الكل'
      : {
            'FINISHED': 'منتهي',
            'RELEASING': 'يُعرض',
            'NOT_YET_RELEASED': 'قادم',
          }[v] ??
          v;

  String _sortLabel(String? v) => v == null
      ? 'الشعبية'
      : {
            'POPULARITY_DESC': 'الشعبية',
            'SCORE_DESC': 'التقييم',
            'START_DATE_DESC': 'الأحدث',
            'TITLE_ROMAJI': 'الأبجدي',
          }[v] ??
          v;
}
