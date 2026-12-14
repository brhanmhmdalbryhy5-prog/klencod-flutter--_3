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

  // 🆕 عدّاد التأشيرات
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

    // 🆕 تحميل عدد التأشيرات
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
      _continueHideCompleted =
          prefs.getBool('continue_hide_completed') ?? false;
      _continueSelectedIds =
          prefs.getStringList('continue_selected_ids') ?? [];

      _cinematicEnabled = prefs.getBool('anime_cinematic_enabled') ?? false;
      _autoCompressVideos = prefs.getBool('auto_compress_videos') ?? false;

      _newsSource = prefs.getString('anime_news_source') ?? 'anilist';

      // 🆕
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
      return a.watchedEpisodes > 0 &&
          (a.episodes == 0 || a.watchedEpisodes < a.episodes);
    }).toList();

    if (inProgress.isEmpty) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('لا توجد أنميات قيد المشاهدة حالياً.')),
      );
      return;
    }

    inProgress.sort((a, b) =>
        a.title.toLowerCase().compareTo(b.title.toLowerCase()));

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
            child: Column(
              children: [
                Row(children: [
                  TextButton(
                    onPressed: () => setSt(() {
                      selected.clear();
                      for (final a in inProgress) {
                        selected.add(a.id);
                      }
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
                        title: Text(
                            a.title.isEmpty ? 'بدون اسم' : a.title,
                            style: const TextStyle(fontSize: 13),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis),
                        subtitle: Text(
                            '${a.watchedEpisodes}/${a.episodes == 0 ? "?" : a.episodes}',
                            style: const TextStyle(fontSize: 11)),
                        value: selected.contains(a.id),
                        activeColor: primaryColorNotifier.value,
                        onChanged: (v) => setSt(() {
                          if (v == true) {
                            selected.add(a.id);
                          } else {
                            selected.remove(a.id);
                          }
                        }),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('إلغاء'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(ctx, []),
              child: const Text('تلقائي (الكل)',
                  style: TextStyle(color: Colors.cyan)),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                  backgroundColor: primaryColorNotifier.value),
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
          content: Text(result.isEmpty
              ? '✅ تم تفعيل العرض التلقائي'
              : '✅ تم حفظ ${result.length} أنمي'),
          backgroundColor: Colors.green,
        ),
      );
    }
  }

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
            child: Column(
              children: [
                Row(children: [
                  TextButton(
                    onPressed: () => setSt(() {
                      selected.clear();
                      for (final a in candidates) {
                        selected.add(a.id);
                      }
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
                        subtitle: Text(
                            '${a.watchedEpisodes}/${a.episodes == 0 ? "?" : a.episodes}',
                            style: const TextStyle(fontSize: 11)),
                        value: selected.contains(a.id),
                        activeColor: primaryColorNotifier.value,
                        onChanged: (v) => setSt(() {
                          if (v == true) {
                            selected.add(a.id);
                          } else {
                            selected.remove(a.id);
                          }
                        }),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('إلغاء'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                  backgroundColor: primaryColorNotifier.value),
              onPressed: selected.isEmpty
                  ? null
                  : () => Navigator.pop(ctx, selected.toList()),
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
        content: Text(
            'سيتم تحديد ${result.length} أنمي كمكتمل. هل تريد المتابعة؟'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
                backgroundColor: primaryColorNotifier.value),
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
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('حدث خطأ: $e')));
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
        boxShadow: [
          BoxShadow(
              color: color.withOpacity(0.15), blurRadius: 20, spreadRadius: 2),
        ],
      ),
      child: Theme(
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          initiallyExpanded: isExpanded,
          onExpansionChanged: (value) {
            setState(() {
              if (value) {
                _expandedSections.add(id);
              } else {
                _expandedSections.remove(id);
              }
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
          title: Text(
            title,
            style: TextStyle(
              fontWeight: FontWeight.bold,
              color: color,
              fontSize: 16,
            ),
          ),
          subtitle: Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              subtitle,
              style: const TextStyle(color: Colors.white54, fontSize: 11),
            ),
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
          content: const Text(
              'ستُستبدل قائمة الأنميات الحالية بالأنميات الموجودة في النسخة الاحتياطية.\n\nهل تريد المتابعة؟'),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(dialogContext, false),
                child: const Text('إلغاء')),
            ElevatedButton(
                style: ElevatedButton.styleFrom(
                    backgroundColor: primaryColorNotifier.value,
                    foregroundColor: Colors.white),
                onPressed: () => Navigator.pop(dialogContext, true),
                child: const Text('متابعة')),
          ],
        ),
      );
      if (confirmed != true || !mounted) return;
    }

    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => BackupProgressScreen(isRestore: restore),
      ),
    );
  }

  Future<void> _runLiteBackup({required bool restore}) async {
    if (restore) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          backgroundColor: const Color(0xFF1B1F28),
          title: const Text('استعادة النسخة الخفيفة'),
          content: const Text(
              'ستُستبدل بيانات الأنميات الحالية (الأغلفة والشخصيات).\nالفيديوهات والمشاهد والذكريات ستبقى كما هي.\n\nهل تريد المتابعة؟'),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('إلغاء')),
            ElevatedButton(
                style: ElevatedButton.styleFrom(
                    backgroundColor: primaryColorNotifier.value,
                    foregroundColor: Colors.white),
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('متابعة')),
          ],
        ),
      );
      if (ok != true || !mounted) return;
    }

    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => BackupProgressScreen(isRestore: restore),
      ),
    );
  }

  Future<void> _autoClassifyMovies() async {
    if (isClassifying) return;

    final animes = await storage.loadAnimes();
    final toCheck = animes.where((a) => a.parentId == null).toList();

    if (toCheck.isEmpty) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('مكتبتك فارغة.')),
      );
      return;
    }

    final confirm = await showDialog<bool>(
      context: context,
      builder: (dialog