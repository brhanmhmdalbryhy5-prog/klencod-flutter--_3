class RecommendationItem {
  final int malId;
  final String title;
  final String? imageUrl;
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

  // 🆕 الشخصيات
  final List<Map<String, dynamic>> characters;

  const RecommendationItem({
    required this.malId,
    required this.title,
    this.imageUrl,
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
    this.characters = const [], // 🆕
  });

  bool get isManga => mediaType == 'MANGA';
  bool get isAnime => mediaType == 'ANIME';

  Map<String, dynamic> toMap() => {
        'malId': malId,
        'title': title,
        'imageUrl': imageUrl,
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
        'characters': characters, // 🆕
      };

  factory RecommendationItem.fromMap(Map<String, dynamic> map) =>
      RecommendationItem(
        malId: (map['malId'] as num?)?.toInt() ?? 0,
        title: map['title']?.toString() ?? '',
        imageUrl: map['imageUrl']?.toString(),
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
            [], // 🆕
      );
}