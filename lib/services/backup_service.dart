import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive_io.dart' as ziplib;
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/anime.dart';
import '../models/anime_news.dart';
import 'anime_news_service.dart';
import 'storage_service.dart';

class _BackupCancelledException implements Exception {
  const _BackupCancelledException();
  @override
  String toString() => 'تم إلغاء العملية.';
}

class BackupProgress {
  final int currentFile;
  final int totalFiles;
  final int bytesProcessed;
  final int totalBytes;
  final String currentFileName;
  final String stage;
  final bool isRestore;
  final DateTime startTime;
  final bool isDone;
  final String? resultPath;
  final String? error;

  BackupProgress({
    required this.currentFile,
    required this.totalFiles,
    required this.bytesProcessed,
    required this.totalBytes,
    required this.currentFileName,
    required this.stage,
    required this.isRestore,
    required this.startTime,
    this.isDone = false,
    this.resultPath,
    this.error,
  });

  double get percentage =>
      totalFiles == 0 ? 0 : (currentFile / totalFiles).clamp(0.0, 1.0);

  Duration get elapsed => DateTime.now().difference(startTime);

  double get speedMBps {
    final secs = elapsed.inMilliseconds / 1000.0;
    if (secs <= 0) return 0;
    return (bytesProcessed / 1024 / 1024) / secs;
  }

  Duration get eta {
    if (currentFile == 0 || totalFiles == 0) return Duration.zero;
    final perFileMs = elapsed.inMilliseconds / currentFile;
    final remaining = (totalFiles - currentFile) * perFileMs;
    return Duration(milliseconds: remaining.toInt());
  }

  BackupProgress copyWith({
    int? currentFile,
    int? totalFiles,
    int? bytesProcessed,
    int? totalBytes,
    String? currentFileName,
    String? stage,
    bool? isDone,
    String? resultPath,
    String? error,
  }) {
    return BackupProgress(
      currentFile: currentFile ?? this.currentFile,
      totalFiles: totalFiles ?? this.totalFiles,
      bytesProcessed: bytesProcessed ?? this.bytesProcessed,
      totalBytes: totalBytes ?? this.totalBytes,
      currentFileName: currentFileName ?? this.currentFileName,
      stage: stage ?? this.stage,
      isRestore: isRestore,
      startTime: startTime,
      isDone: isDone ?? this.isDone,
      resultPath: resultPath ?? this.resultPath,
      error: error ?? this.error,
    );
  }
}

class BackupService {
  static const String characterPrefix = 'anime_character_image_';
  static const String _newsPrefsKey = 'anime_news_data';
  static const String _newsLastFetchKey = 'anime_news_last_fetch';

  static const List<String> _backupPrefsKeys = [
    // المظهر والألوان
    'isDarkMode',
    'auto_dark_mode',
    'primaryColorValue',
    'app_font',
    'title_color',
    // التحديث
    'auto_fetch_enabled',
    // استمر في المشاهدة
    'continue_layout',
    'continue_limit',
    'continue_sort',
    'continue_season_only',
    'continue_hide_completed',
    'continue_selected_ids',
    // المكتبة
    'anime_library_sort',
    'anime_library_view',
    'anime_swipe_enabled',
    'anime_cinematic_enabled',
    'auto_compress_videos',
    // الشخصية العائمة
    'manga_visible',
    'manga_auto_move',
    'manga_blink',
    'manga_size',
    'manga_hair_color',
    'manga_eye_color',
    'manga_skin_tone',
    'manga_face_shape',
    'manga_hair_style',
    // أخبار الأنمي
    'anime_news_source',
    // 🆕 جدول الحلقات الأسبوعي
    'weekly_schedule_cache',
    'weekly_schedule_cache_time',
  ];

  final ValueNotifier<BackupProgress?> progress = ValueNotifier(null);

  DateTime _startTime = DateTime.now();
  int _bytesProcessed = 0;
  int _totalBytes = 0;
  int _currentFile = 0;
  int _totalFiles = 0;
  String _stage = '';
  bool _isRestore = false;

  bool _cancelRequested = false;

  void cancel() {
    if (_cancelRequested) return;
    _cancelRequested = true;
    final current = progress.value;
    if (current != null && !current.isDone) {
      progress.value = current.copyWith(stage: 'جارٍ الإلغاء...');
    }
  }

  void _resetCancel() => _cancelRequested = false;

  void _checkCancelled() {
    if (_cancelRequested) {
      throw const _BackupCancelledException();
    }
  }

  // 🆕 مساعد: استرجاع كل مسارات الفيديو (يشمل videoPath القديم)
  List<String> _effectiveVideoPaths(Anime anime) {
    if (anime.videoPaths.isNotEmpty) return anime.videoPaths;
    if (anime.videoPath != null && anime.videoPath!.isNotEmpty) {
      return [anime.videoPath!];
    }
    return <String>[];
  }

