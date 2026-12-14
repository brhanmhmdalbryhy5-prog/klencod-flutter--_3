import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import '../models/anime.dart';
import 'storage_service.dart';
import 'image_service.dart';

class AnimeApiService {
  final StorageService _storage = StorageService();

  // ══════════════════════════════════════════════════════════════
  // 🆕 جلب البيانات — يدعم الأنمي والمانغا
  // mediaType: 'anime' (افتراضي) أو 'manga'
  // ══════════════════════════════════════════════════════════════
  Future<Map<String, dynamic>> fetchAnimeData(
    String animeTitle, {
    bool downloadImages = false,
    bool skipTranslation = false,
    String mediaType = 'anime', // 🆕
  }) async {
    final isManga = mediaType == 'manga';
    final emptyReturn = {
      'genres': <String>[], 'summary': '', 'episodes': 0,
      'chapters': 0, 'volumes': 0,
      'globalRating': null, 'releaseYear': null,
      'imageUrl': null, 'imagePath': null,
      'subAnimes': [], 'characters': [], 'studios': null,
      'format': null, 'idMal': null,
    };
    if (animeTitle.trim().isEmpty) return emptyReturn;

    for (int attempt = 1; attempt <= 3; attempt++) {
      try {
        const String url = 'https://graphql.anilist.co';
        final String query = '''
          query (\$search: String, \$type: MediaType) {
            Page(perPage: 1) {
              media(search: \$search, type: \$type) {
                id
                idMal
                type
                format
                genres
                description
                episodes
                chapters
                volumes
                averageScore
                startDate { year }
                coverImage { large }
                studios(isMain: true) { nodes { name } }
                characters(sort: [ROLE, RELEVANCE, ID], perPage: 8) {
                  nodes { name { full } image { large } }
                }
                relations {
                  edges {
                    relationType
                    node {
                      id
                      idMal
                      type
                      title { romaji english }
                      description
                      episodes
                      chapters
                      volumes
                      averageScore
                      startDate { year }
                      genres
                      coverImage { large }
                      format
                      characters(sort: [ROLE, RELEVANCE, ID], perPage: 6) {
                        nodes { name { full } image { large } }
                      }
                    }
                  }
                }
              }
            }
          }
        ''';

        final response = await http.post(
          Uri.parse(url),
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode({
            'query': query,
            'variables': {
              'search': animeTitle.trim(),
              'type': isManga ? 'MANGA' : 'ANIME',
            },
          }),
        ).timeout(const Duration(seconds: 20));

        if (response.statusCode == 200) {
          final data = jsonDecode(response.body);
          final mediaList = data['data']?['Page']?['media'] as List?;

          if (mediaList != null && mediaList.isNotEmpty) {
            final media = mediaList[0];
            final List<String> rawGenres = (media['genres'] as List?)
                    ?.map((e) => e.toString())
                    .toList() ??
                [];
            bool hasAdultContent =
                rawGenres.any((g) => g == 'Ecchi' || g == 'Hentai');
            List<String> translatedGenres = rawGenres
                .where((g) => g != 'Ecchi' && g != 'Hentai')
                .map((g) => _translateGenre(g))
                .toList();

            // 🆕 المانغا: chapters → episodes (حتى تُحفظ في الحقل نفسه)
            final int chapters = (media['chapters'] as int?) ?? 0;
            final int volumes = (media['volumes'] as int?) ?? 0;
            final int episodes = isManga
                ? chapters
                : ((media['episodes'] as int?) ?? 0);

            final int? averageScore = media['averageScore'] as int?;
            final double? globalRating =
                averageScore != null ? averageScore / 10.0 : null;
            final int? releaseYear = media['startDate']?['year'] as int?;
            final String? imageUrl =
                media['coverImage']?['large'] as String?;
            final String? format = media['format'] as String?;
            final int? idMal = (media['idMal'] as num?)?.toInt();

            String? studios;
            final studiosList = media['studios']?['nodes'] as List?;
            if (studiosList != null && studiosList.isNotEmpty) {
              studios = studiosList
                  .map((s) => s['name'].toString())
                  .join('، ');
            }

            List<Map<String, dynamic>> characters = [];
            final charList = media['characters']?['nodes'] as List?;
            if (charList != null) {
              for (var c in charList) {
                final name = c['name']?['full'] ?? 'غير معروف';
                final imgUrl = c['image']?['large'] ?? '';
                String? charImagePath;
                if (downloadImages && imgUrl.toString().isNotEmpty) {
                  charImagePath = await ImageService.downloadImage(
                      imgUrl.toString(),
                      prefix: 'char');
                }
                characters.add({
                  'name': name,
                  'imageUrl': imgUrl,
                  'imagePath': charImagePath,
                });
              }
            }

            String summary = '';
            if (!hasAdultContent) {
              summary = media['description']?.toString() ?? '';
              summary = summary.replaceAll(RegExp(r'<[^>]*>'), '');
              if (summary.isNotEmpty && !skipTranslation) {
                summary = await _translateToArabic(summary);
              }
            }

            // 🆕 العلاقات — فلترة حسب النوع
            List<Map<String, dynamic>> subAnimes = [];
            final relations = media['relations']?['edges'] as List?;
            if (relations != null) {
              for (var edge in relations) {
                final relationType = edge['relationType'];
                final node = edge['node'];
                final subType = node['type']?.toString() ?? '';
                final subFormat = node['format'];

                bool include = false;
                if (isManga) {
                  // للمانغا: أي عمل من نوع MANGA (يشمل ONE_SHOT/NOVEL)
                  include = subType == 'MANGA';
                } else {
                  // للأنمي: أي عمل من نوع ANIME
                  include = subType == 'ANIME' &&
                      (subFormat == 'TV' ||
                          subFormat == 'MOVIE' ||
                          subFormat == 'OVA' ||
                          subFormat == 'SPECIAL' ||
                          subFormat == 'TV_SHORT' ||
                          subFormat == 'ONA');
                }

                if (!include) continue;

                final titleRomaji = node['title']['romaji'] ?? '';
                final titleEnglish = node['title']['english'] ?? '';
                final displayTitle =
                    titleRomaji.isNotEmpty ? titleRomaji : titleEnglish;
                if (displayTitle.isEmpty) continue;

                final subGenresRaw = (node['genres'] as List?)
                        ?.map((e) => e.toString())
                        .toList() ??
                    [];
                final subHasAdult = subGenresRaw
                    .any((g) => g == 'Ecchi' || g == 'Hentai');
                final subGenres = subGenresRaw
                    .where((g) => g != 'Ecchi' && g != 'Hentai')
                    .map((g) => _translateGenre(g))
                    .toList();

                String subSummary = node['description']?.toString() ?? '';
                subSummary = subSummary.replaceAll(RegExp(r'<[^>]*>'), '');
                if (subSummary.isNotEmpty && !subHasAdult) {
                  subSummary = await _translateToArabic(subSummary);
                } else if (subHasAdult) {
                  subSummary = '';
                }

                final subScore = node['averageScore'] as int?;
                final String? subImageUrl =
                    node['coverImage']?['large'] as String?;
                final int? subIdMal = (node['idMal'] as num?)?.toInt();

                // 🆕 المانغا: chapters → episodes
                final int subChapters =
                    (node['chapters'] as int?) ?? 0;
                final int subVolumes =
                    (node['volumes'] as int?) ?? 0;
                final int subEpisodes = isManga
                    ? subChapters
                    : ((node['episodes'] as int?) ?? 0);

                String? subImagePath;
                if (downloadImages && subImageUrl != null) {
                  subImagePath = await ImageService.downloadImage(
                      subImageUrl,
                      prefix: 'sub');
                }

                List<Map<String, dynamic>> subCharacters = [];
                final subCharList =
                    node['characters']?['nodes'] as List?;
                if (subCharList != null) {
                  for (var c in subCharList) {
                    final name =
                        c['name']?['full'] ?? 'غير معروف';
                    final imgUrl = c['image']?['large'] ?? '';
                    String? charImagePath;
                    if (downloadImages &&
                        imgUrl.toString().isNotEmpty) {
                      charImagePath =
                          await ImageService.downloadImage(
                              imgUrl.toString(),
                              prefix: 'char');
                    }
                    subCharacters.add({
                      'name': name,
                      'imageUrl': imgUrl,
                      'imagePath': charImagePath,
                    });
                  }
                }

                // 🆕 تسمية العلاقة حسب النوع
                String partName;
                if (isManga) {
                  if (relationType == 'PREQUEL') {
                    partName = 'جزء سابق';
                  } else if (relationType == 'SEQUEL') {
                    partName = 'جزء لاحق';
                  } else if (relationType == 'SIDE_STORY') {
                    partName = 'قصة جانبية';
                  } else if (subFormat == 'ONE_SHOT') {
                    partName = 'قصة قصيرة';
                  } else if (subFormat == 'NOVEL') {
                    partName = 'رواية';
                  } else {
                    partName = 'جزء إضافي';
                  }
                } else {
                  partName = 'جزء إضافي';
                  if (subFormat == 'MOVIE') {
                    partName = 'فيلم';
                  } else if (relationType == 'PREQUEL') {
                    partName = 'موسم سابق';
                  } else if (relationType == 'SEQUEL') {
                    partName = 'موسم لاحق';
                  } else if (relationType == 'SIDE_STORY') {
                    partName = 'قصة جانبية';
                  }
                }

                subAnimes.add({
                  'title': displayTitle,
                  'partName': partName,
                  'episodes': subEpisodes,
                  'chapters': subChapters, // 🆕
                  'volumes': subVolumes, // 🆕
                  'summary': subSummary,
                  'genre': subGenres.join('، '),
                  'globalRating':
                      subScore != null ? subScore / 10.0 : null,
                  'releaseYear':
                      node['startDate']?['year'] as int?,
                  'imageUrl': subImageUrl,
                  'imagePath': subImagePath,
                  'characters': subCharacters,
                  'format': subFormat,
                  'idMal': subIdMal,
                });
              }
            }

            String? mainImagePath;
            if (downloadImages && imageUrl != null) {
              mainImagePath = await ImageService.downloadImage(
                  imageUrl,
                  prefix: 'cover');
            }

            return {
              'genres': translatedGenres,
              'summary': summary,
              'episodes': episodes,
              'chapters': chapters, // 🆕
              'volumes': volumes, // 🆕
              'globalRating': globalRating,
              'releaseYear': releaseYear,
              'imageUrl': imageUrl,
              'imagePath': mainImagePath,
              'subAnimes': subAnimes,
              'characters': characters,
              'studios': studios,
              'format': format,
              'idMal': idMal,
            };
          }
          return emptyReturn;
        }
      } catch (e) {
        if (attempt < 3) {
          await Future.delayed(const Duration(seconds: 2));
        }
      }
    }
    return emptyReturn;
  }

