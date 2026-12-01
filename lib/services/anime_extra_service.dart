import 'dart:convert';

import 'package:http/http.dart' as http;

import '../models/anime.dart';
import '../models/anime_extra.dart';

class AnimeExtraService {
  static const String _url = 'https://graphql.anilist.co';
  static const Map<String, String> _h = {
    'Content-Type': 'application/json',
    'Accept': 'application/json',
    'User-Agent': 'AnimeMemoryApp/1.0 (Flutter)',
  };

  Future<Map<String, dynamic>?> _gql(String query, [Map<String, dynamic>? vars]) async {
    try {
      final res = await http.post(Uri.parse(_url), headers: _h,
          body: jsonEncode({'query': query, 'variables': vars ?? {}})).timeout(const Duration(seconds: 25));
      if (res.statusCode != 200) return null;
      final d = jsonDecode(res.body);
      if (d['errors'] != null) return null;
      return d['data'] as Map<String, dynamic>?;
    } catch (_) { return null; }
  }

  Map<String, dynamic> _vars(Anime anime) {
    if (anime.idMal != null) return {'idMal': anime.idMal};
    return {'search': anime.title};
  }

  // ══════════ TRAILER ══════════
  Future<AnimeTrailer?> fetchTrailer(Anime anime) async {
    const q = r'''query($idMal: Int, $search: String) { Media(idMal: $idMal, search: $search, type: ANIME) { trailer { id site thumbnail } } }''';
    final d = await _gql(q, _vars(anime));
    final t = d?['Media']?['trailer'];
    if (t == null || t['id'] == null) return null;
    return AnimeTrailer(id: t['id'], site: t['site'] ?? 'youtube', thumbnail: t['thumbnail'] ?? '');
  }

  // ══════════ RECOMMENDATIONS ══════════
  Future<List<RecommendationItem>> fetchRecommendations(Anime anime) async {
    const q = r'''
    query($idMal: Int, $search: String) {
      Media(idMal: $idMal, search: $search, type: ANIME) {
        recommendations(perPage: 12, sort: RATING_DESC) {
          nodes {
            mediaRecommendation {
              idMal
              title { romaji english native }
              coverImage { large extraLarge }
              bannerImage
              format
              episodes
              averageScore
              genres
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
      result.add(RecommendationItem(
        malId: (m['idMal'] as num?)?.toInt() ?? 0,
        title: title.toString(),
        imageUrl: m['coverImage']?['extraLarge'] ?? m['coverImage']?['large'],
        bannerUrl: m['bannerImage'],
        format: m['format'],
        episodes: (m['episodes'] as num?)?.toInt(),
        score: (m['averageScore'] as num?)?.toDouble() != null ? (m['averageScore'] as num).toDouble() / 10 : null,
        genres: (m['genres'] as List?)?.join('، '),
      ));
    }
    return result;
  }

  // ══════════ CHARACTER DETAILS ══════════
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
      dobStr = '${dob['year']}-${(dob['month'] ?? 1).toString().padLeft(2, '0')}-${(dob['day'] ?? 1).toString().padLeft(2, '0')}';
    }

    return CharacterDetail(
      id: c['id'],
      name: c['name']?['full'] ?? '',
      nativeName: c['name']?['native'],
      imageUrl: c['image']?['large'],
      description: (c['description'] ?? '').toString().replaceAll(RegExp(r'<[^>]*>'), ''),
      gender: c['gender'],
      age: c['age'],
      bloodType: c['bloodType'],
      dateOfBirth: dobStr,
      favourites: (c['favourites'] as num?)?.toInt() ?? 0,
    );
  }

  // ══════════ CHARACTER DETAILS BY ANIME + CHAR INDEX ══════════
  Future<int?> fetchCharacterIdByAnime(Anime anime, String characterName) async {
    const q = r'''
    query($idMal: Int, $search: String) {
      Media(idMal: $idMal, search: $search, type: ANIME) {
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

  // ══════════ WEEKLY AIRING SCHEDULE ══════════
  Future<List<AiringItem>> fetchWeeklySchedule({Set<int>? onlyMalIds}) async {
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
      result.add(AiringItem(
        mediaId: malId,
        title: title.toString(),
        imageUrl: m['coverImage']?['large'],
        episode: (s['episode'] as num?)?.toInt() ?? 0,
        airingAt: DateTime.fromMillisecondsSinceEpoch((s['airingAt'] as num).toInt() * 1000),
      ));
    }
    return result;
  }

  // ══════════ ADVANCED SEARCH ══════════
  Future<List<RecommendationItem>> advancedSearch(SearchFilters f, {int page = 1}) async {
    final vars = <String, dynamic>{
      'page': page,
      'genres': f.genres.isEmpty ? null : f.genres.toList(),
      'season': f.season,
      'seasonYear': f.seasonYear,
      'format': f.format,
      'status': f.status,
      'episodesGreater': f.minEpisodes,
      'averageScoreGreater': f.minScore != null ? (f.minScore! * 10).round() : null,
      'sort': [f.sortBy ?? 'POPULARITY_DESC'],
    };
    vars.removeWhere((k, v) => v == null);

    const q = r'''
    query($page: Int, $genres: [String], $season: MediaSeason, $seasonYear: Int, $format: MediaFormat, $status: MediaStatus, $episodesGreater: Int, $averageScoreGreater: Int, $sort: [MediaSort]) {
      Page(page: $page, perPage: 30) {
        media(type: ANIME, genre_in: $genres, season: $season, seasonYear: $seasonYear, format: $format, status: $status, episodes_greater: $episodesGreater, averageScore_greater: $averageScoreGreater, sort: $sort) {
          idMal
          title { romaji english native }
          coverImage { extraLarge large }
          bannerImage
          format
          episodes
          averageScore
          genres
        }
      }
    }''';

    final d = await _gql(q, vars);
    final list = d?['Page']?['media'] as List? ?? [];
    final result = <RecommendationItem>[];
    for (final m in list) {
      final t = m['title'] as Map?;
      final title = t?['english'] ?? t?['romaji'] ?? t?['native'] ?? '';
      result.add(RecommendationItem(
        malId: (m['idMal'] as num?)?.toInt() ?? 0,
        title: title.toString(),
        imageUrl: m['coverImage']?['extraLarge'] ?? m['coverImage']?['large'],
        bannerUrl: m['bannerImage'],
        format: m['format'],
        episodes: (m['episodes'] as num?)?.toInt(),
        score: (m['averageScore'] as num?)?.toDouble() != null ? (m['averageScore'] as num).toDouble() / 10 : null,
        genres: (m['genres'] as List?)?.join('، '),
      ));
    }
    return result;
  }
}