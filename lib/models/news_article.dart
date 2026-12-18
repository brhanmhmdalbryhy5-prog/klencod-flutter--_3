class NewsArticle {
  final String id;
  final String title;
  final String link;
  final String? imageUrl;
  final String? imagePath;
  final String? description;
  final String? content;
  final DateTime publishedAt;
  final String source;
  final String? author;

  const NewsArticle({
    required this.id,
    required this.title,
    required this.link,
    this.imageUrl,
    this.imagePath,
    this.description,
    this.content,
    required this.publishedAt,
    required this.source,
    this.author,
  });

  /// ملخص قصير للعرض
  String get shortDescription {
    final text = description ?? content ?? '';
    final cleaned = text.replaceAll(RegExp(r'<[^>]*>'), '').trim();
    if (cleaned.length <= 150) return cleaned;
    return '${cleaned.substring(0, 150)}...';
  }

  /// النص الكامل بدون HTML
  String get plainText {
    final text = description ?? content ?? '';
    return text.replaceAll(RegExp(r'<[^>]*>'), '').trim();
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'link': link,
        'imageUrl': imageUrl,
        'imagePath': imagePath,
        'description': description,
        'content': content,
        'publishedAt': publishedAt.millisecondsSinceEpoch,
        'source': source,
        'author': author,
      };

  factory NewsArticle.fromJson(Map<String, dynamic> json) => NewsArticle(
        id: json['id']?.toString() ?? '',
        title: json['title']?.toString() ?? '',
        link: json['link']?.toString() ?? '',
        imageUrl: json['imageUrl']?.toString(),
        imagePath: json['imagePath']?.toString(),
        description: json['description']?.toString(),
        content: json['content']?.toString(),
        publishedAt: DateTime.fromMillisecondsSinceEpoch(
          (json['publishedAt'] as num?)?.toInt() ?? 0,
        ),
        source: json['source']?.toString() ?? '',
        author: json['author']?.toString(),
      );
}