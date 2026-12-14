class Anime {
  String id;
  String title;
  String status;
  String genre;
  String character;
  String summary;
  String memory;
  int episodes;
  int watchedEpisodes;
  double rating;
  bool favorite;
  int colorIndex;
  String date;
  String? imagePath;
  String? backImagePath;
  String? imageUrl;
  double? globalRating;
  int? releaseYear;
  String? parentId;
  String? partName;
  String? videoPath;
  List<String> videoPaths;
  List<Map<String, dynamic>> characters;
  String? studios;
  String? format;
  List<Map<String, dynamic>> scenes;
  int? idMal;
  String mediaType;
  List<Map<String, dynamic>> cachedRecommendations;
  int? recommendationsUpdatedAt;
  bool manuallyInContinueWatching;

  Anime({
    required this.id,
    this.title = '',
    this.status = '',
    this.genre = '',
    this.character = '',
    this.summary = '',
    this.memory = '',
    this.episodes = 0,
    this.watchedEpisodes = 0,
    this.rating = 0.0,
    this.favorite = false,
    this.colorIndex = 0,
    this.date = '',
    this.imagePath,
    this.backImagePath,
    this.imageUrl,
    this.globalRating,
    this.releaseYear,
    this.parentId,
    this.partName,
    this.videoPath,
    this.videoPaths = const [],
    this.characters = const [],
    this.studios,
    this.format,
    this.scenes = const [],
    this.idMal,
    this.mediaType = 'anime',
    this.cachedRecommendations = const [],
    this.recommendationsUpdatedAt,
    this.manuallyInContinueWatching = false,
  });

  // ✅ Helpers — كلها هنا
  bool get isManga => mediaType == 'manga';
  bool get isAnime => mediaType == 'anime';
  bool get isCompleted => episodes > 0 && watchedEpisodes >= episodes;
  bool get hasProgress => watchedEpisodes > 0 && !isCompleted;
  bool get hasCachedRecommendations => cachedRecommendations.isNotEmpty;

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'status': status,
        'genre': genre,
        'character': character,
        'summary': summary,
        'memory': memory,
        'episodes': episodes,
        'watchedEpisodes': watchedEpisodes,
        'rating': rating,
        'favorite': favorite,
        'colorIndex': colorIndex,
        'date': date,
        'imagePath': imagePath,
        'backImagePath': backImagePath,
        'imageUrl': imageUrl,
        'globalRating': globalRating,
        'releaseYear': releaseYear,
        'parentId': parentId,
        'partName': partName,
        'videoPath': videoPaths.isNotEmpty ? videoPaths.first : videoPath,
        'videoPaths': videoPaths,
        'characters': characters,
        'studios': studios,
        'format': format,
        'scenes': scenes,
        'idMal': idMal,
        'mediaType': mediaType,
        'cachedRecommendations': cachedRecommendations,
        'recommendationsUpdatedAt': recommendationsUpdatedAt,
        'manuallyInContinueWatching': manuallyInContinueWatching,
      };

  factory Anime.fromJson(Map<String, dynamic> json) {
    final List<String> migratedVideoPaths = (() {
      final fromList = json['videoPaths'];
      if (fromList is List && fromList.isNotEmpty) {
        return fromList.map((e) => e.toString()).toList();
      }
      final oldPath = json['videoPath'] as String?;
      if (oldPath != null && oldPath.isNotEmpty) {
        return [oldPath];
      }
      return <String>[];
    })();

    return Anime(
      id: json['id'] as String? ?? '',
      title: json['title'] as String? ?? '',
      status: json['status'] as String? ?? '',
      genre: json['genre'] as String? ?? '',
      character: json['character'] as String? ?? '',
      summary: json['summary'] as String? ?? '',
      memory: json['memory'] as String? ?? '',
      episodes: (json['episodes'] as num?)?.toInt() ?? 0,
      watchedEpisodes: (json['watchedEpisodes'] as num?)?.toInt() ?? 0,
      rating: (json['rating'] as num?)?.toDouble() ?? 0.0,
      favorite: json['favorite'] as bool? ?? false,
      colorIndex: (json['colorIndex'] as num?)?.toInt() ?? 0,
      date: json['date'] as String? ?? '',
      imagePath: json['imagePath'] as String?,
      backImagePath: json['backImagePath'] as String?,
      imageUrl: json['imageUrl'] as String?,
      globalRating: (json['globalRating'] as num?)?.toDouble(),
      releaseYear: (json['releaseYear'] as num?)?.toInt(),
      parentId: json['parentId'] as String?,
      partName: json['partName'] as String?,
      videoPath: json['videoPath'] as String?,
      videoPaths: migratedVideoPaths,
      characters: (json['characters'] as List?)
              ?.map((e) => Map<String, dynamic>.from(e))
              .toList() ??
          [],
      studios: json['studios'] as String?,
      format: json['format'] as String?,
      scenes: (json['scenes'] as List?)
              ?.map((e) => Map<String, dynamic>.from(e))
              .toList() ??
          [],
      idMal: (json['idMal'] as num?)?.toInt(),
      mediaType: json['mediaType'] as String? ?? 'anime',
      cachedRecommendations: (json['cachedRecommendations'] as List?)
              ?.map((e) => Map<String, dynamic>.from(e))
              .toList() ??
          [],
      recommendationsUpdatedAt:
          (json['recommendationsUpdatedAt'] as num?)?.toInt(),
      manuallyInContinueWatching:
          json['manuallyInContinueWatching'] as bool? ?? false,
    );
  }
}