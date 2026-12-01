import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../main.dart';
import '../models/anime.dart';
import '../models/watchlist_item.dart';
import '../services/storage_service.dart';
import '../services/translation_service.dart';
import '../services/watchlist_service.dart';

class WatchlistItemScreen extends StatefulWidget {
  final WatchlistItem? item;
  const WatchlistItemScreen({super.key, this.item});

  @override
  State<WatchlistItemScreen> createState() => _WatchlistItemScreenState();
}

class _WatchlistItemScreenState extends State<WatchlistItemScreen> {
  final WatchlistService _service = WatchlistService();
  final StorageService _storage = StorageService();

  late bool _isNew;
  late WatchlistItem _item;

  // حقول الإدخال
  final TextEditingController _titleController = TextEditingController();
  final TextEditingController _arabicTitleController =
      TextEditingController();
  final TextEditingController _notesController = TextEditingController();
  final TextEditingController _youtubeController = TextEditingController();
  final TextEditingController _searchController = TextEditingController();

  int _priority = 1;
  String _status = 'planned';
  List<String> _customTags = [];
  String? _imagePath;
  String? _imageUrl;
  String? _bannerPath;
  String? _bannerUrl;
  String? _youtubeThumbPath;
  String? _youtubeUrl;
  int? _malId;
  String? _format;
  int? _episodes;
  String? _genres;
  String? _studios;
  String? _synopsis;
  String? _arabicSynopsis;
  double? _score;
  DateTime? _releaseDate;

  bool _searching = false;
  bool _translating = false;
  List<Map<String, dynamic>> _searchResults = [];

  @override
  void initState() {
    super.initState();
    _isNew = widget.item == null;
    if (_isNew) {
      _item = WatchlistItem(
        id: DateTime.now().microsecondsSinceEpoch.toString(),
        title: '',
        addedAt: DateTime.now(),
      );
    } else {
      _item = widget.item!;
      _titleController.text = _item.title;
      _arabicTitleController.text = _item.arabicTitle ?? '';
      _notesController.text = _item.notes ?? '';
      _youtubeController.text = _item.youtubeUrl ?? '';
      _priority = _item.priority;
      _status = _item.status;
      _customTags = List.from(_item.customTags);
      _imagePath = _item.imagePath;
      _imageUrl = _item.imageUrl;
      _bannerPath = _item.bannerPath;
      _bannerUrl = _item.bannerUrl;
      _youtubeThumbPath = _item.youtubeThumbPath;
      _youtubeUrl = _item.youtubeUrl;
      _malId = _item.malId;
      _format = _item.format;
      _episodes = _item.episodes;
      _genres = _item.genres;
      _studios = _item.studios;
      _synopsis = _item.synopsis;
      _arabicSynopsis = _item.arabicSynopsis;
      _score = _item.score;
      _releaseDate = _item.releaseDate;

      // زيادة عدد الفتحات
      _service.update(_item.copyWith(openCount: _item.openCount + 1));
    }
  }

  @override
  void dispose() {
    _titleController.dispose();
    _arabicTitleController.dispose();
    _notesController.dispose();
    _youtubeController.dispose();
    _searchController.dispose();
    super.dispose();
  }

  // ══════════════════════════════════════════════════════════════
  // البحث في AniList
  // ══════════════════════════════════════════════════════════════
  Future<void> _search() async {
    final q = _searchController.text.trim();
    if (q.isEmpty) return;

    setState(() {
      _searching = true;
      _searchResults = [];
    });

    final results = await _service.searchAniList(q);

    if (!mounted) return;
    setState(() {
      _searchResults = results;
      _searching = false;
    });
  }