  // ══════════════════════════════════════════════════════════════
  // 1️⃣ الإنشاء الكامل
  // ══════════════════════════════════════════════════════════════
  Future<String> createBackup() async {
    final tempDir = await getTemporaryDirectory();
    final ts = DateTime.now().millisecondsSinceEpoch;
    final tempZipPath = '${tempDir.path}/backup_$ts.zip';

    try {
      _resetCancel();
      _startTime = DateTime.now();
      _isRestore = false;
      _bytesProcessed = 0;
      _totalBytes = 0;
      _currentFile = 0;
      _totalFiles = 0;
      _stage = 'حساب الحجم...';

      progress.value = BackupProgress(
        currentFile: 0,
        totalFiles: 0,
        bytesProcessed: 0,
        totalBytes: 0,
        currentFileName: '',
        stage: _stage,
        isRestore: false,
        startTime: _startTime,
      );

      final animes = await StorageService().loadAnimes();
      final prefs = await SharedPreferences.getInstance();
      final appDir = await getApplicationDocumentsDirectory();
      final memDir = Directory('${appDir.path}/anime_memory_photos');

      final news = await AnimeNewsService().loadNews();
      final newsDir = Directory('${appDir.path}/anime_news_images');

      // ═══ حساب الحجم الإجمالي ═══
      _totalBytes = 0;
      _totalFiles = 0;

      for (final anime in animes) {
        _checkCancelled();
        if (anime.imagePath != null &&
            File(anime.imagePath!).existsSync()) {
          _totalBytes += await File(anime.imagePath!).length();
          _totalFiles++;
        }
        if (anime.backImagePath != null &&
            File(anime.backImagePath!).existsSync()) {
          _totalBytes += await File(anime.backImagePath!).length();
          _totalFiles++;
        }
        // 🆕 كل الفيديوهات
        for (final vp in _effectiveVideoPaths(anime)) {
          if (vp.isNotEmpty && File(vp).existsSync()) {
            _totalBytes += await File(vp).length();
            _totalFiles++;
          }
        }
        for (final c in anime.characters) {
          final p = c['imagePath'] as String?;
          if (p != null && File(p).existsSync()) {
            _totalBytes += await File(p).length();
            _totalFiles++;
          }
        }
        for (final s in anime.scenes) {
          final p = s['imagePath'] as String?;
          if (p != null && File(p).existsSync()) {
            _totalBytes += await File(p).length();
            _totalFiles++;
          }
        }
      }

      for (final key in prefs.getKeys()) {
        if (!key.startsWith(characterPrefix)) continue;
        final path = prefs.getString(key);
        if (path != null && path.isNotEmpty && File(path).existsSync()) {
          _totalBytes += await File(path).length();
          _totalFiles++;
        }
      }

      if (await memDir.exists()) {
        await for (final entity in memDir.list()) {
          if (entity is! File) continue;
          _totalBytes += await entity.length();
          _totalFiles++;
        }
      }

      if (news.isNotEmpty && await newsDir.exists()) {
        await for (final entity in newsDir.list()) {
          if (entity is! File) continue;
          _totalBytes += await entity.length();
          _totalFiles++;
        }
      }

      _totalFiles += 2;
      if (news.isNotEmpty) _totalFiles += 1;

      _checkCancelled();

      _stage = 'تجهيز ZIP...';
      progress.value = progress.value!.copyWith(
        stage: _stage,
        totalBytes: _totalBytes,
        totalFiles: _totalFiles,
      );

      final encoder = ziplib.ZipFileEncoder();
      encoder.create(tempZipPath);

      final coverAssets = <String, String>{};
      final backCoverAssets = <String, String>{};
      final characterAssets = <String, String>{};
      final videoAssets = <String, String>{};
      final addedNames = <String>{};

      Future<void> addFile(File f, String archiveName, String label) async {
        _checkCancelled();
        if (addedNames.contains(archiveName)) return;
        addedNames.add(archiveName);
        await encoder.addFile(f, archiveName);
        _currentFile++;
        _bytesProcessed += await f.length();
        progress.value = progress.value!.copyWith(
          currentFile: _currentFile,
          currentFileName: label,
          bytesProcessed: _bytesProcessed,
        );
      }

      final animeJson = <Map<String, dynamic>>[];

      for (var i = 0; i < animes.length; i++) {
        _checkCancelled();
        final anime = animes[i];
        final item = anime.toJson();

        if (anime.imagePath != null &&
            anime.imagePath!.isNotEmpty &&
            File(anime.imagePath!).existsSync()) {
          final asset = 'covers/cover_$i.${_extension(anime.imagePath!)}';
          await addFile(
              File(anime.imagePath!), asset, '${anime.title} — الغلاف');
          coverAssets[anime.id] = asset;
          item['imagePath'] = 'backup://$asset';
        } else {
          item['imagePath'] = null;
        }

        if (anime.backImagePath != null &&
            anime.backImagePath!.isNotEmpty &&
            File(anime.backImagePath!).existsSync()) {
          final asset =
              'covers/back_cover_$i.${_extension(anime.backImagePath!)}';
          await addFile(File(anime.backImagePath!), asset,
              '${anime.title} — الغلاف الخلفي');
          backCoverAssets[anime.id] = asset;
          item['backImagePath'] = 'backup://$asset';
        } else {
          item['backImagePath'] = null;
        }

        // 🆕 فيديوهات متعددة
        final updatedVideoPaths = <String>[];
        final effectivePaths = _effectiveVideoPaths(anime);
        for (var j = 0; j < effectivePaths.length; j++) {
          final p = effectivePaths[j];
          if (p.isNotEmpty && File(p).existsSync()) {
            final asset =
                'videos/video_${i}_$j.${_extension(p)}';
            await addFile(File(p), asset,
                '${anime.title} — فيديو ${j + 1}');
            updatedVideoPaths.add('backup://$asset');
            // مفتاح مركب للفيديوهات المتعددة
            videoAssets['${anime.id}_$j'] = asset;
          }
        }

        // ✅ للتوافقية القديمة: نحفظ أول فيديو تحت مفتاح anime.id أيضاً
        if (updatedVideoPaths.isNotEmpty) {
          item['videoPath'] = updatedVideoPaths.first;
          videoAssets[anime.id] =
              updatedVideoPaths.first.replaceFirst('backup://', '');
        } else {
          item['videoPath'] = null;
        }
        item['videoPaths'] = updatedVideoPaths;

        final updatedChars = <Map<String, dynamic>>[];
        for (var j = 0; j < anime.characters.length; j++) {
          final char = Map<String, dynamic>.from(anime.characters[j]);
          final p = char['imagePath'] as String?;
          if (p != null && p.isNotEmpty && File(p).existsSync()) {
            final asset = 'char_imgs/anime_${i}_char_$j.${_extension(p)}';
            await addFile(File(p), asset, '${anime.title} — شخصية');
            char['imagePath'] = 'backup://$asset';
          } else {
            char['imagePath'] = null;
          }
          updatedChars.add(char);
        }
        item['characters'] = updatedChars;

        final updatedScenes = <Map<String, dynamic>>[];
        for (var k = 0; k < anime.scenes.length; k++) {
          final scene = Map<String, dynamic>.from(anime.scenes[k]);
          final p = scene['imagePath'] as String?;
          if (p != null && p.isNotEmpty && File(p).existsSync()) {
            final asset = 'scenes/anime_${i}_scene_$k.${_extension(p)}';
            await addFile(File(p), asset, '${anime.title} — مشهد');
            scene['imagePath'] = 'backup://$asset';
          } else {
            scene['imagePath'] = null;
          }
          updatedScenes.add(scene);
        }
        item['scenes'] = updatedScenes;

        animeJson.add(item);
      }

      for (final key in prefs.getKeys()) {
        if (!key.startsWith(characterPrefix)) continue;
        final path = prefs.getString(key);
        if (path == null || path.isEmpty) continue;
        final file = File(path);
        if (!await file.exists()) continue;
        final asset =
            'characters/${Uri.encodeComponent(key)}.${_extension(path)}';
        await addFile(file, asset, 'صورة شخصية محفوظة');
        characterAssets[key] = asset;
      }

      if (await memDir.exists()) {
        await for (final entity in memDir.list()) {
          if (entity is! File) continue;
          final name = entity.uri.pathSegments.last;
          final asset = 'memories/${Uri.encodeComponent(name)}';
          await addFile(entity, asset, 'صورة ذكرى');
        }
      }

      if (news.isNotEmpty) {
        final newsAssets = <String, String>{};

        if (await newsDir.exists()) {
          await for (final entity in newsDir.list()) {
            if (entity is! File) continue;
            final fileName = entity.uri.pathSegments.last;
            final asset = 'news_images/${Uri.encodeComponent(fileName)}';
            await addFile(entity, asset, 'صورة خبر: $fileName');
            newsAssets[fileName] = asset;
          }
        }

        final newsJson = <Map<String, dynamic>>[];
        for (final n in news) {
          final j = n.toJson();
          if (n.imagePath != null && n.imagePath!.isNotEmpty) {
            final fileName =
                n.imagePath!.replaceAll('\\', '/').split('/').last;
            if (newsAssets.containsKey(fileName)) {
              j['imagePath'] = 'backup://${newsAssets[fileName]}';
            } else {
              j['imagePath'] = null;
            }
          }
          newsJson.add(j);
        }

        final newsFile = File('${tempDir.path}/news_$ts.json');
        await newsFile.writeAsString(jsonEncode(newsJson));
        await encoder.addFile(newsFile, 'anime_news.json');
        _currentFile++;
        progress.value = progress.value!.copyWith(
          currentFile: _currentFile,
          currentFileName: 'anime_news.json',
        );
        try { await newsFile.delete(); } catch (_) {}
      }

      final appSettings = <String, dynamic>{};
      for (final key in _backupPrefsKeys) {
        final value = prefs.get(key);
        if (value != null) {
          appSettings[key] = value;
        }
      }

      final metadata = {
        'format': 'anime_memory_backup',
        'version': 11, // 🆕 10 → 11
        'createdAt': DateTime.now().toIso8601String(),
        'coverAssets': coverAssets,
        'backCoverAssets': backCoverAssets,
        'characterAssets': characterAssets,
        'videoAssets': videoAssets,
        'includesNews': news.isNotEmpty,
        'appSettings': appSettings,
      };
      final metaFile = File('${tempDir.path}/metadata_$ts.json');
      await metaFile.writeAsString(jsonEncode(metadata));
      await encoder.addFile(metaFile, 'metadata.json');
      _currentFile++;
      progress.value = progress.value!.copyWith(
        currentFile: _currentFile,
        currentFileName: 'metadata.json',
      );

      final animeFile = File('${tempDir.path}/animes_$ts.json');
      await animeFile.writeAsString(jsonEncode(animeJson));
      await encoder.addFile(animeFile, 'animes.json');
      _currentFile++;
      progress.value = progress.value!.copyWith(
        currentFile: _currentFile,
        currentFileName: 'animes.json',
      );

      await encoder.close();

      try { await metaFile.delete(); } catch (_) {}
      try { await animeFile.delete(); } catch (_) {}

      _checkCancelled();

      _stage = 'اختيار مكان الحفظ...';
      progress.value = progress.value!.copyWith(stage: _stage);

      final saveResult = await _saveFileWithUserChoice(
          tempZipPath, 'anime_memory_backup_$ts.zip');

      try { await File(tempZipPath).delete(); } catch (_) {}

      if (saveResult == null) {
        progress.value = progress.value?.copyWith(
          isDone: true,
          error: 'تم إلغاء الحفظ.',
        );
        return 'تم إلغاء حفظ النسخة.';
      }

      if (saveResult == 'shared') {
        progress.value = BackupProgress(
          currentFile: _currentFile,
          totalFiles: _totalFiles,
          bytesProcessed: _bytesProcessed,
          totalBytes: _totalBytes,
          currentFileName: '',
          stage: 'اكتمل',
          isRestore: false,
          startTime: _startTime,
          isDone: true,
          resultPath: null,
        );
        return '✅ تم حفظ النسخة عبر المشاركة (اخترت المكان بنفسك).';
      }

      final finalSize = await File(saveResult).length();

      progress.value = BackupProgress(
        currentFile: _currentFile,
        totalFiles: _totalFiles,
        bytesProcessed: _bytesProcessed,
        totalBytes: _totalBytes,
        currentFileName: '',
        stage: 'اكتمل',
        isRestore: false,
        startTime: _startTime,
        isDone: true,
        resultPath: saveResult,
      );

      return '✅ تم حفظ النسخة (${_formatBytes(finalSize)})\n\n📍 المسار:\n$saveResult';
    } catch (e) {
      try { await File(tempZipPath).delete(); } catch (_) {}
      final msg = e is _BackupCancelledException
          ? 'تم إلغاء العملية.'
          : 'فشل الإنشاء: $e';
      progress.value = progress.value?.copyWith(isDone: true, error: msg);
      return msg;
    }
  }

