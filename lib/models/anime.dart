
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

  // المسار القديم للتوافق مع البيانات السابقة
  String? videoPath;

  // قائمة الفيديوهات الجديدة
  List<String> videoPaths;

  List<Map<String, dynamic>> characters;
  String? studios;
  String? format;
  List<Map<String, dynamic>> scenes;
  int? idMal;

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
    List<String>? videoPaths,
    this.characters = const [],
    this.studios,
    this.format,
    this.scenes = const [],
    this.idMal,
  }) : videoPaths = videoPaths ?? [];

  Map<String, dynamic> toJson() {
    // دمج المسار القديم مع القائمة لتجنب فقدان أي فيديو
    final List<String> allVideoPaths = List<String>.from(videoPaths);

    if (videoPath != null &&
        videoPath!.isNotEmpty &&
        !allVideoPaths.contains(videoPath)) {
      allVideoPaths.insert(0, videoPath!);
    }

    return {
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

      // حفظ الحقل القديم والجديد
      'videoPath': videoPath,
      'videoPaths': allVideoPaths,

      'characters': characters,
      'studios': studios,
      'format': format,
      'scenes': scenes,
      'idMal': idMal,
    };
  }

  factory Anime.fromJson(Map<String, dynamic> json) {
    final List<String> savedVideoPaths =
        (json['videoPaths'] as List?)
                ?.whereType<String>()
                .where((path) => path.isNotEmpty)
                .toList() ??
            [];

    final String? oldVideoPath = json['videoPath'] as String?;

    // ترحيل الفيديو القديم تلقائياً إلى القائمة الجديدة
    if (oldVideoPath != null &&
        oldVideoPath.isNotEmpty &&
        !savedVideoPaths.contains(oldVideoPath)) {
      savedVideoPaths.insert(0, oldVideoPath);
    }

    return Anime(
      id: json['id'] as String? ?? '',
      title: json['title'] as String? ?? '',
      status: json['status'] as String? ?? '',
      genre: json['genre'] as String? ?? '',
      character: json['character'] as String? ?? '',
      summary: json['summary'] as String? ?? '',
      memory: json['memory'] as String? ?? '',
      episodes: (json['episodes'] as num?)?.toInt() ?? 0,
      watchedEpisodes:
          (json['watchedEpisodes'] as num?)?.toInt() ?? 0,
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
      videoPath: oldVideoPath ??
          (savedVideoPaths.isNotEmpty ? savedVideoPaths.first : null),
      videoPaths: savedVideoPaths,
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
    );
  }
}
