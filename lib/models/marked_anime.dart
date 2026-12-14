class MarkedAnime {
  final int malId;
  final String title;
  final String? arabicTitle;
  final String? imageUrl;
  final String? imagePath;
  final DateTime releaseDate;
  final DateTime markedAt;
  final DateTime? notifiedAt;

  const MarkedAnime({
    required this.malId,
    required this.title,
    this.arabicTitle,
    this.imageUrl,
    this.imagePath,
    required this.releaseDate,
    required this.markedAt,
    this.notifiedAt,
  });

  bool get isNotified => notifiedAt != null;
  bool get isReleased => DateTime.now().isAfter(releaseDate);
  bool get isPending => !isReleased;

  int get daysSinceRelease =>
      DateTime.now().difference(releaseDate).inDays;

  String get displayTitle =>
      (arabicTitle != null && arabicTitle!.isNotEmpty)
          ? arabicTitle!
          : title;

  Map<String, dynamic> toJson() => {
        'malId': malId,
        'title': title,
        'arabicTitle': arabicTitle,
        'imageUrl': imageUrl,
        'imagePath': imagePath,
        'releaseDate': releaseDate.millisecondsSinceEpoch,
        'markedAt': markedAt.millisecondsSinceEpoch,
        'notifiedAt': notifiedAt?.millisecondsSinceEpoch,
      };

  factory MarkedAnime.fromJson(Map<String, dynamic> json) => MarkedAnime(
        malId: (json['malId'] as num?)?.toInt() ?? 0,
        title: json['title']?.toString() ?? '',
        arabicTitle: json['arabicTitle']?.toString(),
        imageUrl: json['imageUrl']?.toString(),
        imagePath: json['imagePath']?.toString(),
        releaseDate: DateTime.fromMillisecondsSinceEpoch(
            (json['releaseDate'] as num?)?.toInt() ?? 0),
        markedAt: DateTime.fromMillisecondsSinceEpoch(
            (json['markedAt'] as num?)?.toInt() ?? 0),
        notifiedAt: json['notifiedAt'] != null
            ? DateTime.fromMillisecondsSinceEpoch(
                (json['notifiedAt'] as num).toInt())
            : null,
      );

  MarkedAnime copyWith({
    DateTime? notifiedAt,
    String? arabicTitle,
    String? imageUrl,
    String? imagePath,
    DateTime? releaseDate,
  }) =>
      MarkedAnime(
        malId: malId,
        title: title,
        arabicTitle: arabicTitle ?? this.arabicTitle,
        imageUrl: imageUrl ?? this.imageUrl,
        imagePath: imagePath ?? this.imagePath,
        releaseDate: releaseDate ?? this.releaseDate,
        markedAt: markedAt,
        notifiedAt: notifiedAt ?? this.notifiedAt,
      );
}