  // ══════════════════════════════════════════════════════════════
  // 2️⃣ النسخة الخفيفة
  // ══════════════════════════════════════════════════════════════
  Future<String> createLiteBackup() async {
    final tempDir = await getTemporaryDirectory();
    final ts = DateTime.now().millisecondsSinceEpoch;
    final tempZipPath = '${tempDir.path}/lite_backup_$ts.zip';

    try {
      _resetCancel();
      _startTime = DateTime.now();
      _isRestore = false;
      _bytesProcessed = 0;
      _totalBytes = 0;
      _currentFile = 0;
      _totalFiles = 0;
      _stage = 'تجهيز النسخة الخفيفة...';

      progress.value = BackupProgress(
        currentFile: 0,
        totalFiles: 0,
        bytesProcessed: 0,
        totalBytes: 0,
        currentFileName: '',
        stage: _stage,
        isRestore: false,
        startTime: _startTime,
      );

      final animes = await StorageService().loadAnimes();
      final prefs = await SharedPreferences.getInstance();

      _totalBytes = 0;
      _totalFiles = 0;

      for (final anime in animes) {
        _checkCancelled();
        if (anime.imagePath != null &&
            File(anime.imagePath!).existsSync()) {
          _totalBytes += await File(anime.imagePath!).length();
          _totalFiles++;
        }
        if (anime.backImagePath != null &&
            File(anime.backImagePath!).existsSync()) {
          _totalBytes += await File(anime.backImagePath!).length();
          _totalFiles++;
        }
        for (final c in anime.characters) {
          final p = c['imagePath'] as String?;
          if (p != null && File(p).existsSync()) {
            _totalBytes += await File(p).length();
            _totalFiles++;
          }
        }
      }

      _totalFiles += 2;

      _checkCancelled();

      progress.value = progress.value!.copyWith(
        totalBytes: _totalBytes,
        totalFiles: _totalFiles,
      );

      final encoder = ziplib.ZipFileEncoder();
      encoder.create(tempZipPath);

      final coverAssets = <String, String>{};
      final backCoverAssets = <String, String>{};
      final addedNames = <String>{};

      Future<void> addFile(File f, String archiveName, String label) async {
        _checkCancelled();
        if (addedNames.contains(archiveName)) return;
        addedNames.add(archiveName);
        await encoder.addFile(f, archiveName);
        _currentFile++;
        _bytesProcessed += await f.length();
        progress.value = progress.value!.copyWith(
          currentFile: _currentFile,
          currentFileName: label,
          bytesProcessed: _bytesProcessed,
        );
      }

      final animeJson = <Map<String, dynamic>>[];

      for (var i = 0; i < animes.length; i++) {
        _checkCancelled();
        final anime = animes[i];
        final item = anime.toJson();

        if (anime.imagePath != null &&
            anime.imagePath!.isNotEmpty &&
            File(anime.imagePath!).existsSync()) {
          final asset = 'covers/cover_$i.${_extension(anime.imagePath!)}';
          await addFile(
              File(anime.imagePath!), asset, '${anime.title} — الغلاف');
          coverAssets[anime.id] = asset;
          item['imagePath'] = 'backup://$asset';
        } else {
          item['imagePath'] = null;
        }

        if (anime.backImagePath != null &&
            anime.backImagePath!.isNotEmpty &&
            File(anime.backImagePath!).existsSync()) {
          final asset =
              'covers/back_cover_$i.${_extension(anime.backImagePath!)}';
          await addFile(File(anime.backImagePath!), asset,
              '${anime.title} — الغلاف الخلفي');
          backCoverAssets[anime.id] = asset;
          item['backImagePath'] = 'backup://$asset';
        } else {
          item['backImagePath'] = null;
        }

        final updatedChars = <Map<String, dynamic>>[];
        for (var j = 0; j < anime.characters.length; j++) {
          final char = Map<String, dynamic>.from(anime.characters[j]);
          final p = char['imagePath'] as String?;
          if (p != null && p.isNotEmpty && File(p).existsSync()) {
            final asset = 'char_imgs/anime_${i}_char_$j.${_extension(p)}';
            await addFile(File(p), asset, '${anime.title} — شخصية');
            char['imagePath'] = 'backup://$asset';
          } else {
            char['imagePath'] = null;
          }
          updatedChars.add(char);
        }
        item['characters'] = updatedChars;

        // 🆕 النسخة الخفيفة لا تحفظ فيديوهات
        item['videoPath'] = null;
        item['videoPaths'] = <String>[]; // 🆕
        item['scenes'] = <Map<String, dynamic>>[];

        animeJson.add(item);
      }

      final appSettings = <String, dynamic>{};
      for (final key in _backupPrefsKeys) {
        final value = prefs.get(key);
        if (value != null) {
          appSettings[key] = value;
        }
      }

      final metadata = {
        'format': 'anime_memory_lite_backup',
        'version': 3, // 🆕 2 → 3
        'createdAt': DateTime.now().toIso8601String(),
        'coverAssets': coverAssets,
        'backCoverAssets': backCoverAssets,
        'appSettings': appSettings,
      };

      final metaFile = File('${tempDir.path}/lite_meta_$ts.json');
      await metaFile.writeAsString(jsonEncode(metadata));
      await encoder.addFile(metaFile, 'metadata.json');
      _currentFile++;
      progress.value = progress.value!.copyWith(
        currentFile: _currentFile,
        currentFileName: 'metadata.json',
      );

      final animeFile = File('${tempDir.path}/lite_animes_$ts.json');
      await animeFile.writeAsString(jsonEncode(animeJson));
      await encoder.addFile(animeFile, 'animes.json');
      _currentFile++;
      progress.value = progress.value!.copyWith(
        currentFile: _currentFile,
        currentFileName: 'animes.json',
      );

      await encoder.close();

      try { await metaFile.delete(); } catch (_) {}
      try { await animeFile.delete(); } catch (_) {}

      _checkCancelled();

      _stage = 'اختيار مكان الحفظ...';
      progress.value = progress.value!.copyWith(stage: _stage);

      final saveResult = await _saveFileWithUserChoice(
          tempZipPath, 'anime_memory_lite_backup_$ts.zip');

      try { await File(tempZipPath).delete(); } catch (_) {}

      if (saveResult == null) {
        progress.value = progress.value?.copyWith(
          isDone: true,
          error: 'تم إلغاء الحفظ.',
        );
        return 'تم إلغاء حفظ النسخة الخفيفة.';
      }

      if (saveResult == 'shared') {
        progress.value = progress.value?.copyWith(isDone: true);
        return '✅ تم حفظ النسخة الخفيفة عبر المشاركة.';
      }

      final finalSize = await File(saveResult).length();
      progress.value = BackupProgress(
        currentFile: _currentFile,
        totalFiles: _totalFiles,
        bytesProcessed: _bytesProcessed,
        totalBytes: _totalBytes,
        currentFileName: '',
        stage: 'اكتمل',
        isRestore: false,
        startTime: _startTime,
        isDone: true,
        resultPath: saveResult,
      );
      return '✅ تم حفظ النسخة الخفيفة (${_formatBytes(finalSize)})\n\n📍 المسار:\n$saveResult';
    } catch (e) {
      try { await File(tempZipPath).delete(); } catch (_) {}
      final msg = e is _BackupCancelledException
          ? 'تم إلغاء العملية.'
          : 'فشل الإنشاء: $e';
      progress.value = progress.value?.copyWith(isDone: true, error: msg);
      return msg;
    }
  }

