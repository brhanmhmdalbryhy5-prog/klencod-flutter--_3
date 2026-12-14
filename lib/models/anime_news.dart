class AnimeNews {
  final String id;
  final int malId;
  final String title;
  final String? arabicTitle;
  final String? imageUrl;
  final String? imagePath;
  final DateTime releaseDate;
  final String format;
  final int episodes;
  final String genres;
  final String studios;
  final String synopsis;
  final String? arabicSynopsis;
  final double? score;
  final DateTime fetchedAt;

  AnimeNews({
    required this.id,
    required this.malId,
    required this.title,
    this.arabicTitle,
    this.imageUrl,
    this.imagePath,
    required this.releaseDate,
    required this.format,
    required this.episodes,
    required this.genres,
    required this.studios,
    required this.synopsis,
    this.arabicSynopsis,
    this.score,
    required this.fetchedAt,
  });

  // 🆕 عرض الاسم العربي إن وُجد
  String get displayTitle =>
      (arabicTitle != null && arabicTitle!.trim().isNotEmpty)
          ? arabicTitle!
          : title;

  // 🆕 عرض الملخص العربي إن وُجد
  String get displaySynopsis =>
      (arabicSynopsis != null && arabicSynopsis!.trim().isNotEmpty)
          ? arabicSynopsis!
          : synopsis;

  Map<String, dynamic> toJson() => {
        'id': id,
        'malId': malId,
        'title': title,
        'arabicTitle': arabicTitle,
        'imageUrl': imageUrl,
        'imagePath': imagePath,
        'releaseDate': releaseDate.toIso8601String(),
        'format': format,
        'episodes': episodes,
        'genres': genres,
        'studios': studios,
        'synopsis': synopsis,
        'arabicSynopsis': arabicSynopsis,
        'score': score,
        'fetchedAt': fetchedAt.toIso8601String(),
      };

  factory AnimeNews.fromJson(Map<String, dynamic> json) => AnimeNews(
        id: json['id'] as String,
        malId: json['malId'] as int,
        title: json['title'] as String? ?? 'بدون اسم',
        arabicTitle: json['arabicTitle'] as String?,
        imageUrl: json['imageUrl'] as String?,
        imagePath: json['imagePath'] as String?,
        releaseDate: DateTime.parse(json['releaseDate'] as String),
        format: json['format'] as String? ?? '',
        episodes: json['episodes'] as int? ?? 0,
        genres: json['genres'] as String? ?? '',
        studios: json['studios'] as String? ?? '',
        synopsis: json['synopsis'] as String? ?? '',
        arabicSynopsis: json['arabicSynopsis'] as String?,
        score: (json['score'] as num?)?.toDouble(),
        fetchedAt: DateTime.parse(json['fetchedAt'] as String),
      );

  AnimeNews copyWith({
    String? arabicTitle,
    String? arabicSynopsis,
  }) {
    return AnimeNews(
      id: id,
      malId: malId,
      title: title,
      arabicTitle: arabicTitle ?? this.arabicTitle,
      imageUrl: imageUrl,
      imagePath: imagePath,
      releaseDate: releaseDate,
      format: format,
      episodes: episodes,
      genres: genres,
      studios: studios,
      synopsis: synopsis,
      arabicSynopsis: arabicSynopsis ?? this.arabicSynopsis,
      score: score,
      fetchedAt: fetchedAt,
    );
  }

  // ══════════════════════════════════════════════════════════════
  // العد التنازلي (بدون إنترنت)
  // ══════════════════════════════════════════════════════════════
  Duration get timeRemaining => releaseDate.difference(DateTime.now());

  bool get isSoon => timeRemaining.inDays >= 0 && timeRemaining.inDays <= 30;

  // 🆕 نزل بالفعل (تاريخ النزول مضى)
  bool get isReleased => timeRemaining.isNegative;

  String get timeRemainingText {
    final d = timeRemaining;
    if (d.isNegative) return 'معروض';
    if (d.inDays > 0) return 'بعد ${d.inDays} يوم';
    if (d.inHours > 0) return 'بعد ${d.inHours} ساعة';
    return 'بعد ${d.inMinutes} دقيقة';
  }
}