  Future<void> _pickResult(Map<String, dynamic> result) async {
    setState(() {
      _searching = true;
    });

    try {
      _malId = result['malId'] as int?;
      _titleController.text = result['title'] ?? '';
      _imageUrl = result['imageUrl'];
      _bannerUrl = result['bannerUrl'];
      _format = result['format'];
      _episodes = result['episodes'] as int?;
      _genres = TranslationService.translateGenres(
          result['genres'] as String? ?? '');
      _studios = result['studios'];
      _synopsis = result['synopsis'];
      _score = (result['score'] as num?)?.toDouble();

      final releaseStr = result['releaseDate'] as String?;
      if (releaseStr != null && releaseStr.isNotEmpty) {
        _releaseDate = DateTime.tryParse(releaseStr);
      }

      // تحميل الصور محلياً
      if (_imageUrl != null && _imageUrl!.isNotEmpty) {
        _imagePath = await _service.downloadImage(_imageUrl!);
      }
      if (_bannerUrl != null && _bannerUrl!.isNotEmpty) {
        _bannerPath = await _service.downloadImage(_bannerUrl!);
      }

      // ترجمة العنوان والملخص
      try {
        final arabicT =
            await TranslationService.translate(result['title'] ?? '');
        _arabicTitleController.text = arabicT;

        if ((result['synopsis'] ?? '').toString().isNotEmpty) {
          _arabicSynopsis = await TranslationService.translate(
              result['synopsis'] as String);
        }
      } catch (_) {}

      setState(() {
        _searchResults = [];
        _searching = false;
      });
    } catch (e) {
      setState(() => _searching = false);
    }
  }

  Future<void> _translateFields() async {
    if (_titleController.text.isEmpty && _synopsis == null) return;

    setState(() => _translating = true);

    try {
      if (_titleController.text.isNotEmpty &&
          _arabicTitleController.text.isEmpty) {
        _arabicTitleController.text =
            await TranslationService.translate(_titleController.text);
      }
      if (_synopsis != null &&
          _synopsis!.isNotEmpty &&
          (_arabicSynopsis == null || _arabicSynopsis!.isEmpty)) {
        _arabicSynopsis =
            await TranslationService.translate(_synopsis!);
      }
    } catch (_) {}

    setState(() => _translating = false);
  }