  // ══════════════════════════════════════════════════════════════
  // 3️⃣ الاستعادة الكاملة
  // ══════════════════════════════════════════════════════════════
  Future<String> restoreBackup() async {
    final createdFiles = <File>[];

    try {
      final selection = await FilePicker.platform.pickFiles(
        dialogTitle: 'اختر نسخة ذاكرة الأوتاكو',
        type: FileType.custom,
        allowedExtensions: ['zip'],
        withData: false,
      );
      if (selection == null || selection.files.isEmpty) {
        return 'تم إلغاء الاستعادة.';
      }

      final sourcePath = selection.files.single.path;
      if (sourcePath == null) return 'تعذر الوصول للملف.';
      if (!await File(sourcePath).exists()) return 'الملف غير موجود.';

      _resetCancel();
      _startTime = DateTime.now();
      _isRestore = true;
      _bytesProcessed = 0;
      _currentFile = 0;
      _stage = 'فتح الملف...';

      progress.value = BackupProgress(
        currentFile: 0,
        totalFiles: 0,
        bytesProcessed: 0,
        totalBytes: 0,
        currentFileName: '',
        stage: _stage,
        isRestore: true,
        startTime: _startTime,
      );

      final inputStream = ziplib.InputFileStream(sourcePath);
      final archive = ziplib.ZipDecoder().decodeStream(inputStream);

      _totalFiles = archive.length;
      _stage = 'الاستخراج...';
      progress.value = progress.value!.copyWith(
        stage: _stage,
        totalFiles: _totalFiles,
      );

      final appDir = await getApplicationDocumentsDirectory();
      final coversDir = Directory('${appDir.path}/anime_images');
      final videosDir = Directory('${appDir.path}/anime_videos');
      final charsDir = Directory('${appDir.path}/anime_characters');
      final charImgsDir = Directory('${appDir.path}/character_images');
      final scenesDir = Directory('${appDir.path}/anime_scenes');
      final memDir = Directory('${appDir.path}/anime_memory_photos');
      final newsDir = Directory('${appDir.path}/anime_news_images');
      await coversDir.create(recursive: true);
      await videosDir.create(recursive: true);
      await charsDir.create(recursive: true);
      await charImgsDir.create(recursive: true);
      await scenesDir.create(recursive: true);
      await memDir.create(recursive: true);
      await newsDir.create(recursive: true);

      final restoredPaths = <String, String>{};
      Map<String, dynamic>? metadata;
      List<dynamic>? animeList;
      List<dynamic>? newsList;
      final ts = DateTime.now().millisecondsSinceEpoch;
      int fileIndex = 0;

      for (final file in archive) {
        _checkCancelled();
        if (!file.isFile) continue;
        final name = file.name.replaceAll('\\', '/');

        if (name == 'metadata.json' ||
            name == 'animes.json' ||
            name == 'anime_news.json') {
          final content = file.content;
          Uint8List? bytes;
          if (content is Uint8List) bytes = content;
          if (content is List<int> && bytes == null) {
            bytes = Uint8List.fromList(content);
          }
          if (bytes != null) {
            if (name == 'metadata.json') {
              metadata = jsonDecode(utf8.decode(bytes));
            } else if (name == 'animes.json') {
              animeList = jsonDecode(utf8.decode(bytes));
            } else if (name == 'anime_news.json') {
              newsList = jsonDecode(utf8.decode(bytes));
            }
          }
          _currentFile++;
          progress.value = progress.value!.copyWith(
            currentFile: _currentFile,
            currentFileName: name,
          );
          continue;
        }

        fileIndex++;

        String? targetPath;
        String label = 'استعادة ملف';
        final ext = _extension(name);
        final unique = '${ts}_$fileIndex';

        if (name.startsWith('covers/')) {
          targetPath = '${coversDir.path}/cover_$unique.$ext';
          label = 'غلاف';
        } else if (name.startsWith('videos/')) {
          targetPath = '${videosDir.path}/video_$unique.$ext';
          label = 'فيديو';
        } else if (name.startsWith('char_imgs/')) {
          targetPath = '${charImgsDir.path}/char_$unique.$ext';
          label = 'شخصية';
        } else if (name.startsWith('characters/')) {
          targetPath = '${charsDir.path}/saved_char_$unique.$ext';
          label = 'شخصية';
        } else if (name.startsWith('scenes/')) {
          targetPath = '${scenesDir.path}/scene_$unique.$ext';
          label = 'مشهد';
        } else if (name.startsWith('memories/')) {
          targetPath = '${memDir.path}/memory_$unique.$ext';
          label = 'ذكرى';
        } else if (name.startsWith('news_images/')) {
          targetPath = '${newsDir.path}/news_$unique.$ext';
          label = 'صورة خبر';
        }

        if (targetPath != null) {
          final outputStream = ziplib.OutputFileStream(targetPath);
          file.writeContent(outputStream);
          await outputStream.close();
          restoredPaths[name] = targetPath;
          createdFiles.add(File(targetPath));
          _currentFile++;
          _bytesProcessed += file.size;
          progress.value = progress.value!.copyWith(
            currentFile: _currentFile,
            currentFileName: label,
            bytesProcessed: _bytesProcessed,
          );
        }
      }

      inputStream.close();

      if (metadata == null || animeList == null) {
        await _cleanup(createdFiles);
        progress.value = progress.value?.copyWith(
            isDone: true, error: 'النسخة غير مكتملة.');
        return 'النسخة غير مكتملة.';
      }

      _stage = 'ربط البيانات...';
      progress.value = progress.value!.copyWith(stage: _stage);

      final animes = animeList
          .map((e) => Anime.fromJson(Map<String, dynamic>.from(e)))
          .toList();
      final coverAssets =
          Map<String, dynamic>.from(metadata['coverAssets'] ?? {});
      final backCoverAssets =
          Map<String, dynamic>.from(metadata['backCoverAssets'] ?? {});
      final characterAssets =
          Map<String, dynamic>.from(metadata['characterAssets'] ?? {});
      final videoAssets =
          Map<String, dynamic>.from(metadata['videoAssets'] ?? {});

      for (final anime in animes) {
        final c = coverAssets[anime.id];
        if (c is String && restoredPaths.containsKey(c)) {
          anime.imagePath = restoredPaths[c];
        }
        final bc = backCoverAssets[anime.id];
        if (bc is String && restoredPaths.containsKey(bc)) {
          anime.backImagePath = restoredPaths[bc];
        }

        // 🆕 استعادة الفيديوهات المتعددة
        final restoredVideoPaths = <String>[];
        for (int j = 0; j < 100; j++) {
          final asset = videoAssets['${anime.id}_$j'];
          if (asset is String && restoredPaths.containsKey(asset)) {
            restoredVideoPaths.add(restoredPaths[asset]!);
          } else {
            break;
          }
        }

        if (restoredVideoPaths.isNotEmpty) {
          anime.videoPaths = restoredVideoPaths;
          anime.videoPath = restoredVideoPaths.first;
        } else {
          // ✅ للتوافقية القديمة: فيديو واحد
          final v = videoAssets[anime.id];
          if (v is String && restoredPaths.containsKey(v)) {
            anime.videoPath = restoredPaths[v];
            anime.videoPaths = [anime.videoPath!];
          } else {
            anime.videoPath = null;
            anime.videoPaths = [];
          }
        }

        for (final ch in anime.characters) {
          final p = ch['imagePath'] as String?;
          if (p != null && p.startsWith('backup://')) {
            final k = p.replaceFirst('backup://', '');
            if (restoredPaths.containsKey(k)) {
              ch['imagePath'] = restoredPaths[k];
            }
          }
        }
        for (final sc in anime.scenes) {
          final p = sc['imagePath'] as String?;
          if (p != null && p.startsWith('backup://')) {
            final k = p.replaceFirst('backup://', '');
            if (restoredPaths.containsKey(k)) {
              sc['imagePath'] = restoredPaths[k];
            }
          }
        }
      }

      final saved = await StorageService().saveAnimes(animes);
      if (!saved) {
        await _cleanup(createdFiles);
        progress.value = progress.value?.copyWith(
            isDone: true, error: 'تعذر حفظ البيانات.');
        return 'تعذر حفظ البيانات.';
      }

      final prefs = await SharedPreferences.getInstance();
      for (final key in prefs.getKeys().toList()) {
        if (key.startsWith(characterPrefix)) await prefs.remove(key);
      }
      for (final entry in characterAssets.entries) {
        final p = restoredPaths[entry.value as String];
        if (p != null) await prefs.setString(entry.key, p);
      }

      int restoredNewsCount = 0;
      if (newsList != null && newsList.isNotEmpty) {
        final restoredNews = <AnimeNews>[];
        for (final n in newsList) {
          try {
            final j = Map<String, dynamic>.from(n as Map);
            final p = j['imagePath'] as String?;
            if (p != null && p.startsWith('backup://')) {
              final k = p.replaceFirst('backup://', '');
              if (restoredPaths.containsKey(k)) {
                j['imagePath'] = restoredPaths[k];
              } else {
                j['imagePath'] = null;
              }
            }
            restoredNews.add(AnimeNews.fromJson(j));
          } catch (_) {}
        }

        if (restoredNews.isNotEmpty) {
          await prefs.setString(
            _newsPrefsKey,
            jsonEncode(restoredNews.map((n) => n.toJson()).toList()),
          );
          await prefs.setString(
            _newsLastFetchKey,
            DateTime.now().toIso8601String(),
          );
          restoredNewsCount = restoredNews.length;
        }
      }

      int restoredSettingsCount = 0;
      final appSettings = metadata['appSettings'];
      if (appSettings is Map) {
        for (final entry in appSettings.entries) {
          final key = entry.key.toString();
          final value = entry.value;
          try {
            if (value is bool) {
              await prefs.setBool(key, value);
            } else if (value is int) {
              await prefs.setInt(key, value);
            } else if (value is double) {
              await prefs.setDouble(key, value);
            } else if (value is String) {
              await prefs.setString(key, value);
            } else if (value is List) {
              await prefs.setStringList(
                  key, value.map((e) => e.toString()).toList());
            }
            restoredSettingsCount++;
          } catch (_) {}
        }
      }

      progress.value = BackupProgress(
        currentFile: _totalFiles,
        totalFiles: _totalFiles,
        bytesProcessed: _bytesProcessed,
        totalBytes: _bytesProcessed,
        currentFileName: '',
        stage: 'اكتمل',
        isRestore: true,
        startTime: _startTime,
        isDone: true,
        resultPath: null,
      );

      final newsMsg = restoredNewsCount > 0 ? ' + $restoredNewsCount خبر' : '';
      final settingsMsg = restoredSettingsCount > 0
          ? ' + $restoredSettingsCount إعداد'
          : '';
      return '✅ تمت استعادة ${animes.length} عمل$newsMsg$settingsMsg بنجاح.';
    } catch (e) {
      await _cleanup(createdFiles);
      final msg = e is _BackupCancelledException
          ? 'تم إلغاء العملية.'
          : 'فشلت الاستعادة: $e';
      progress.value = progress.value?.copyWith(isDone: true, error: msg);
      return msg;
    }
  }

