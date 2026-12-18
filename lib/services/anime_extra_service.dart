import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import '../models/anime.dart';
import '../models/anime_extra.dart';

class AnimeExtraService {
  static const String _url = 'https://graphql.anilist.co';
  static const Map<String, String> _h = {
    'Content-Type': 'application/json',
    'Accept': 'application/json',
    'User-Agent': 'AnimeMemoryApp/1.0 (Flutter)',
  };

  static DateTime _lastRequest = DateTime.fromMillisecondsSinceEpoch(0);
  static const Duration _minRequestGap = Duration(milliseconds: 750);
  static Future<void> _queue = Future.value();

  // 🆕 ترجمة النص إلى العربية
  Future<String> _translateToArabic(String text) async {
    if (text.trim().isEmpty) return '';

    // تخطي الترجمة إذا كان النص عربياً أصلاً
    final arabicMatches = RegExp(r'[\u0600-\u06FF]').allMatches(text).length;
    final totalChars = text.replaceAll(' ', '').length;
    if (totalChars > 0 && arabicMatches / totalChars > 0.3) {
      return text;
    }

    try {
      final encodedText = Uri.encodeComponent(text);
      final url = Uri.parse(
          'https://translate.googleapis.com/translate_a/single?client=gtx&sl=auto&tl=ar&dt=t&q=$encodedText');
      final response =
          await http.get(url).timeout(const Duration(seconds: 15));
      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        if (data is List && data.isNotEmpty && data[0] is List) {
          String translatedText = '';
          for (var sentence in data[0]) {
            if (sentence is List && sentence.isNotEmpty) {
              translatedText += sentence[0];
            }
          }
          final result = translatedText.trim();
          return result.isNotEmpty ? result : text;
        }
      }
    } catch (e) {
      debugPrint('Translation error: $e');
    }
    return text;
  }

  // 🆕 تنزيل صورة محلياً
  Future<String?> _downloadImage(String url, String prefix) async {
    try {
      final dir = await getApplicationDocumentsDirectory();
      final folder = Directory('${dir.path}/anime_${prefix}_images');
      if (!await folder.exists()) await folder.create(recursive: true);
      final fileName =
          '${prefix}_${DateTime.now().microsecondsSinceEpoch}_${Random().nextInt(9999)}.jpg';
      final file = File('${folder.path}/$fileName');
      final resp =
          await http.get(Uri.parse(url)).timeout(const Duration(seconds: 15));
      if (resp.statusCode != 200) return null;
      if (resp.bodyBytes.length < 500) return null;
      await file.writeAsBytes(resp.bodyBytes);
      return file.path;
    } catch (_) {
      return null;
    }
  }

  Future<Map<String, dynamic>?> _gql(
    String query, [
    Map<String, dynamic>? vars,
  ]) async {
    final completer = Completer<void>();
    final previousQueue = _queue;
    _queue = completer.future;
    try {
      await previousQueue;
      final elapsed = DateTime.now().difference(_lastRequest);
      if (elapsed < _minRequestGap) {
        await Future.delayed(_minRequestGap - elapsed);
      }
      _lastRequest = DateTime.now();

      final res = await http
          .post(
            Uri.parse(_url),
            headers: _h,
            body: jsonEncode({
              'query': query,
              'variables': vars ?? {},
            }),
          )
          .timeout(const Duration(seconds: 25));
      if (res.statusCode != 200) return null;
      final d = jsonDecode(res.body);
      if (d['errors'] != null) return null;
      return d['data'] as Map<String, dynamic>?;
    } catch (_) {
      return null;
    } finally {
      completer.complete();
    }
  }

  Map<String, dynamic> _vars(Anime anime) {
    final gqlType = anime.isManga ? 'MANGA' : 'ANIME';
    if (anime.idMal != null) {
      return {'idMal': anime.idMal, 'type': gqlType};
    }
    return {'search': anime.title, 'type': gqlType};
  }

  Future<AnimeTrailer?> fetchTrailer(Anime anime) async {
    if (anime.isManga) return null;
    const q = r'''
    query($idMal: Int, $search: String, $type: MediaType) {
      Media(idMal: $idMal, search: $search, type: $type) {
        trailer { id site thumbnail }
      }
    }''';
    final d = await _gql(q, _vars(anime));
    final t = d?['Media']?['trailer'];
    if (t == null || t['id'] == null) return null;
    return AnimeTrailer(
      id: t['id'],
      site: t['site'] ?? 'youtube',
      thumbnail: t['thumbnail'] ?? '',
    );
  }

  Future<List<RecommendationItem>> fetchRecommendations(
    Anime anime, {
    bool downloadImages = true,
  }) async {
    const q = r'''
    query($idMal: Int, $search: String, $type: MediaType) {
      Media(idMal: $idMal, search: $search, type: $type) {
        recommendations(perPage: 12, sort: RATING_DESC) {
          nodes {
            mediaRecommendation {
              idMal
              type
              title { romaji english native }
              coverImage { large extraLarge }
              bannerImage
              format
              episodes
              chapters
              volumes
              averageScore
              genres
              description
              seasonYear
              status
              studios { nodes { name } }
            }
          }
        }
      }
    }''';

    final d = await _gql(q, _vars(anime));
    final nodes = d?['Media']?['recommendations']?['nodes'] as List? ?? [];
    final result = <RecommendationItem>[];

    for (final n in nodes) {
      final m = n['mediaRecommendation'];
      if (m == null) continue;
      final t = m['title'] as Map?;
      final title = t?['english'] ?? t?['romaji'] ?? t?['native'] ?? '';

      String? studios;
      final studioNodes = m['studios']?['nodes'] as List? ?? [];
      if (studioNodes.isNotEmpty) {
        studios = studioNodes.first['name']?.toString();
      }

      final imageUrl =
          m['coverImage']?['extraLarge'] ?? m['coverImage']?['large'];

      String? imagePath;
      if (downloadImages && imageUrl != null) {
        imagePath = await _downloadImage(imageUrl.toString(), 'rec');
      }

      result.add(RecommendationItem(
        malId: (m['idMal'] as num?)?.toInt() ?? 0,
        title: title.toString(),
        imageUrl: imageUrl,
        imagePath: imagePath,
        bannerUrl: m['bannerImage'],
        format: m['format'],
        episodes: (m['episodes'] as num?)?.toInt(),
        score: (m['averageScore'] as num?) != null
            ? (m['averageScore'] as num).toDouble() / 10
            : null,
        genres: (m['genres'] as List?)?.join('، '),
        mediaType: m['type']?.toString() ?? 'ANIME',
        summary: (m['description'] ?? '')
            .toString()
            .replaceAll(RegExp(r'<[^>]*>'), ''),
        chapters: (m['chapters'] as num?)?.toInt(),
        volumes: (m['volumes'] as num?)?.toInt(),
        status: m['status']?.toString(),
        seasonYear: (m['seasonYear'] as num?)?.toInt(),
        studios: studios,
      ));
    }
    return result;
  }

  // 🆕 fetchFullMediaDetails — مع ترجمة الملخص إلى العربية
  Future<RecommendationItem?> fetchFullMediaDetails({
    required int idMal,
    required String type,
    bool downloadImages = true,
  }) async {
    const q = r'''
    query($idMal: Int, $type: MediaType) {
      Media(idMal: $idMal, type: $type) {
        idMal
        type
        title { romaji english native }
        coverImage { large extraLarge }
        bannerImage
        format
        episodes
        chapters
        volumes
        averageScore
        genres
        description
        seasonYear
        status
        studios { nodes { name } }
        characters(sort: [ROLE, RELEVANCE], perPage: 10) {
          nodes {
            name { full }
            image { large }
          }
        }
      }
    }''';

    final d = await _gql(q, {'idMal': idMal, 'type': type});
    final m = d?['Media'];
    if (m == null) return null;

    final t = m['title'] as Map?;
    final title = t?['english'] ?? t?['romaji'] ?? t?['native'] ?? '';

    String? studios;
    final studioNodes = m['studios']?['nodes'] as List? ?? [];
    if (studioNodes.isNotEmpty) {
      studios = studioNodes.first['name']?.toString();
    }

    final characters = <Map<String, dynamic>>[];
    final charNodes = m['characters']?['nodes'] as List? ?? [];
    for (final c in charNodes) {
      final charName = c['name']?['full']?.toString() ?? '';
      final charImage = c['image']?['large']?.toString() ?? '';
      if (charName.isNotEmpty) {
        characters.add({
          'name': charName,
          'imageUrl': charImage,
        });
      }
    }

    final imageUrl =
        m['coverImage']?['extraLarge'] ?? m['coverImage']?['large'];

    String? imagePath;
    if (downloadImages && imageUrl != null) {
      imagePath = await _downloadImage(imageUrl.toString(), 'rec');
    }

    // 🆕 ترجمة الملخص إلى العربية
    final rawSummary = (m['description'] ?? '')
        .toString()
        .replaceAll(RegExp(r'<[^>]*>'), '')
        .trim();
    final translatedSummary = rawSummary.isNotEmpty
        ? await _translateToArabic(rawSummary)
        : '';

    return RecommendationItem(
      malId: (m['idMal'] as num?)?.toInt() ?? 0,
      title: title.toString(),
      imageUrl: imageUrl,
      imagePath: imagePath,
      bannerUrl: m['bannerImage'],
      format: m['format'],
      episodes: (m['episodes'] as num?)?.toInt(),
      score: (m['averageScore'] as num?) != null
          ? (m['averageScore'] as num).toDouble() / 10
          : null,
      genres: (m['genres'] as List?)?.join('، '),
      mediaType: m['type']?.toString() ?? type,
      summary: translatedSummary,
      chapters: (m['chapters'] as num?)?.toInt(),
      volumes: (m['volumes'] as num?)?.toInt(),
      status: m['status']?.toString(),
      seasonYear: (m['seasonYear'] as num?)?.toInt(),
      studios: studios,
      characters: characters,
    );
  }

  Future<CharacterDetail?> fetchCharacterDetails(int characterId) async {
    const q = r'''
    query($id: Int) {
      Character(id: $id) {
        id
        name { full native }
        image { large }
        description
        gender
        age
        bloodType
        dateOfBirth { year month day }
        favourites
        media(perPage: 1) { nodes { ... on Anime { id } } }
      }
    }''';
    final d = await _gql(q, {'id': characterId});
    final c = d?['Character'];
    if (c == null) return null;
    final dob = c['dateOfBirth'];
    String? dobStr;
    if (dob != null && dob['year'] != null) {
      dobStr =
          '${dob['year']}-${(dob['month'] ?? 1).toString().padLeft(2, '0')}-${(dob['day'] ?? 1).toString().padLeft(2, '0')}';
    }
    return CharacterDetail(
      id: c['id'],
      name: c['name']?['full'] ?? '',
      nativeName: c['name']?['native'],
      imageUrl: c['image']?['large'],
      description: (c['description'] ?? '')
          .toString()
          .replaceAll(RegExp(r'<[^>]*>'), ''),
      gender: c['gender'],
      age: c['age'],
      bloodType: c['bloodType'],
      dateOfBirth: dobStr,
      favourites: (c['favourites'] as num?)?.toInt() ?? 0,
    );
  }

  Future<int?> fetchCharacterIdByAnime(
      Anime anime, String characterName) async {
    const q = r'''
    query($idMal: Int, $search: String, $type: MediaType) {
      Media(idMal: $idMal, search: $search, type: $type) {
        characters(perPage: 25, sort: [ROLE, RELEVANCE]) {
          nodes { id name { full } }
        }
      }
    }''';
    final d = await _gql(q, _vars(anime));
    final nodes = d?['Media']?['characters']?['nodes'] as List? ?? [];
    for (final n in nodes) {
      final full = n['name']?['full']?.toString() ?? '';
      if (full.toLowerCase() == characterName.toLowerCase()) {
        return (n['id'] as num?)?.toInt();
      }
    }
    return null;
  }

  Future<List<AiringItem>> fetchWeeklySchedule({
    Set<int>? onlyMalIds,
    bool downloadImages = true,
  }) async {
    final now = DateTime.now();
    final monday = now.subtract(Duration(days: now.weekday - 1));
    final start = DateTime(monday.year, monday.month, monday.day);
    final end = start.add(const Duration(days: 7));

    const q = r'''
    query($start: Int, $end: Int) {
      Page(page: 1, perPage: 50) {
        airingSchedules(airingAt_greater: $start, airingAt_lesser: $end, sort: TIME) {
          episode
          airingAt
          media {
            idMal
            title { romaji english native }
            coverImage { large }
          }
        }
      }
    }''';

    final d = await _gql(q, {
      'start': start.millisecondsSinceEpoch ~/ 1000,
      'end': end.millisecondsSinceEpoch ~/ 1000,
    });
    final list = d?['Page']?['airingSchedules'] as List? ?? [];
    final result = <AiringItem>[];

    for (final s in list) {
      final m = s['media'];
      if (m == null) continue;
      final malId = (m['idMal'] as num?)?.toInt() ?? 0;
      if (onlyMalIds != null && !onlyMalIds.contains(malId)) continue;
      final t = m['title'] as Map?;
      final title = t?['english'] ?? t?['romaji'] ?? t?['native'] ?? '';
      final imageUrl = m['coverImage']?['large'];
      String? imagePath;
      if (downloadImages && imageUrl != null) {
        imagePath = await _downloadImage(imageUrl.toString(), 'weekly');
      }
      result.add(AiringItem(
        mediaId: malId,
        title: title.toString(),
        imageUrl: imageUrl,
        imagePath: imagePath,
        episode: (s['episode'] as num?)?.toInt() ?? 0,
        airingAt: DateTime.fromMillisecondsSinceEpoch(
            (s['airingAt'] as num).toInt() * 1000),
      ));
    }
    return result;
  }

  Future<List<RecommendationItem>> advancedSearch(
    SearchFilters f, {
    int page = 1,
    bool downloadImages = false,
  }) async {
    final vars = <String, dynamic>{
      'page': page,
      'genres': f.genres.isEmpty ? null : f.genres.toList(),
      'season': f.season,
      'seasonYear': f.seasonYear,
      'format': f.format,
      'status': f.status,
      'episodesGreater': f.minEpisodes,
      'averageScoreGreater':
          f.minScore != null ? (f.minScore! * 10).round() : null,
      'sort': [f.sortBy ?? 'POPULARITY_DESC'],
      'type': f.mediaType,
    };
    vars.removeWhere((k, v) => v == null);

    const q = r'''
    query($page: Int, $type: MediaType, $genres: [String], $season: MediaSeason, $seasonYear: Int, $format: MediaFormat, $status: MediaStatus, $episodesGreater: Int, $averageScoreGreater: Int, $sort: [MediaSort]) {
      Page(page: $page, perPage: 30) {
        media(type: $type, genre_in: $genres, season: $season, seasonYear: $seasonYear, format: $format, status: $status, episodes_greater: $episodesGreater, averageScore_greater: $averageScoreGreater, sort: $sort) {
          idMal
          type
          title { romaji english native }
          coverImage { extraLarge large }
          bannerImage
          format
          episodes
          chapters
          volumes
          averageScore
          genres
          description
          seasonYear
          status
          studios { nodes { name } }
        }
      }
    }''';

    final d = await _gql(q, vars);
    final list = d?['Page']?['media'] as List? ?? [];
    final result = <RecommendationItem>[];

    for (final m in list) {
      final t = m['title'] as Map?;
      final title = t?['english'] ?? t?['romaji'] ?? t?['native'] ?? '';
      String? studios;
      final studioNodes = m['studios']?['nodes'] as List? ?? [];
      if (studioNodes.isNotEmpty) {
        studios = studioNodes.first['name']?.toString();
      }
      final imageUrl =
          m['coverImage']?['extraLarge'] ?? m['coverImage']?['large'];
      String? imagePath;
      if (downloadImages && imageUrl != null) {
        imagePath = await _downloadImage(imageUrl.toString(), 'rec');
      }
      result.add(RecommendationItem(
        malId: (m['idMal'] as num?)?.toInt() ?? 0,
        title: title.toString(),
        imageUrl: imageUrl,
        imagePath: imagePath,
        bannerUrl: m['bannerImage'],
        format: m['format'],
        episodes: (m['episodes'] as num?)?.toInt(),
        score: (m['averageScore'] as num?) != null
            ? (m['averageScore'] as num).toDouble() / 10
            : null,
        genres: (m['genres'] as List?)?.join('، '),
        mediaType: m['type']?.toString() ?? f.mediaType,
        summary: (m['description'] ?? '')
            .toString()
            .replaceAll(RegExp(r'<[^>]*>'), ''),
        chapters: (m['chapters'] as num?)?.toInt(),
        volumes: (m['volumes'] as num?)?.toInt(),
        status: m['status']?.toString(),
        seasonYear: (m['seasonYear'] as num?)?.toInt(),
        studios: studios,
      ));
    }
    return result;
  }
}