  // ══════════════════════════════════════════════════════════════
  // 🆕 جلب الصور — يدعم الأنمي والمانغا
  // ══════════════════════════════════════════════════════════════
  Future<Map<String, dynamic>> fetchAnimeScenes({
    required String animeTitle,
    int? idMal,
    bool downloadImages = true,
    String mediaType = 'anime', // 🆕
  }) async {
    final isManga = mediaType == 'manga';
    final result = <String, dynamic>{
      'scenes': <Map<String, dynamic>>[],
      'idMal': idMal,
      'error': null,
    };

    final title = animeTitle.trim();
    if (title.isEmpty) {
      result['error'] = 'العمل لا يملك اسماً.';
      return result;
    }

    final scenes = <Map<String, dynamic>>[];
    final seenUrls = <String>{};

    Future<void> tryAddImage(String? url) async {
      if (url == null || url.isEmpty || seenUrls.contains(url)) {
        return;
      }
      seenUrls.add(url);
      String? path;
      if (downloadImages) {
        path = await _downloadSceneImage(url);
      }
      scenes.add({'imageUrl': url, 'imagePath': path});
    }

    // 1. Kitsu (سريع وموثوق) — يستخدم endpoint مختلف للمانغا
    try {
      final endpoint = isManga ? 'manga' : 'anime';
      final url = Uri.parse(
        'https://kitsu.io/api/edge/$endpoint?filter[text]=${Uri.encodeComponent(title)}&page[limit]=1',
      );
      final resp =
          await http.get(url).timeout(const Duration(seconds: 12));
      if (resp.statusCode == 200) {
        final data = jsonDecode(resp.body)['data'] as List?;
        if (data != null && data.isNotEmpty) {
          final attrs = data[0]['attributes'];
          final poster = attrs['posterImage'];
          if (poster != null) {
            await tryAddImage(
                poster['original'] ?? poster['large'] ?? poster['medium']);
          }
          final cover = attrs['coverImage'];
          if (cover != null) {
            await tryAddImage(
                cover['original'] ?? cover['large'] ?? cover['medium']);
          }
        }
      }
    } catch (_) {}

    // 2. AniList (احتياطي) — يستخدم type مختلف
    if (scenes.length < 2) {
      try {
        final query = '''
          query (\$search: String, \$type: MediaType) {
            Media(search: \$search, type: \$type) {
              bannerImage
              coverImage { extraLarge large }
            }
          }
        ''';
        final resp = await http.post(
          Uri.parse('https://graphql.anilist.co'),
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode({
            'query': query,
            'variables': {
              'search': title,
              'type': isManga ? 'MANGA' : 'ANIME',
            },
          }),
        ).timeout(const Duration(seconds: 12));
        if (resp.statusCode == 200) {
          final media = jsonDecode(resp.body)['data']?['Media'];
          if (media != null) {
            await tryAddImage(media['bannerImage'] as String?);
            final cover = media['coverImage'];
            if (cover != null) {
              final coverUrl = cover['extraLarge'] ?? cover['large'];
              await tryAddImage(coverUrl as String?);
            }
          }
        }
      } catch (_) {}
    }

    if (scenes.isEmpty) {
      result['error'] =
          'تعذر جلب الصور. تحقق من الاتصال وحاول مجدداً.';
    } else {
      result['scenes'] = scenes;
    }
    return result;
  }

