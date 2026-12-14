class AnimeTrailer {
  final String id;
  final String site;
  final String thumbnail;

  const AnimeTrailer({
    required this.id,
    required this.site,
    required this.thumbnail,
  });

  String get youtubeUrl => site == 'youtube'
      ? 'https://www.youtube.com/watch?v=$id'
      : 'https://www.dailymotion.com/video/$id';
}

class RecommendationItem {
  final int malId;
  final String title;
  final String? imageUrl;
  final String? imagePath; // 🆕 مسار محلي
  final String? bannerUrl;
  final String? format;
  final int? episodes;
  final double? score;
  final String? genres;
  final String mediaType;
  final String? summary;
  final int? chapters;
  final int? volumes;
  final String? status;
  final int? seasonYear;
  final String? studios;
  final List<Map<String, dynamic>> characters;

  const RecommendationItem({
    required this.malId,
    required this.title,
    this.imageUrl,
    this.imagePath, // 🆕
    this.bannerUrl,
    this.format,
    this.episodes,
    this.score,
    this.genres,
    this.mediaType = 'ANIME',
    this.summary,
    this.chapters,
    this.volumes,
    this.status,
    this.seasonYear,
    this.studios,
    this.characters = const [],
  });

  bool get isManga => mediaType == 'MANGA';
  bool get isAnime => mediaType == 'ANIME';

  Map<String, dynamic> toMap() => {
        'malId': malId,
        'title': title,
        'imageUrl': imageUrl,
        'imagePath': imagePath, // 🆕
        'bannerUrl': bannerUrl,
        'format': format,
        'episodes': episodes,
        'score': score,
        'genres': genres,
        'mediaType': mediaType,
        'summary': summary,
        'chapters': chapters,
        'volumes': volumes,
        'status': status,
        'seasonYear': seasonYear,
        'studios': studios,
        'characters': characters,
      };

  factory RecommendationItem.fromMap(Map<String, dynamic> map) =>
      RecommendationItem(
        malId: (map['malId'] as num?)?.toInt() ?? 0,
        title: map['title']?.toString() ?? '',
        imageUrl: map['imageUrl']?.toString(),
        imagePath: map['imagePath']?.toString(), // 🆕
        bannerUrl: map['bannerUrl']?.toString(),
        format: map['format']?.toString(),
        episodes: (map['episodes'] as num?)?.toInt(),
        score: (map['score'] as num?)?.toDouble(),
        genres: map['genres']?.toString(),
        mediaType: map['mediaType']?.toString() ?? 'ANIME',
        summary: map['summary']?.toString(),
        chapters: (map['chapters'] as num?)?.toInt(),
        volumes: (map['volumes'] as num?)?.toInt(),
        status: map['status']?.toString(),
        seasonYear: (map['seasonYear'] as num?)?.toInt(),
        studios: map['studios']?.toString(),
        characters: (map['characters'] as List?)
                ?.map((e) => Map<String, dynamic>.from(e))
                .toList() ??
            [],
      );
}

class CharacterDetail {
  final int id;
  final String name;
  final String? nativeName;
  final String? imageUrl;
  final String? description;
  final String? gender;
  final String? age;
  final String? bloodType;
  final String? dateOfBirth;
  final int favourites;
  final String role;
  final List<Map<String, String>> voiceActors;

  const CharacterDetail({
    required this.id,
    required this.name,
    this.nativeName,
    this.imageUrl,
    this.description,
    this.gender,
    this.age,
    this.bloodType,
    this.dateOfBirth,
    this.favourites = 0,
    this.role = 'SUPPORTING',
    this.voiceActors = const [],
  });
}

class AiringItem {
  final int mediaId;
  final String title;
  final String? imageUrl;
  final String? imagePath; // 🆕 مسار محلي
  final int episode;
  final DateTime airingAt;

  const AiringItem({
    required this.mediaId,
    required this.title,
    this.imageUrl,
    this.imagePath, // 🆕
    required this.episode,
    required this.airingAt,
  });

  Duration get timeUntil => airingAt.difference(DateTime.now());

  bool get isToday {
    final now = DateTime.now();
    return airingAt.year == now.year &&
        airingAt.month == now.month &&
        airingAt.day == now.day;
  }

  String get dayLabel {
    final days = [
      'الاثنين',
      'الثلاثاء',
      'الأربعاء',
      'الخميس',
      'الجمعة',
      'السبت',
      'الأحد'
    ];
    return days[airingAt.weekday - 1];
  }

  Map<String, dynamic> toMap() => {
        'mediaId': mediaId,
        'title': title,
        'imageUrl': imageUrl,
        'imagePath': imagePath, // 🆕
        'episode': episode,
        'airingAt': airingAt.millisecondsSinceEpoch,
      };

  factory AiringItem.fromMap(Map<String, dynamic> map) => AiringItem(
        mediaId: (map['mediaId'] as num?)?.toInt() ?? 0,
        title: map['title']?.toString() ?? '',
        imageUrl: map['imageUrl']?.toString(),
        imagePath: map['imagePath']?.toString(), // 🆕
        episode: (map['episode'] as num?)?.toInt() ?? 0,
        airingAt: DateTime.fromMillisecondsSinceEpoch(
          (map['airingAt'] as num?)?.toInt() ?? 0,
        ),
      );
}

class SearchFilters {
  final Set<String> genres;
  final String? season;
  final int? seasonYear;
  final String? format;
  final String? status;
  final int? minEpisodes;
  final double? minScore;
  final String? sortBy;
  final String mediaType;

  const SearchFilters({
    this.genres = const {},
    this.season,
    this.seasonYear,
    this.format,
    this.status,
    this.minEpisodes,
    this.minScore,
    this.sortBy = 'POPULARITY_DESC',
    this.mediaType = 'ANIME',
  });

  bool get isEmpty =>
      genres.isEmpty &&
      season == null &&
      seasonYear == null &&
      format == null &&
      status == null &&
      minEpisodes == null &&
      minScore == null;

  SearchFilters copyWith({
    Set<String>? genres,
    String? season,
    int? seasonYear,
    String? format,
    String? status,
    int? minEpisodes,
    double? minScore,
    String? sortBy,
    String? mediaType,
  }) =>
      SearchFilters(
        genres: genres ?? this.genres,
        season: season ?? this.season,
        seasonYear: seasonYear ?? this.seasonYear,
        format: format ?? this.format,
        status: status ?? this.status,
        minEpisodes: minEpisodes ?? this.minEpisodes,
        minScore: minScore ?? this.minScore,
        sortBy: sortBy ?? this.sortBy,
        mediaType: mediaType ?? this.mediaType,
      );
}