  // ══════════════════════════════════════════════════════════════
  // 4️⃣ الاستعادة الخفيفة
  // ══════════════════════════════════════════════════════════════
  Future<String> restoreLiteBackup() async {
    final createdFiles = <File>[];

    try {
      final selection = await FilePicker.platform.pickFiles(
        dialogTitle: 'اختر النسخة الخفيفة',
        type: FileType.custom,
        allowedExtensions: ['zip'],
        withData: false,
      );
      if (selection == null || selection.files.isEmpty) {
        return 'تم إلغاء الاستعادة.';
      }

      final sourcePath = selection.files.single.path;
      if (sourcePath == null) return 'تعذر الوصول للملف.';
      if (!await File(sourcePath).exists()) return 'الملف غير موجود.';

      _resetCancel();
      _startTime = DateTime.now();
      _isRestore = true;
      _bytesProcessed = 0;
      _currentFile = 0;
      _stage = 'فتح الملف...';

      progress.value = BackupProgress(
        currentFile: 0,
        totalFiles: 0,
        bytesProcessed: 0,
        totalBytes: 0,
        currentFileName: '',
        stage: _stage,
        isRestore: true,
        startTime: _startTime,
      );

      final inputStream = ziplib.InputFileStream(sourcePath);
      final archive = ziplib.ZipDecoder().decodeStream(inputStream);

      _totalFiles = archive.length;
      _stage = 'الاستخراج...';
      progress.value = progress.value!.copyWith(
        stage: _stage,
        totalFiles: _totalFiles,
      );

      final appDir = await getApplicationDocumentsDirectory();
      final coversDir = Directory('${appDir.path}/anime_images');
      final charImgsDir = Directory('${appDir.path}/character_images');
      await coversDir.create(recursive: true);
      await charImgsDir.create(recursive: true);

      final restoredPaths = <String, String>{};
      Map<String, dynamic>? metadata;
      List<dynamic>? animeList;
      final ts = DateTime.now().millisecondsSinceEpoch;
      int fileIndex = 0;

      for (final file in archive) {
        _checkCancelled();
        if (!file.isFile) continue;
        final name = file.name.replaceAll('\\', '/');

        if (name == 'metadata.json' || name == 'animes.json') {
          final content = file.content;
          Uint8List? bytes;
          if (content is Uint8List) bytes = content;
          if (content is List<int> && bytes == null) {
            bytes = Uint8List.fromList(content);
          }
          if (bytes != null) {
            if (name == 'metadata.json') {
              metadata = jsonDecode(utf8.decode(bytes));
            } else {
              animeList = jsonDecode(utf8.decode(bytes));
            }
          }
          _currentFile++;
          progress.value = progress.value!.copyWith(
            currentFile: _currentFile,
            currentFileName: name,
          );
          continue;
        }

        fileIndex++;

        String? targetPath;
        String label = 'استعادة ملف';
        final ext = _extension(name);
        final unique = '${ts}_$fileIndex';

        if (name.startsWith('covers/')) {
          targetPath = '${coversDir.path}/lite_cover_$unique.$ext';
          label = 'غلاف';
        } else if (name.startsWith('char_imgs/')) {
          targetPath = '${charImgsDir.path}/lite_char_$unique.$ext';
          label = 'شخصية';
        }

        if (targetPath != null) {
          final outputStream = ziplib.OutputFileStream(targetPath);
          file.writeContent(outputStream);
          await outputStream.close();
          restoredPaths[name] = targetPath;
          createdFiles.add(File(targetPath));
          _currentFile++;
          _bytesProcessed += file.size;
          progress.value = progress.value!.copyWith(
            currentFile: _currentFile,
            currentFileName: label,
            bytesProcessed: _bytesProcessed,
          );
        }
      }

      inputStream.close();

      if (metadata == null || animeList == null) {
        await _cleanup(createdFiles);
        progress.value = progress.value?.copyWith(
            isDone: true, error: 'النسخة غير مكتملة.');
        return 'النسخة غير مكتملة.';
      }

      _stage = 'ربط البيانات...';
      progress.value = progress.value!.copyWith(stage: _stage);

      final animes = animeList
          .map((e) => Anime.fromJson(Map<String, dynamic>.from(e)))
          .toList();
      final coverAssets =
          Map<String, dynamic>.from(metadata['coverAssets'] ?? {});
      final backCoverAssets =
          Map<String, dynamic>.from(metadata['backCoverAssets'] ?? {});

      for (final anime in animes) {
        final c = coverAssets[anime.id];
        if (c is String && restoredPaths.containsKey(c)) {
          anime.imagePath = restoredPaths[c];
        }
        final bc = backCoverAssets[anime.id];
        if (bc is String && restoredPaths.containsKey(bc)) {
          anime.backImagePath = restoredPaths[bc];
        }
        for (final ch in anime.characters) {
          final p = ch['imagePath'] as String?;
          if (p != null && p.startsWith('backup://')) {
            final k = p.replaceFirst('backup://', '');
            if (restoredPaths.containsKey(k)) {
              ch['imagePath'] = restoredPaths[k];
            }
          }
        }
      }

      final saved = await StorageService().saveAnimes(animes);
      if (!saved) {
        await _cleanup(createdFiles);
        progress.value = progress.value?.copyWith(
            isDone: true, error: 'تعذر حفظ البيانات.');
        return 'تعذر حفظ البيانات.';
      }

      final prefs = await SharedPreferences.getInstance();
      int restoredSettingsCount = 0;
      final appSettings = metadata['appSettings'];
      if (appSettings is Map) {
        for (final entry in appSettings.entries) {
          final key = entry.key.toString();
          final value = entry.value;
          try {
            if (value is bool) {
              await prefs.setBool(key, value);
            } else if (value is int) {
              await prefs.setInt(key, value);
            } else if (value is double) {
              await prefs.setDouble(key, value);
            } else if (value is String) {
              await prefs.setString(key, value);
            } else if (value is List) {
              await prefs.setStringList(
                  key, value.map((e) => e.toString()).toList());
            }
            restoredSettingsCount++;
          } catch (_) {}
        }
      }

      progress.value = progress.value?.copyWith(
        currentFile: _totalFiles,
        totalFiles: _totalFiles,
        stage: 'اكتمل',
        isDone: true,
      );

      final settingsMsg = restoredSettingsCount > 0
          ? ' + $restoredSettingsCount إعداد'
          : '';
      return '✅ تمت استعادة النسخة الخفيفة بنجاح$settingsMsg.';
    } catch (e) {
      await _cleanup(createdFiles);
      final msg = e is _BackupCancelledException
          ? 'تم إلغاء العملية.'
          : 'فشلت الاستعادة: $e';
      progress.value = progress.value?.copyWith(isDone: true, error: msg);
      return msg;
    }
  }

