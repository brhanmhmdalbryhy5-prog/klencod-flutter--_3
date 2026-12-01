import '../models/anime_extra.dart';

class WatchlistItem {
  final String id;
  String title;
  String? arabicTitle;
  String? imagePath;
  String? imageUrl;
  String? bannerPath;
  String? bannerUrl;
  String? youtubeThumbPath;
  String? youtubeUrl;
  int? malId;
  String? format;
  int? episodes;
  String? genres;
  String? studios;
  String? synopsis;
  String? arabicSynopsis;
  double? score;
  DateTime? releaseDate;
  DateTime addedAt;
  String? notes;
  int priority;
  String status;
  List<String> customTags;
  int openCount;

  WatchlistItem({
    required this.id,
    required this.title,
    this.arabicTitle,
    this.imagePath,
    this.imageUrl,
    this.bannerPath,
    this.bannerUrl,
    this.youtubeThumbPath,
    this.youtubeUrl,
    this.malId,
    this.format,
    this.episodes,
    this.genres,
    this.studios,
    this.synopsis,
    this.arabicSynopsis,
    this.score,
    this.releaseDate,
    required this.addedAt,
    this.notes,
    this.priority = 1,
    this.status = 'planned',
    this.customTags = const [],
    this.openCount = 0,
  });

  String get displayTitle {
    if (arabicTitle != null && arabicTitle!.trim().isNotEmpty) {
      return arabicTitle!;
    }
    return title;
  }

  String get priorityLabel {
    switch (priority) {
      case 2:
        return 'عالية';
      case 0:
        return 'منخفضة';
      default:
        return 'متوسطة';
    }
  }

  String get statusLabel {
    switch (status) {
      case 'watching':
        return 'أشاهده';
      case 'paused':
        return 'متوقف';
      case 'dropped':
        return 'متروك';
      default:
        return 'مخطط';
    }
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'arabicTitle': arabicTitle,
        'imagePath': imagePath,
        'imageUrl': imageUrl,
        'bannerPath': bannerPath,
        'bannerUrl': bannerUrl,
        'youtubeThumbPath': youtubeThumbPath,
        'youtubeUrl': youtubeUrl,
        'malId': malId,
        'format': format,
        'episodes': episodes,
        'genres': genres,
        'studios': studios,
        'synopsis': synopsis,
        'arabicSynopsis': arabicSynopsis,
        'score': score,
        'releaseDate': releaseDate?.toIso8601String(),
        'addedAt': addedAt.toIso8601String(),
        'notes': notes,
        'priority': priority,
        'status': status,
        'customTags': customTags,
        'openCount': openCount,
      };

  factory WatchlistItem.fromJson(Map<String, dynamic> json) => WatchlistItem(
        id: json['id'] as String,
        title: json['title'] as String? ?? 'بدون اسم',
        arabicTitle: json['arabicTitle'] as String?,
        imagePath: json['imagePath'] as String?,
        imageUrl: json['imageUrl'] as String?,
        bannerPath: json['bannerPath'] as String?,
        bannerUrl: json['bannerUrl'] as String?,
        youtubeThumbPath: json['youtubeThumbPath'] as String?,
        youtubeUrl: json['youtubeUrl'] as String?,
        malId: json['malId'] as int?,
        format: json['format'] as String?,
        episodes: json['episodes'] as int?,
        genres: json['genres'] as String?,
        studios: json['studios'] as String?,
        synopsis: json['synopsis'] as String?,
        arabicSynopsis: json['arabicSynopsis'] as String?,
        score: (json['score'] as num?)?.toDouble(),
        releaseDate: json['releaseDate'] != null
            ? DateTime.tryParse(json['releaseDate'] as String)
            : null,
        addedAt: DateTime.tryParse(json['addedAt'] as String? ?? '') ??
            DateTime.now(),
        notes: json['notes'] as String?,
        priority: json['priority'] as int? ?? 1,
        status: json['status'] as String? ?? 'planned',
        customTags: (json['customTags'] as List?)
                ?.map((e) => e.toString())
                .toList() ??
            [],
        openCount: json['openCount'] as int? ?? 0,
      );

  WatchlistItem copyWith({
    String? title,
    String? arabicTitle,
    String? imagePath,
    String? imageUrl,
    String? bannerPath,
    String? bannerUrl,
    String? youtubeThumbPath,
    String? youtubeUrl,
    int? malId,
    String? format,
    int? episodes,
    String? genres,
    String? studios,
    String? synopsis,
    String? arabicSynopsis,
    double? score,
    DateTime? releaseDate,
    String? notes,
    int? priority,
    String? status,
    List<String>? customTags,
    int? openCount,
  }) {
    return WatchlistItem(
      id: id,
      title: title ?? this.title,
      arabicTitle: arabicTitle ?? this.arabicTitle,
      imagePath: imagePath ?? this.imagePath,
      imageUrl: imageUrl ?? this.imageUrl,
      bannerPath: bannerPath ?? this.bannerPath,
      bannerUrl: bannerUrl ?? this.bannerUrl,
      youtubeThumbPath: youtubeThumbPath ?? this.youtubeThumbPath,
      youtubeUrl: youtubeUrl ?? this.youtubeUrl,
      malId: malId ?? this.malId,
      format: format ?? this.format,
      episodes: episodes ?? this.episodes,
      genres: genres ?? this.genres,
      studios: studios ?? this.studios,
      synopsis: synopsis ?? this.synopsis,
      arabicSynopsis: arabicSynopsis ?? this.arabicSynopsis,
      score: score ?? this.score,
      releaseDate: releaseDate ?? this.releaseDate,
      addedAt: addedAt,
      notes: notes ?? this.notes,
      priority: priority ?? this.priority,
      status: status ?? this.status,
      customTags: customTags ?? this.customTags,
      openCount: openCount ?? this.openCount,
    );
  }
}

// ══════════════════════════════════════════════════════════════
// Factory — تحويل RecommendationItem إلى WatchlistItem
// ══════════════════════════════════════════════════════════════
class WatchlistItemFactory {
  static WatchlistItem create(RecommendationItem item, String? imagePath) {
    return WatchlistItem(
      id: DateTime.now().microsecondsSinceEpoch.toString(),
      title: item.title,
      imagePath: imagePath,
      imageUrl: item.imageUrl,
      malId: item.malId,
      format: item.format,
      episodes: item.episodes,
      genres: item.genres,
      score: item.score,
      addedAt: DateTime.now(),
    );
  }
}