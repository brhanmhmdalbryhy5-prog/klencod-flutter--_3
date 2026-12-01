class AnimeTrailer {
  final String id;
  final String site;
  final String thumbnail;
  const AnimeTrailer({required this.id, required this.site, required this.thumbnail});
  String get youtubeUrl => site == 'youtube'
      ? 'https://www.youtube.com/watch?v=$id'
      : 'https://www.dailymotion.com/video/$id';
}

class RecommendationItem {
  final int malId;
  final String title;
  final String? imageUrl;
  final String? bannerUrl;
  final String? format;
  final int? episodes;
  final double? score;
  final String? genres;
  const RecommendationItem({required this.malId, required this.title, this.imageUrl, this.bannerUrl, this.format, this.episodes, this.score, this.genres});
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
  const CharacterDetail({required this.id, required this.name, this.nativeName, this.imageUrl, this.description, this.gender, this.age, this.bloodType, this.dateOfBirth, this.favourites = 0, this.role = 'SUPPORTING', this.voiceActors = const []});
}

class AiringItem {
  final int mediaId;
  final String title;
  final String? imageUrl;
  final int episode;
  final DateTime airingAt;
  const AiringItem({required this.mediaId, required this.title, this.imageUrl, required this.episode, required this.airingAt});
  Duration get timeUntil => airingAt.difference(DateTime.now());
  bool get isToday {
    final now = DateTime.now();
    return airingAt.year == now.year && airingAt.month == now.month && airingAt.day == now.day;
  }
  String get dayLabel {
    final days = ['الاثنين', 'الثلاثاء', 'الأربعاء', 'الخميس', 'الجمعة', 'السبت', 'الأحد'];
    return days[airingAt.weekday - 1];
  }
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
  const SearchFilters({
    this.genres = const {},
    this.season,
    this.seasonYear,
    this.format,
    this.status,
    this.minEpisodes,
    this.minScore,
    this.sortBy = 'POPULARITY_DESC',
  });
  bool get isEmpty => genres.isEmpty && season == null && seasonYear == null && format == null && status == null && minEpisodes == null && minScore == null;
}