  Future<String?> _saveFileWithUserChoice(
      String tempPath, String fileName) async {
    try {
      final selectedDir = await FilePicker.platform.getDirectoryPath(
        dialogTitle: 'اختر مجلداً لحفظ النسخة الاحتياطية',
      );

      if (selectedDir == null) return null;

      final targetPath = '$selectedDir/$fileName';
      await File(tempPath).copy(targetPath);

      final target = File(targetPath);
      if (await target.exists() && await target.length() > 0) {
        return targetPath;
      }

      return null;
    } catch (e) {}

    try {
      final result = await Share.shareXFiles(
        [XFile(tempPath)],
        subject: 'نسخة ذاكرة الأوتاكو الاحتياطية',
        text: 'احفظ هذه النسخة في التنزيلات أو Google Drive',
      );

      if (result.status == ShareResultStatus.dismissed) return null;
      return 'shared';
    } catch (_) {
      try {
        final appDir = await getApplicationDocumentsDirectory();
        final folder = Directory('${appDir.path}/backups');
        if (!await folder.exists()) await folder.create(recursive: true);
        final targetPath = '${folder.path}/$fileName';
        await File(tempPath).copy(targetPath);
        return targetPath;
      } catch (_) {
        return null;
      }
    }
  }

  String _formatBytes(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    if (bytes < 1024 * 1024 * 1024) {
      return '${(bytes / 1024 / 1024).toStringAsFixed(1)} MB';
    }
    return '${(bytes / 1024 / 1024 / 1024).toStringAsFixed(2)} GB';
  }

  Future<void> _cleanup(List<File> files) async {
    for (final f in files) {
      try {
        if (await f.exists()) await f.delete();
      } catch (_) {}
    }
  }

  String _extension(String path) {
    final name = path.replaceAll('\\', '/').split('/').last;
    final dot = name.lastIndexOf('.');
    if (dot < 0 || dot == name.length - 1) return 'bin';
    final ext = name.substring(dot + 1).toLowerCase();
    return RegExp(r'^[a-z0-9]{1,8}$').hasMatch(ext) ? ext : 'bin';
  }

  String _sanitize(String name) =>
      name.replaceAll(RegExp(r'[^a-zA-Z0-9._-]'), '_');
}