  Future<String?> _downloadSceneImage(String url) async {
    try {
      final dir = await getApplicationDocumentsDirectory();
      final folder = Directory('${dir.path}/anime_scenes');
      if (!await folder.exists()) {
        await folder.create(recursive: true);
      }
      final fileName =
          'scene_${DateTime.now().microsecondsSinceEpoch}_${Random().nextInt(9999)}.jpg';
      final file = File('${folder.path}/$fileName');
      final resp =
          await http.get(Uri.parse(url)).timeout(const Duration(seconds: 20));
      if (resp.statusCode != 200) return null;
      if (resp.bodyBytes.length < 500) return null;
      await file.writeAsBytes(resp.bodyBytes);
      return file.path;
    } catch (_) {
      return null;
    }
  }

  Future<String> _translateToArabic(String text) async {
    if (text.trim().isEmpty) return '';
    try {
      final encodedText = Uri.encodeComponent(text);
      final url = Uri.parse(
          'https://translate.googleapis.com/translate_a/single?client=gtx&sl=auto&tl=ar&dt=t&q=$encodedText');
      final response =
          await http.get(url).timeout(const Duration(seconds: 10));
      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        if (data is List && data.isNotEmpty && data[0] is List) {
          String translatedText = '';
          for (var sentence in data[0]) {
            if (sentence is List && sentence.isNotEmpty) {
              translatedText += sentence[0];
            }
          }
          return translatedText.trim();
        }
      }
    } catch (e) {}
    return text;
  }

  Future<Map<String, int>> autoUpdateLibraryData() async =>
      {'updated': 0, 'failed': 0};

  Future<int> clearAllGenres() async {
    final animes = await _storage.loadAnimes();
    int clearedCount = 0;
    for (var anime in animes) {
      if (anime.genre.trim().isNotEmpty) {
        anime.genre = '';
        clearedCount++;
      }
    }
    if (clearedCount > 0) await _storage.saveAnimes(animes);
    return clearedCount;
  }

  String _translateGenre(String englishGenre) {
    final map = {
      'Action': 'أكشن',
      'Adventure': 'مغامرة',
      'Comedy': 'كوميدي',
      'Drama': 'دراما',
      'Fantasy': 'فانتازيا',
      'Horror': 'رعب',
      'Mystery': 'غموض',
      'Romance': 'رومانسي',
      'Sci-Fi': 'خيال علمي',
      'Slice of Life': 'شريحة من الحياة',
      'Sports': 'رياضة',
      'Supernatural': 'قوى خارقة',
      'Thriller': 'إثارة',
      'Mecha': 'ميكا',
      'Music': 'موسيقي',
      'Psychological': 'نفسي',
      'School': 'مدرسي',
      'Shounen': 'شونين',
      'Seinen': 'سينين',
      'Shoujo': 'شوجو',
      'Josei': 'جوسي',
      'Isekai': 'إيسيكاي',
      'Historical': 'تاريخي',
      'Military': 'حربي',
      'Space': 'فضاء',
      'Police': 'بوليسي',
      'Game': 'ألعاب',
      'Martial Arts': 'فنون قتالية',
      'Samurai': 'ساموراي',
      'Demons': 'شياطين',
      'Vampire': 'فامباير',
      'Magic': 'سحر',
    };
    return map[englishGenre] ?? englishGenre;
  }
}