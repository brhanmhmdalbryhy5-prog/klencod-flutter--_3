import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/app_events.dart';
import '../main.dart';
import '../services/anime_api_service.dart';
import '../services/anime_news_service.dart';
import '../services/backup_service.dart';
import '../services/bulk_download_service.dart';
import '../services/export_service.dart';
import '../services/marked_anime_service.dart';
import '../services/news_fetch_manager.dart';
import '../services/storage_service.dart';
import '../services/video_compression_service.dart';
import '../widgets/manga_character_settings.dart';
import 'advanced_search_screen.dart';
import 'anime_news_screen.dart';
import 'backup_progress_screen.dart';
import 'data_health_screen.dart';
import 'trash_screen.dart';
import 'weekly_schedule_screen.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  bool darkMode = true;
  bool autoDarkMode = false;
  bool autoFetchEnabled = false;
  bool isCompressing = false;
  bool isClassifying = false;

  int _markedCount = 0;

  String _continueLayout = 'list';
  int _continueLimit = 5;
  String _continueSort = 'newest';
  bool _continueSeasonOnly = false;
  bool _continueHideCompleted = false;
  List<String> _continueSelectedIds = [];

  bool _cinematicEnabled = false;
  bool _autoCompressVideos = false;

  String _newsSource = 'anilist';

  final Set<String> _expandedSections = {'customization'};

  final AnimeApiService apiService = AnimeApiService();
  final BulkDownloadService bulkService = BulkDownloadService();
  final StorageService storage = StorageService();

  @override
  void initState() {
    super.initState();
    _loadPreferences();
  }

  Future<void> _loadPreferences() async {
    final prefs = await SharedPreferences.getInstance();

    int markedCount = 0;
    try {
      final marked = await MarkedAnimeService().getAll();
      markedCount = marked.length;
    } catch (_) {}

    if (!mounted) return;
    setState(() {
      darkMode = prefs.getBool('isDarkMode') ?? true;
      autoDarkMode = prefs.getBool('auto_dark_mode') ?? false;
      autoFetchEnabled = prefs.getBool('auto_fetch_enabled') ?? false;

      _continueLayout = prefs.getString('continue_layout') ?? 'list';
      _continueLimit = prefs.getInt('continue_limit') ?? 5;
      _continueSort = prefs.getString('continue_sort') ?? 'newest';
      _continueSeasonOnly = prefs.getBool('continue_season_only') ?? false;
      _continueHideCompleted = prefs.getBool('continue_hide_completed') ?? false;
      _continueSelectedIds = prefs.getStringList('continue_selected_ids') ?? [];

      _cinematicEnabled = prefs.getBool('anime_cinematic_enabled') ?? false;
      _autoCompressVideos = prefs.getBool('auto_compress_videos') ?? false;

      _newsSource = prefs.getString('anime_news_source') ?? 'anilist';
      _markedCount = markedCount;
    });
  }

  Future<void> _saveContinuePref(String key, dynamic value) async {
    final prefs = await SharedPreferences.getInstance();
    if (value is String) {
      await prefs.setString(key, value);
    } else if (value is int) {
      await prefs.setInt(key, value);
    } else if (value is bool) {
      await prefs.setBool(key, value);
    }
    setState(() {});
    AppEvents.fire('continue_prefs_changed');
    AppEvents.fire('settings_changed');
  }

  Future<void> _toggleAutoDark(bool value) async {
    setState(() => autoDarkMode = value);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('auto_dark_mode', value);
    isAutoDarkModeEnabled = value;
    checkAutoTheme();
    if (!value) await _toggleTheme(darkMode);
    AppEvents.fire('settings_changed');
  }

  Future<void> _toggleAutoFetch(bool value) async {
    setState(() => autoFetchEnabled = value);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('auto_fetch_enabled', value);
    AppEvents.fire('settings_changed');
  }

  Future<void> _toggleTheme(bool value) async {
    setState(() => darkMode = value);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('isDarkMode', value);
    themeNotifier.value = value ? ThemeMode.dark : ThemeMode.light;
    AppEvents.fire('settings_changed');
  }

  Future<void> _openAnimeSelector() async {
    final allAnimes = await storage.loadAnimes();
    final inProgress = allAnimes.where((a) {
      return a.watchedEpisodes > 0 && (a.episodes == 0 || a.watchedEpisodes < a.episodes);
    }).toList();

    if (inProgress.isEmpty) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('لا توجد أنميات قيد المشاهدة حالياً.')),
      );
      return;
    }

    inProgress.sort((a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()));
    final selected = Set<String>.from(_continueSelectedIds);

    final result = await showDialog<List<String>?>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSt) => AlertDialog(
          backgroundColor: const Color(0xFF1B1F28),
          title: Row(children: [
            const Icon(Icons.checklist, color: Colors.tealAccent),
            const SizedBox(width: 8),
            Expanded(
              child: Text('اختر الأنميات (${inProgress.length})',
                  style: const TextStyle(fontSize: 14)),
            ),
          ]),
          content: SizedBox(
            width: double.maxFinite,
            height: 420,
            child: Column(children: [
              Row(children: [
                TextButton(
                  onPressed: () => setSt(() {
                    selected.clear();
                    for (final a in inProgress) selected.add(a.id);
                  }),
                  child: const Text('تحديد الكل'),
                ),
                TextButton(
                  onPressed: () => setSt(() => selected.clear()),
                  child: const Text('إلغاء التحديد'),
                ),
              ]),
              const Divider(color: Colors.white12),
              Expanded(
                child: ListView.builder(
                  itemCount: inProgress.length,
                  itemBuilder: (ctx, i) {
                    final a = inProgress[i];
                    return CheckboxListTile(
                      dense: true,
                      title: Text(a.title.isEmpty ? 'بدون اسم' : a.title,
                          style: const TextStyle(fontSize: 13),
                          maxLines: 1, overflow: TextOverflow.ellipsis),
                      subtitle: Text('${a.watchedEpisodes}/${a.episodes == 0 ? "?" : a.episodes}',
                          style: const TextStyle(fontSize: 11)),
                      value: selected.contains(a.id),
                      activeColor: primaryColorNotifier.value,
                      onChanged: (v) => setSt(() {
                        if (v == true) selected.add(a.id);
                        else selected.remove(a.id);
                      }),
                    );
                  },
                ),
              ),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء')),
            TextButton(onPressed: () => Navigator.pop(ctx, []),
              child: const Text('تلقائي (الكل)', style: TextStyle(color: Colors.cyan))),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: primaryColorNotifier.value),
              onPressed: () => Navigator.pop(ctx, selected.toList()),
              child: Text('حفظ (${selected.length})'),
            ),
          ],
        ),
      ),
    );

    if (result == null) return;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList('continue_selected_ids', result);
    setState(() => _continueSelectedIds = result);
    AppEvents.fire('continue_prefs_changed');
    AppEvents.fire('settings_changed');

    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(result.isEmpty ? '✅ تم تفعيل العرض التلقائي' : '✅ تم حفظ ${result.length} أنمي'),
          backgroundColor: Colors.green,
        ),
      );
    }
  }

  // ══════════════════════════════════════════════════════════════
  // 🆕 تحديد كمكتمل + تحديث date
  // ══════════════════════════════════════════════════════════════
  Future<void> _markAnimesAsCompleted() async {
    final allAnimes = await storage.loadAnimes();
    final candidates = allAnimes.where((a) => a.status != 'مكتمل').toList();

    if (candidates.isEmpty) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('لا توجد أنميات غير مكتملة.')),
      );
      return;
    }

    final selected = <String>{};
    final result = await showDialog<List<String>>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSt) => AlertDialog(
          backgroundColor: const Color(0xFF1B1F28),
          title: Row(children: [
            const Icon(Icons.done_all, color: Colors.greenAccent),
            const SizedBox(width: 8),
            Expanded(
              child: Text('تحديد الأنميات كمكتملة (${candidates.length})',
                  style: const TextStyle(fontSize: 14)),
            ),
          ]),
          content: SizedBox(
            width: double.maxFinite,
            height: 400,
            child: Column(children: [
              Row(children: [
                TextButton(
                  onPressed: () => setSt(() {
                    selected.clear();
                    for (final a in candidates) selected.add(a.id);
                  }),
                  child: const Text('تحديد الكل'),
                ),
                TextButton(
                  onPressed: () => setSt(() => selected.clear()),
                  child: const Text('إلغاء التحديد'),
                ),
              ]),
              const Divider(color: Colors.white12),
              Expanded(
                child: ListView.builder(
                  itemCount: candidates.length,
                  itemBuilder: (ctx, i) {
                    final a = candidates[i];
                    return CheckboxListTile(
                      title: Text(a.title.isEmpty ? 'بدون اسم' : a.title,
                          style: const TextStyle(fontSize: 13)),
                      subtitle: Text('${a.watchedEpisodes}/${a.episodes == 0 ? "?" : a.episodes}',
                          style: const TextStyle(fontSize: 11)),
                      value: selected.contains(a.id),
                      activeColor: primaryColorNotifier.value,
                      onChanged: (v) => setSt(() {
                        if (v == true) selected.add(a.id);
                        else selected.remove(a.id);
                      }),
                    );
                  },
                ),
              ),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء')),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: primaryColorNotifier.value),
              onPressed: selected.isEmpty ? null : () => Navigator.pop(ctx, selected.toList()),
              child: Text('تأكيد (${selected.length})'),
            ),
          ],
        ),
      ),
    );

    if (result == null || result.isEmpty) return;

    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF1B1F28),
        title: const Text('تأكيد'),
        content: Text('سيتم تحديد ${result.length} أنمي كمكتمل. هل تريد المتابعة؟'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: primaryColorNotifier.value),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('تأكيد'),
          ),
        ],
      ),
    );

    if (confirm != true || !mounted) return;

    try {
      int updated = 0;
      for (final anime in allAnimes) {
        if (result.contains(anime.id)) {
          if (anime.episodes > 0) {
            anime.watchedEpisodes = anime.episodes;
          }
          anime.date = DateTime.now().toIso8601String(); // 🆕
          anime.status = 'مكتمل';
          updated++;
        }
      }
      final saved = await storage.saveAnimes(allAnimes);
      if (!mounted) return;

      if (saved) {
        AppEvents.fire('anime_completed');
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('✅ تم تحديد $updated أنمي كمكتمل.'),
            backgroundColor: Colors.green,
          ),
        );
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('تعذر حفظ التغييرات.')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('حدث خطأ: $e')));
      }
    }
  }

  Widget _buildSection({
    required String id,
    required String title,
    required String subtitle,
    required IconData icon,
    required Color color,
    required List<Widget> children,
  }) {
    final isExpanded = _expandedSections.contains(id);

    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      decoration: BoxDecoration(
        color: const Color(0xFF1B1F28),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: color.withOpacity(0.35), width: 1.5),
        boxShadow: [BoxShadow(color: color.withOpacity(0.15), blurRadius: 20, spreadRadius: 2)],
      ),
      child: Theme(
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          initiallyExpanded: isExpanded,
          onExpansionChanged: (value) {
            setState(() {
              if (value) _expandedSections.add(id);
              else _expandedSections.remove(id);
            });
          },
          tilePadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          childrenPadding: const EdgeInsets.fromLTRB(10, 0, 10, 12),
          iconColor: color,
          collapsedIconColor: color,
          leading: Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [color.withOpacity(0.3), color.withOpacity(0.1)],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: color.withOpacity(0.5)),
            ),
            child: Icon(icon, color: color, size: 22),
          ),
          title: Text(title, style: TextStyle(fontWeight: FontWeight.bold, color: color, fontSize: 16)),
          subtitle: Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(subtitle, style: const TextStyle(color: Colors.white54, fontSize: 11)),
          ),
          children: children,
        ),
      ),
    );
  }

  Future<void> runBackupAction({required bool restore}) async {
    if (restore) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          backgroundColor: const Color(0xFF1B1F28),
          title: const Text('استعادة نسخة احتياطية'),
          content: const Text('ستُستبدل قائمة الأنميات الحالية بالأنميات الموجودة في النسخة الاحتياطية.\n\nهل تريد المتابعة؟'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('إلغاء')),
            ElevatedButton(
              style: ElevatedButton.styleFrom(backgroundColor: primaryColorNotifier.value, foregroundColor: Colors.white),
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('متابعة'),
            ),
          ],
        ),
      );
      if (confirmed != true || !mounted) return;
    }

    await Navigator.push(context, MaterialPageRoute(builder: (_) => BackupProgressScreen(isRestore: restore)));
  }

  Future<void> _runLiteBackup({required bool restore}) async {
    if (restore) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          backgroundColor: const Color(0xFF1B1F28),
          title: const Text('استعادة النسخة الخفيفة'),
          content: const Text('ستُستبدل بيانات الأنميات الحالية (الأغلفة والشخصيات).\nالفيديوهات والمشاهد والذكريات ستبقى كما هي.\n\nهل تريد المتابعة؟'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
            ElevatedButton(
              style: ElevatedButton.styleFrom(backgroundColor: primaryColorNotifier.value, foregroundColor: Colors.white),
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('متابعة'),
            ),
          ],
        ),
      );
      if (ok != true || !mounted) return;
    }

    await Navigator.push(context, MaterialPageRoute(builder: (_) => BackupProgressScreen(isRestore: restore)));
  }

  Future<void> _autoClassifyMovies() async {
    if (isClassifying) return;
    final animes = await storage.loadAnimes();
    final toCheck = animes.where((a) => a.parentId == null).toList();

    if (toCheck.isEmpty) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('مكتبتك فارغة.')));
      return;
    }

    final confirm = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: const Color(0xFF1B1F28),
        title: const Text('فرز الأفلام تلقائياً'),
        content: Text(
          'سيقوم التطبيق بفحص ${toCheck.length} أنمي عبر الإنترنت لتحديد إذا كان فيلماً مستقلاً أو مسلسلاً.\n\n'
          'الأفلام المستقلة ستنتقل تلقائياً إلى تبويب "أفلام".\n\n'
          '⚠️ قد تستغرق العملية عدة دقائق حسب سرعة الإنترنت.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('إلغاء')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: primaryColorNotifier.value),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('ابدأ الفرز'),
          ),
        ],
      ),
    );
    if (confirm != true || !mounted) return;

    setState(() => isClassifying = true);
    final progressNotifier = ValueNotifier<double>(0.0);
    final currentNotifier = ValueNotifier<String>('جاري التحضير...');
    bool dialogClosed = false;

    if (mounted) {
      showDialog(
        context: context, barrierDismissible: false,
        builder: (_) => AlertDialog(
          backgroundColor: const Color(0xFF1B1F28),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            const Icon(Icons.movie_filter, size: 50, color: Colors.orangeAccent),
            const SizedBox(height: 16),
            const Text('جاري فرز الأفلام...', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
            const SizedBox(height: 12),
            ValueListenableBuilder<String>(
              valueListenable: currentNotifier,
              builder: (context, value, _) => Text(value,
                style: const TextStyle(color: Colors.white70, fontSize: 12),
                maxLines: 2, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center),
            ),
            const SizedBox(height: 12),
            ValueListenableBuilder<double>(
              valueListenable: progressNotifier,
              builder: (context, value, _) => ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: LinearProgressIndicator(
                  value: value, minHeight: 10, backgroundColor: Colors.white12,
                  valueColor: AlwaysStoppedAnimation<Color>(primaryColorNotifier.value),
                ),
              ),
            ),
          ]),
        ),
      );
    }

    int classifiedMovies = 0;
    int classifiedSeries = 0;
    int failed = 0;

    try {
      for (int i = 0; i < toCheck.length; i++) {
        final anime = toCheck[i];
        progressNotifier.value = (i + 1) / toCheck.length;
        currentNotifier.value = '(${i + 1}/${toCheck.length}) ${anime.title}';

        try {
          final data = await apiService.fetchAnimeData(anime.title, skipTranslation: true, mediaType: anime.mediaType);
          final fetchedFormat = data['format'] as String?;
          if (fetchedFormat != null) {
            final idx = animes.indexWhere((a) => a.id == anime.id);
            if (idx != -1) {
              animes[idx].format = fetchedFormat;
              if (fetchedFormat == 'MOVIE') classifiedMovies++;
              else classifiedSeries++;
            }
          } else {
            failed++;
          }
          await storage.saveAnimes(animes);
          await Future.delayed(const Duration(milliseconds: 600));
        } catch (_) {
          failed++;
        }
      }

      dialogClosed = true;
      if (mounted) Navigator.pop(context);

      if (!mounted) return;
      await showDialog(
        context: context,
        builder: (dialogContext) => AlertDialog(
          backgroundColor: const Color(0xFF1B1F28),
          title: const Text('نتيجة الفرز'),
          content: Text(
            '🎬 تم تصنيف $classifiedMovies كفيلم مستقل.\n'
            '📺 تم تصنيف $classifiedSeries كمسلسل.\n'
            '❌ فشل تصنيف $failed أنمي.\n\n'
            '💡 الأفلام ظهرت الآن في تبويب "أفلام".',
            style: const TextStyle(height: 1.8),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('حسنًا'))
          ],
        ),
      );
    } catch (e) {
      if (!dialogClosed && mounted) Navigator.pop(context);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('حدث خطأ: $e')));
      }
    } finally {
      if (mounted) setState(() => isClassifying = false);
    }
  }

  Future<void> _compressAllVideos() async {
    if (isCompressing) return;
    final animes = await storage.loadAnimes();
    final videosCount = animes.where((a) => a.videoPath != null && a.videoPath!.isNotEmpty).length;

    if (videosCount == 0) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('لا توجد فيديوهات لضغطها.')));
      return;
    }

    final confirm = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: const Color(0xFF1B1F28),
        title: const Text('ضغط الفيديوهات التذكارية'),
        content: Text('سيتم ضغط $videosCount فيديو بجودة متوسطة (720p).\n\nملاحظة: قد تقل الجودة قليلاً، لكن الحجم سينخفض 50-70%.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('إلغاء')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: primaryColorNotifier.value),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('ابدأ الضغط'),
          ),
        ],
      ),
    );
    if (confirm != true || !mounted) return;

    setState(() => isCompressing = true);
    final progressNotifier = ValueNotifier<String>('جاري التحضير...');
    final percentNotifier = ValueNotifier<double>(0.0);
    bool dialogClosed = false;

    if (mounted) {
      showDialog(
        context: context, barrierDismissible: false,
        builder: (_) => AlertDialog(
          backgroundColor: const Color(0xFF1B1F28),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            const Icon(Icons.compress, size: 50, color: Colors.purpleAccent),
            const SizedBox(height: 16),
            const Text('جاري ضغط الفيديوهات...', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
            const SizedBox(height: 16),
            ValueListenableBuilder<String>(
              valueListenable: progressNotifier,
              builder: (context, value, _) => Text(value,
                style: const TextStyle(color: Colors.white70, fontSize: 12),
                maxLines: 2, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center),
            ),
            const SizedBox(height: 12),
            ValueListenableBuilder<double>(
              valueListenable: percentNotifier,
              builder: (context, value, _) => ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: LinearProgressIndicator(value: value, minHeight: 10, backgroundColor: Colors.white12,
                  valueColor: AlwaysStoppedAnimation<Color>(primaryColorNotifier.value)),
              ),
            ),
          ]),
        ),
      );
    }

    try {
      final result = await VideoCompressionService().compressAllVideos(
        animes: animes,
        onSave: () => storage.saveAnimes(animes),
        onProgress: (current, total, title) {
          percentNotifier.value = current / total;
          progressNotifier.value = '($current/$total) $title';
        },
      );

      dialogClosed = true;
      if (mounted) Navigator.pop(context);

      if (!mounted) return;
      await showDialog(
        context: context,
        builder: (dialogContext) => AlertDialog(
          backgroundColor: const Color(0xFF1B1F28),
          title: const Text('نتيجة الضغط'),
          content: Text(
            '✅ تم ضغط: ${result.compressed} فيديو\n'
            '⏭️ تم تخطي: ${result.skipped}\n'
            '❌ فشل: ${result.failed}\n\n'
            '💾 تم توفير: ${result.savedFormatted}',
            style: const TextStyle(height: 1.8),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('حسنًا'))
          ],
        ),
      );
    } catch (e) {
      if (!dialogClosed && mounted) Navigator.pop(context);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('حدث خطأ: $e')));
      }
    } finally {
      if (mounted) setState(() => isCompressing = false);
    }
  }

  Future<void> _showExportDialog() async {
    final choice = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: const Color(0xFF1B1F28),
        title: const Text('تصدير المكتبة'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          _exportOption(icon: Icons.picture_as_pdf, color: Colors.redAccent, title: 'PDF احترافي',
            subtitle: 'كتالوج قابل للطباعة', onTap: () => Navigator.pop(dialogContext, 'pdf')),
          const SizedBox(height: 8),
          _exportOption(icon: Icons.table_chart, color: Colors.greenAccent, title: 'CSV (Excel)',
            subtitle: 'جدول بيانات قابل للتعديل', onTap: () => Navigator.pop(dialogContext, 'csv')),
          const SizedBox(height: 8),
          _exportOption(icon: Icons.code, color: Colors.blueAccent, title: 'Markdown',
            subtitle: 'للمدونات والمواقع', onTap: () => Navigator.pop(dialogContext, 'md')),
        ]),
      ),
    );

    if (choice == null || !mounted) return;

    showDialog(context: context, barrierDismissible: false,
      builder: (_) => const Center(child: CircularProgressIndicator()));

    final exportService = ExportService();
    String result;
    bool success = false;
    try {
      if (choice == 'pdf') result = await exportService.exportAsPdf();
      else if (choice == 'csv') result = await exportService.exportAsCsv();
      else result = await exportService.exportAsMarkdown();
      success = true;
    } catch (e) {
      result = 'حدث خطأ: $e';
    }

    if (!mounted) return;
    Navigator.pop(context);
    if (success) AppEvents.fire('export_success');

    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF1B1F28),
        title: const Text('نتيجة التصدير'),
        content: Text(result),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('حسنًا'))
        ],
      ),
    );
  }

  Widget _exportOption({required IconData icon, required Color color, required String title, required String subtitle, required VoidCallback onTap}) {
    return Container(
      decoration: BoxDecoration(color: const Color(0xFF111318), borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withOpacity(0.4))),
      child: ListTile(
        onTap: onTap,
        leading: Icon(icon, color: color),
        title: Text(title, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
        subtitle: Text(subtitle, style: const TextStyle(fontSize: 11)),
      ),
    );
  }

  Future<void> _showColorPicker() async {
    final selectedColor = await showDialog<Color>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          backgroundColor: const Color(0xFF1B1F28),
          title: const Text('اختر لون التطبيق', style: TextStyle(fontSize: 18)),
          content: SizedBox(
            width: double.maxFinite, height: 450,
            child: GridView.builder(
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 5, crossAxisSpacing: 10, mainAxisSpacing: 10),
              itemCount: appThemeColors.length,
              itemBuilder: (context, index) {
                final colorItem = appThemeColors[index];
                final isSelected = colorItem.color.value == primaryColorNotifier.value.value;
                return GestureDetector(
                  onTap: () => Navigator.pop(dialogContext, colorItem.color),
                  child: Tooltip(
                    message: colorItem.name,
                    child: Container(
                      decoration: BoxDecoration(
                        color: colorItem.color, shape: BoxShape.circle,
                        border: Border.all(color: isSelected ? Colors.white : Colors.transparent, width: 3),
                        boxShadow: [BoxShadow(color: colorItem.color.withOpacity(0.6), blurRadius: 10, spreadRadius: 1)],
                      ),
                      child: isSelected ? const Icon(Icons.check, color: Colors.white, size: 20) : null,
                    ),
                  ),
                );
              },
            ),
          ),
        );
      },
    );

    if (selectedColor != null) {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt('primaryColorValue', selectedColor.value);
      primaryColorNotifier.value = selectedColor;
      AppEvents.fire('settings_changed');
    }
  }

  Future<void> _showFontPicker() async {
    final fonts = ['Cairo', 'Tajawal', 'Almarai', 'Changa'];
    final selectedFont = await showDialog<String>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          backgroundColor: const Color(0xFF1B1F28),
          title: const Text('اختر خط اسم الأنمي'),
          content: Column(mainAxisSize: MainAxisSize.min, children: fonts.map((font) {
            return ListTile(
              title: Text(font, style: TextStyle(fontFamily: font, color: Colors.white)),
              trailing: fontNotifier.value == font ? const Icon(Icons.check, color: Colors.green) : null,
              onTap: () => Navigator.pop(dialogContext, font),
            );
          }).toList()),
        );
      },
    );

    if (selectedFont != null) {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('app_font', selectedFont);
      fontNotifier.value = selectedFont;
      AppEvents.fire('settings_changed');
    }
  }

  Future<void> _showTitleColorPicker() async {
    final colors = [const Color(0xFFFFD700), Colors.white, Colors.cyan, Colors.greenAccent, Colors.pinkAccent, Colors.orangeAccent];
    final selectedColor = await showDialog<Color>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          backgroundColor: const Color(0xFF1B1F28),
          title: const Text('اختر لون اسم الأنمي'),
          content: Wrap(spacing: 10, runSpacing: 10, children: colors.map((color) {
            return GestureDetector(
              onTap: () => Navigator.pop(dialogContext, color),
              child: Container(width: 50, height: 50,
                decoration: BoxDecoration(color: color, shape: BoxShape.circle,
                  border: Border.all(color: titleColorNotifier.value == color ? Colors.white : Colors.transparent, width: 3))),
            );
          }).toList()),
        );
      },
    );

    if (selectedColor != null) {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt('title_color', selectedColor.value);
      titleColorNotifier.value = selectedColor;
      AppEvents.fire('settings_changed');
    }
  }

  Future<void> _showDownloadResult(Map<String, dynamic> result) async {
    final updated = result['updated'] ?? 0;
    final failed = result['failed'] ?? 0;
    final failedNames = (result['failedNames'] as List?)?.cast<String>() ?? [];
    final error = result['error'];

    if (error == 'no_internet') {
      AppEvents.fire('no_internet');
      await showDialog(
        context: context,
        builder: (_) => AlertDialog(
          backgroundColor: const Color(0xFF1B1F28),
          title: const Row(children: [
            Icon(Icons.wifi_off, color: Colors.redAccent),
            SizedBox(width: 8), Text('لا يوجد إنترنت')
          ]),
          content: const Text('يرجى تشغيل الاتصال بالإنترنت ثم المحاولة مرة أخرى.', style: TextStyle(height: 1.6)),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context), child: const Text('حسناً'))
          ],
        ),
      );
      return;
    }

    if (error == 'connection_lost') {
      await showDialog(
        context: context,
        builder: (_) => AlertDialog(
          backgroundColor: const Color(0xFF1B1F28),
          title: const Row(children: [
            Icon(Icons.wifi_off, color: Colors.orangeAccent),
            SizedBox(width: 8), Text('انقطع الاتصال')
          ]),
          content: Text(
            'انقطع الإنترنت أثناء العملية.\n\n✅ نجح: $updated أنمي\n❌ فشل: $failed أنمي',
            style: const TextStyle(height: 1.6),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context), child: const Text('حسناً'))
          ],
        ),
      );
      return;
    }

    if (failedNames.isNotEmpty) {
      await showDialog(
        context: context,
        builder: (_) => AlertDialog(
          backgroundColor: const Color(0xFF1B1F28),
          title: const Row(children: [
            Icon(Icons.info_outline, color: Colors.amber),
            SizedBox(width: 8), Text('نتيجة التحميل')
          ]),
          content: SizedBox(
            width: double.maxFinite,
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('✅ نجح: $updated أنمي', style: const TextStyle(color: Colors.greenAccent)),
              Text('❌ فشل: $failed أنمي', style: const TextStyle(color: Colors.redAccent)),
              const SizedBox(height: 12),
              const Text('الأنميات التي لم يتم العثور عليها:', style: TextStyle(fontWeight: FontWeight.bold)),
              const SizedBox(height: 8),
              Flexible(
                child: SingleChildScrollView(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: failedNames.map((name) => Padding(
                    padding: const EdgeInsets.symmetric(vertical: 3),
                    child: Text('• $name', style: const TextStyle(color: Colors.white70, fontSize: 12)),
                  )).toList()),
                ),
              ),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context), child: const Text('حسناً'))
          ],
        ),
      );
    } else {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('✅ اكتمل بنجاح: $updated أنمي')));
    }
  }

  Future<void> _runAction({required Future<Map<String, dynamic>> Function() action}) async {
    if (bulkService.isRunning) return;
    try {
      final result = await action();
      if (mounted) await _showDownloadResult(result);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('حدث خطأ: $e')));
      }
    }
  }

  Future<void> _startBulkDownload() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: const Color(0xFF1B1F28),
        title: const Text('تحميل البيانات الكاملة'),
        content: const Text('سيقوم التطبيق بجلب جميع البيانات والصور والمواسم والشخصيات لكل الأنميات وحفظها محلياً.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('إلغاء')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: primaryColorNotifier.value),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('ابدأ التحميل'),
          ),
        ],
      ),
    );
    if (confirm != true || !mounted) return;
    await _runAction(action: () => bulkService.downloadAllData());
  }

  Future<void> _startSeasonsAndCharactersDownload() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: const Color(0xFF1B1F28),
        title: const Text('تحميل المواسم والشخصيات فقط'),
        content: const Text('سيقوم التطبيق بجلب المواسم والأفلام المرتبطة والشخصيات الرئيسية.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('إلغاء')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: primaryColorNotifier.value),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('ابدأ التحميل'),
          ),
        ],
      ),
    );
    if (confirm != true || !mounted) return;
    await _runAction(action: () => bulkService.downloadSeasonsAndCharactersOnly());
  }

  Future<void> _startSeasonsOnlyDownload() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: const Color(0xFF1B1F28),
        title: const Text('جلب المواسم والأفلام فقط'),
        content: const Text('سيجلب المواسم والأفلام المرتبطة بكل أنمي، دون المساس بالشخصيات.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('إلغاء')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: primaryColorNotifier.value),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('ابدأ'),
          ),
        ],
      ),
    );
    if (confirm != true || !mounted) return;
    await _runAction(action: () => bulkService.downloadSeasonsOnly());
  }

  Future<void> _startCharactersOnlyDownload() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: const Color(0xFF1B1F28),
        title: const Text('جلب شخصيات الأنمي فقط'),
        content: const Text('سيجلب شخصيات الأنمي الأصلي فقط، دون المساس بالمواسم.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('إلغاء')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: primaryColorNotifier.value),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('ابدأ'),
          ),
        ],
      ),
    );
    if (confirm != true || !mounted) return;
    await _runAction(action: () => bulkService.downloadCharactersOnly());
  }

  Future<void> _startImagesDownload() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: const Color(0xFF1B1F28),
        title: const Text('تحميل الصور المفقودة'),
        content: const Text('سيقوم التطبيق بتحميل جميع الصور غير المحفوظة.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('إلغاء')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: primaryColorNotifier.value),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('ابدأ'),
          ),
        ],
      ),
    );
    if (confirm != true || !mounted) return;
    await _runAction(action: () => bulkService.downloadImagesOnly());
  }

  Future<void> _startMissingImagesDownload() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: const Color(0xFF1B1F28),
        title: const Text('تنشيط صور الشخصيات والمواسم'),
        content: const Text('سيتحقق التطبيق من كل صورة (أغلفة + شخصيات) لكل الأنميات والمواسم.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('إلغاء')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: primaryColorNotifier.value),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('ابدأ'),
          ),
        ],
      ),
    );
    if (confirm != true || !mounted) return;
    await _runAction(action: () => bulkService.downloadAllMissingImages());
  }

  Future<void> _startScenesDownload() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: const Color(0xFF1B1F28),
        title: const Text('جلب صور الأنمي (ملصقات)'),
        content: const Text('سيقوم التطبيق بجلب جميع الصور الترويجية المتاحة لكل الأنمي.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('إلغاء')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: primaryColorNotifier.value),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('ابدأ'),
          ),
        ],
      ),
    );
    if (confirm != true || !mounted) return;
    await _runAction(action: () => bulkService.downloadAllScenes());
  }

  Future<void> _testNewsSource(String source) async {
    final name = source == 'anilist' ? 'AniList' : 'Kitsu';
    showDialog(context: context, barrierDismissible: false,
      builder: (_) => AlertDialog(
        backgroundColor: const Color(0xFF1B1F28),
        content: Row(children: [
          const CircularProgressIndicator(),
          const SizedBox(width: 16),
          Expanded(child: Text('جارٍ اختبار $name...')),
        ]),
      ));

    final error = await AnimeNewsService().testSource(source);
    if (!mounted) return;
    Navigator.pop(context);

    final ok = error == null;
    await showDialog(
      context: context,
      builder: (_) => AlertDialog(
        backgroundColor: const Color(0xFF1B1F28),
        title: Row(children: [
          Icon(ok ? Icons.check_circle : Icons.error, color: ok ? Colors.greenAccent : Colors.redAccent),
          const SizedBox(width: 8),
          Expanded(child: Text(ok ? '$name يعمل ✅' : '$name لا يستجيب ❌', style: const TextStyle(fontSize: 15))),
        ]),
        content: Text(
          ok ? 'المصدر $name يستجيب بشكل جيد ويمكن استخدامه لجلب الأخبار.' : 'سبب الفشل:\n$error',
          style: const TextStyle(height: 1.6),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('حسناً')),
        ],
      ),
    );
  }

  void _fetchAnimeNews() {
    final manager = NewsFetchManager();
    if (manager.isRunning) {
      Navigator.push(context, MaterialPageRoute(builder: (_) => const AnimeNewsScreen()));
      return;
    }
    manager.start();
    AppEvents.fire('news_fetch_started');
    Navigator.push(context, MaterialPageRoute(builder: (_) => const AnimeNewsScreen()));
  }

  Future<void> _clearAnimeNews() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF1B1F28),
        title: const Text('مسح الأخبار؟'),
        content: const Text('سيتم حذف كل الأخبار المحفوظة.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.redAccent),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('مسح'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    final count = await AnimeNewsService().clearNews();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('تم مسح $count أنمي')));
  }

  Future<void> _clearAllGenres() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: const Color(0xFF1B1F28),
        title: const Text('مسح جميع التصنيفات'),
        content: const Text('سيتم مسح التصنيفات من جميع الأنميات في مكتبتك. هل أنت متأكد؟'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('إلغاء')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: const Color(0xFFFF5A65)),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('مسح الكل'),
          ),
        ],
      ),
    );

    if (confirm != true || !mounted) return;
    final count = await apiService.clearAllGenres();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('تم مسح التصنيفات من $count أنمي.')));
  }

  void showAbout() {
    showAboutDialog(
      context: context,
      applicationName: 'ذاكرة الأوتاكو',
      applicationVersion: '1.0.0',
      applicationIcon: Icon(Icons.shield, color: primaryColorNotifier.value, size: 40),
      children: const [
        Text('مساحتك الشخصية لتسجيل الأنميات التي شاهدتها، وتقييماتك وشخصياتك المفضلة وذكرياتك التي لا تُنسى.'),
        SizedBox(height: 12),
        Text('مع تحياتي لكل أوتاكو يصنع ذكرياته الخاصة.'),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final primaryColor = primaryColorNotifier.value;

    return ValueListenableBuilder<BulkDownloadProgress?>(
      valueListenable: bulkService.progress,
      builder: (context, progress, _) {
        final isDownloading = bulkService.isRunning && progress != null && !progress.isCompleted;

        return ListView(
          padding: const EdgeInsets.all(18),
          children: [
            const Text('الإعدادات', style: TextStyle(fontSize: 28, fontWeight: FontWeight.w900)),
            const SizedBox(height: 7),
            const Text('تحكّم في تطبيقك وبياناتك.', style: TextStyle(color: Colors.white60)),
            const SizedBox(height: 20),
            Container(
              padding: const EdgeInsets.all(