  Future<void> _addYouTubeImage() async {
    final url = _youtubeController.text.trim();
    if (url.isEmpty) return;

    final thumb = WatchlistService.getYouTubeThumbnail(url);
    if (thumb == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('رابط YouTube غير صالح')),
      );
      return;
    }

    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('جارٍ تحميل الصورة...')),
    );

    final local = await _service.downloadImage(thumb);

    if (!mounted) return;
    if (local != null) {
      setState(() {
        _youtubeThumbPath = local;
        _youtubeUrl = url;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
            content: Text('✅ تم إضافة صورة YouTube'),
            backgroundColor: Colors.green),
      );
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('تعذر تحميل الصورة')),
      );
    }
  }

  // ══════════════════════════════════════════════════════════════
  // حفظ
  // ══════════════════════════════════════════════════════════════
  Future<void> _save() async {
    if (_titleController.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('الرجاء إدخال اسم الأنمي')),
      );
      return;
    }

    final item = _item.copyWith(
      title: _titleController.text.trim(),
      arabicTitle: _arabicTitleController.text.trim().isEmpty
          ? null
          : _arabicTitleController.text.trim(),
      notes: _notesController.text.trim().isEmpty
          ? null
          : _notesController.text.trim(),
      youtubeUrl: _youtubeUrl,
      youtubeThumbPath: _youtubeThumbPath,
      imagePath: _imagePath,
      imageUrl: _imageUrl,
      bannerPath: _bannerPath,
      bannerUrl: _bannerUrl,
      malId: _malId,
      format: _format,
      episodes: _episodes,
      genres: _genres,
      studios: _studios,
      synopsis: _synopsis,
      arabicSynopsis: _arabicSynopsis,
      score: _score,
      releaseDate: _releaseDate,
      priority: _priority,
      status: _status,
      customTags: _customTags,
    );

    if (_isNew) {
      await _service.add(item);
    } else {
      await _service.update(item);
    }

    if (!mounted) return;
    Navigator.pop(context, true);
  }

  // ══════════════════════════════════════════════════════════════
  // نقل إلى المكتبة
  // ══════════════════════════════════════════════════════════════
  Future<void> _moveToLibrary() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF1B1F28),
        title: const Text('نقل إلى المكتبة؟'),
        content: Text(
          'سيتم إضافة "${_titleController.text}" إلى مكتبتك\n'
          'بحالة "مخطط له"، وحذفه من قائمة المتابعة.',
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('إلغاء')),
          FilledButton(
            style: FilledButton.styleFrom(
                backgroundColor: primaryColorNotifier.value),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('نقل'),
          ),
        ],
      ),
    );

    if (confirm != true) return;

    try {
      final animes = await _storage.loadAnimes();
      final newAnime = Anime(
        id: DateTime.now().microsecondsSinceEpoch.toString(),
        title: _titleController.text.trim(),
        genre: _genres ?? '',
        summary: _arabicSynopsis ?? _synopsis ?? '',
        episodes: _episodes ?? 0,
        releaseYear: _releaseDate?.year,
        status: 'مخطط له',
        imagePath: _imagePath,
        imageUrl: _imageUrl,
        colorIndex: animes.length % 6,
        date: DateTime.now().toIso8601String(),
        globalRating: _score,
      );
      animes.add(newAnime);
      await _storage.saveAnimes(animes);
      await _service.remove(_item.id);

      if (!mounted) return;
      Navigator.pop(context, true);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
            content: Text('✅ تم النقل إلى المكتبة'),
            backgroundColor: Colors.green),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('خطأ: $e')),
        );
      }
    }
  }

  Future<void> _deleteItem() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF1B1F28),
        title: const Text('حذف من قائمة المتابعة؟'),
        content: Text('سيتم حذف "${_titleController.text}" نهائياً.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('إلغاء')),
          FilledButton(
            style: FilledButton.styleFrom(
                backgroundColor: Colors.redAccent),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('حذف'),
          ),
        ],
      ),
    );

    if (confirm != true) return;
    await _service.remove(_item.id);
    if (!mounted) return;
    Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    final primaryColor = primaryColorNotifier.value;

    return Scaffold(
      backgroundColor: const Color(0xFF111318),
      appBar: AppBar(
        backgroundColor: primaryColor,
        foregroundColor: Colors.white,
        title: Text(_isNew ? 'إضافة إلى قائمة المتابعة' : 'تفاصيل العنصر'),
        centerTitle: true,
        actions: [
          if (!_isNew)
            IconButton(
              tooltip: 'حذف',
              icon: const Icon(Icons.delete_outline),
              onPressed: _deleteItem,
            ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(14),
        children: [
          // ═══ البحث ═══
          if (_isNew) _buildSearchSection(primaryColor),
          if (_isNew) const SizedBox(height: 14),

          // ═══ الصورة ═══
          _buildImageSection(primaryColor),
          const SizedBox(height: 14),

          // ═══ الاسم الإنجليزي ═══
          TextField(
            controller: _titleController,
            decoration: const InputDecoration(
              labelText: 'الاسم (إنجليزي)',
              prefixIcon: Icon(Icons.movie_outlined),
            ),
          ),
          const SizedBox(height: 10),

          // ═══ الاسم العربي ═══
          TextField(
            controller: _arabicTitleController,
            decoration: const InputDecoration(
              labelText: 'الاسم بالعربية',
              prefixIcon: Icon(Icons.translate),
            ),
          ),
          const SizedBox(height: 10),

          // ═══ زر الترجمة ═══
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              onPressed: _translating ? null : _translateFields,
              style: OutlinedButton.styleFrom(
                foregroundColor: Colors.cyan,
                side: const BorderSide(color: Colors.cyan),
                padding: const EdgeInsets.symmetric(vertical: 12),
              ),
              icon: _translating
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(
                          strokeWidth: 2, color: Colors.cyan))
                  : const Icon(Icons.translate),
              label: Text(_translating ? 'جارٍ الترجمة...' : 'ترجمة تلقائية'),
            ),
          ),
          const SizedBox(height: 14),

          // ═══ الأولوية + الحالة ═══
          Row(
            children: [
              Expanded(child: _buildPrioritySelector(primaryColor)),
              const SizedBox(width: 8),
              Expanded(child: _buildStatusSelector(primaryColor)),
            ],
          ),
          const SizedBox(height: 14),

          // ═══ صورة YouTube ═══
          _buildYouTubeSection(primaryColor),
          const SizedBox(height: 14),

          // ═══ ملاحظات ═══
          TextField(
            controller: _notesController,
            maxLines: 3,
            decoration: const InputDecoration(
              labelText: 'ملاحظات شخصية',
              prefixIcon: Icon(Icons.notes),
              alignLabelWithHint: true,
            ),
          ),
          const SizedBox(height: 14),

          // ═══ البيانات الإضافية ═══
          if (_format != null || _genres != null || _studios != null) ...[
            _buildInfoCard(primaryColor),
            const SizedBox(height: 14),
          ],

          // ═══ الملخص ═══
          if (_arabicSynopsis != null && _arabicSynopsis!.isNotEmpty) ...[
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: const Color(0xFF1B1F28),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Row(children: [
                    Icon(Icons.menu_book, size: 16, color: Colors.cyan),
                    SizedBox(width: 6),
                    Text('ملخص القصة',
                        style: TextStyle(
                            fontWeight: FontWeight.bold, fontSize: 13)),
                  ]),
                  const SizedBox(height: 8),
                  Text(_arabicSynopsis!,
                      style: const TextStyle(
                          fontSize: 12, color: Colors.white70, height: 1.6)),
                ],
              ),
            ),
            const SizedBox(height: 14),
          ],

          // ═══ الأزرار ═══
          if (!_isNew) ...[
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: Colors.green,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                ),
                onPressed: _moveToLibrary,
                icon: const Icon(Icons.library_add),
                label: const Text('نقل إلى المكتبة'),
              ),
            ),
            const SizedBox(height: 10),
          ],
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: primaryColor,
                padding: const EdgeInsets.symmetric(vertical: 14),
              ),
              onPressed: _save,
              icon: const Icon(Icons.save),
              label: Text(_isNew ? 'إضافة إلى القائمة' : 'حفظ التعديلات'),
            ),
          ),
          const SizedBox(height: 20),
        ],
      ),
    );
  }

  // ══════════════════════════════════════════════════════════════
  // قسم البحث
  // ══════════════════════════════════════════════════════════════
  Widget _buildSearchSection(Color primaryColor) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [
            primaryColor.withOpacity(0.15),
            primaryColor.withOpacity(0.05),
          ],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: primaryColor.withOpacity(0.3)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(children: [
            Icon(Icons.search, size: 18, color: Colors.cyan),
            SizedBox(width: 6),
            Text('بحث ذكي (يجلب كل البيانات)',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
          ]),
          const SizedBox(height: 10),
          Row(children: [
            Expanded(
              child: TextField(
                controller: _searchController,
                onSubmitted: (_) => _search(),
                decoration: const InputDecoration(
                  hintText: 'مثال: Naruto, One Piece...',
                  isDense: true,
                  contentPadding:
                      EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                ),
              ),
            ),
            const SizedBox(width: 8),
            FilledButton(
              onPressed: _searching ? null : _search,
              style: FilledButton.styleFrom(
                backgroundColor: primaryColor,
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              ),
              child: _searching
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(
                          strokeWidth: 2, color: Colors.white))
                  : const Text('بحث'),
            ),
          ]),
          if (_searchResults.isNotEmpty) ...[
            const SizedBox(height: 10),
            ..._searchResults.map((r) => _buildSearchResultTile(r, primaryColor)),
          ],
        ],
      ),
    );
  }

  Widget _buildSearchResultTile(
      Map<String, dynamic> result, Color primaryColor) {
    final title = result['title'] as String? ?? '';
    final imageUrl = result['imageUrl'] as String?;
    final format = result['format'] as String? ?? '';
    final year = (result['releaseDate'] as String?)?.substring(0, 4) ?? '';

    return InkWell(
      onTap: () => _pickResult(result),
      child: Container(
        margin: const EdgeInsets.only(bottom: 6),
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: const Color(0xFF1B1F28),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Row(children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: imageUrl != null
                ? Image.network(imageUrl,
                    width: 40, height: 55, fit: BoxFit.cover)
                : Container(
                    width: 40,
                    height: 55,
                    color: Colors.white10,
                    child: const Icon(Icons.movie, size: 20),
                  ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                        fontWeight: FontWeight.bold, fontSize: 12)),
                Text('$format • $year',
                    style: const TextStyle(
                        fontSize: 10, color: Colors.white54)),
              ],
            ),
          ),
          Icon(Icons.add_circle, color: primaryColor, size: 20),
        ]),
      ),
    );
  }

  // ══════════════════════════════════════════════════════════════
  // قسم الصورة
  // ══════════════════════════════════════════════════════════════
  Widget _buildImageSection(Color primaryColor) {
    final hasImage =
        _imagePath != null && File(_imagePath!).existsSync();
    final hasYoutube = _youtubeThumbPath != null &&
        File(_youtubeThumbPath!).existsSync();

    return SizedBox(
      height: 180,
      child: Row(
        children: [
          // الصورة الرئيسية
          Expanded(
            child: Container(
              decoration: BoxDecoration(
                color: const Color(0xFF1B1F28),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: primaryColor.withOpacity(0.4)),
              ),
              clipBehavior: Clip.antiAlias,
              child: hasImage
                  ? Stack(fit: StackFit.expand, children: [
                      Image.file(File(_imagePath!), fit: BoxFit.cover),
                      Positioned(
                        top: 4,
                        right: 4,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(
                            color: Colors.black54,
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: const Text('ملصق',
                              style: TextStyle(
                                  fontSize: 9, color: Colors.white)),
                        ),
                      ),
                    ])
                  : const Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(Icons.image, size: 40, color: Colors.white38),
                        SizedBox(height: 4),
                        Text('لا توجد صورة',
                            style: TextStyle(
                                fontSize: 10, color: Colors.white38)),
                      ],
                    ),
            ),
          ),
          const SizedBox(width: 8),
          // صورة YouTube
          Expanded(
            child: Container(
              decoration: BoxDecoration(
                color: const Color(0xFF1B1F28),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: Colors.redAccent.withOpacity(0.4)),
              ),
              clipBehavior: Clip.antiAlias,
              child: hasYoutube
                  ? Stack(fit: StackFit.expand, children: [
                      Image.file(File(_youtubeThumbPath!),
                          fit: BoxFit.cover),
                      Positioned(
                        top: 4,
                        right: 4,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(
                            color: Colors.red,
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: const Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.play_arrow,
                                  size: 10, color: Colors.white),
                              Text('YT',
                                  style: TextStyle(
                                      fontSize: 9, color: Colors.white)),
                            ],
                          ),
                        ),
                      ),
                    ])
                  : const Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(Icons.play_circle_outline,
                            size: 40, color: Colors.white38),
                        SizedBox(height: 4),
                        Text('YouTube',
                            style: TextStyle(
                                fontSize: 10, color: Colors.white38)),
                      ],
                    ),
            ),
          ),
        ],
      ),
    );
  }

  // ══════════════════════════════════════════════════════════════
  // قسم YouTube
  // ══════════════════════════════════════════════════════════════
  Widget _buildYouTubeSection(Color primaryColor) {
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: const Color(0xFF1B1F28),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: Colors.redAccent.withOpacity(0.3)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(children: [
            Icon(Icons.play_circle, size: 16, color: Colors.redAccent),
            SizedBox(width: 6),
            Text('إضافة صورة YouTube',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12)),
          ]),
          const SizedBox(height: 8),
          Row(children: [
            Expanded(
              child: TextField(
                controller: _youtubeController,
                decoration: const InputDecoration(
                  hintText: 'https://youtube.com/watch?v=...',
                  isDense: true,
                  contentPadding:
                      EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                ),
              ),
            ),
            const SizedBox(width: 6),
            IconButton(
              tooltip: 'تحميل الصورة',
              icon: const Icon(Icons.download, color: Colors.redAccent),
              onPressed: _addYouTubeImage,
            ),
          ]),
        ],
      ),
    );
  }

  // ══════════════════════════════════════════════════════════════
  // الأولوية
  // ══════════════════════════════════════════════════════════════
  Widget _buildPrioritySelector(Color primaryColor) {
    return Container(
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: const Color(0xFF1B1F28),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('الأولوية',
              style: TextStyle(fontSize: 11, color: Colors.white54)),
          const SizedBox(height: 4),
          DropdownButton<int>(
            value: _priority,
            isExpanded: true,
            dropdownColor: const Color(0xFF1B1F28),
            underline: const SizedBox(),
            items: const [
              DropdownMenuItem(value: 0, child: Text('منخفضة')),
              DropdownMenuItem(value: 1, child: Text('متوسطة')),
              DropdownMenuItem(value: 2, child: Text('عالية')),
            ],
            onChanged: (v) {
              if (v != null) setState(() => _priority = v);
            },
          ),
        ],
      ),
    );
  }

  // ══════════════════════════════════════════════════════════════
  // الحالة
  // ══════════════════════════════════════════════════════════════
  Widget _buildStatusSelector(Color primaryColor) {
    return Container(
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: const Color(0xFF1B1F28),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('الحالة',
              style: TextStyle(fontSize: 11, color: Colors.white54)),
          const SizedBox(height: 4),
          DropdownButton<String>(
            value: _status,
            isExpanded: true,
            dropdownColor: const Color(0xFF1B1F28),
            underline: const SizedBox(),
            items: const [
              DropdownMenuItem(value: 'planned', child: Text('مخطط')),
              DropdownMenuItem(value: 'watching', child: Text('أشاهده')),
              DropdownMenuItem(value: 'paused', child: Text('متوقف')),
              DropdownMenuItem(value: 'dropped', child: Text('متروك')),
            ],
            onChanged: (v) {
              if (v != null) setState(() => _status = v);
            },
          ),
        ],
      ),
    );
  }

  Widget _buildInfoCard(Color primaryColor) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFF1B1F28),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (_format != null && _format!.isNotEmpty)
            _infoRow('الصيغة', _format!, primaryColor),
          if (_episodes != null && _episodes! > 0)
            _infoRow('الحلقات', '$_episodes', primaryColor),
          if (_score != null)
            _infoRow('التقييم', _score!.toStringAsFixed(1), primaryColor),
          if (_studios != null && _studios!.isNotEmpty)
            _infoRow('الاستوديو', _studios!, primaryColor),
          if (_genres != null && _genres!.isNotEmpty)
            _infoRow('التصنيفات', _genres!, primaryColor),
        ],
      ),
    );
  }

  Widget _infoRow(String label, String value, Color color) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 80,
            child: Text(label,
                style: const TextStyle(
                    fontSize: 11, color: Colors.white54)),
          ),
          Expanded(
            child: Text(value,
                style: TextStyle(
                    fontSize: 12,
                    color: Colors.white,
                    fontWeight: FontWeight.w600)),
          ),
        ],
      ),
    );
  }
}