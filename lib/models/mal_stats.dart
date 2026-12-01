import 'package:flutter/material.dart';

class MalStats {
  final int? aniListId;
  final int? malId;
  final String title;

  // Rankings
  final int? rankedRank;
  final int? rankedYear;
  final int? popularRank;
  final int? ratedRank;

  // Numbers
  final int? popularity;
  final int? favourites;

  // Scores
  final double? meanScore;
  final double? averageScore;

  // Score distribution (index 0=10%, 9=100%)
  final List<int> scoreDistribution;

  // Keys: CURRENT, COMPLETED, DROPPED, PAUSED, PLANNING
  final Map<String, int> statusDistribution;

  final DateTime cachedAt;

  const MalStats({
    this.aniListId,
    this.malId,
    required this.title,
    this.rankedRank,
    this.rankedYear,
    this.popularRank,
    this.ratedRank,
    this.popularity,
    this.favourites,
    this.meanScore,
    this.averageScore,
    required this.scoreDistribution,
    required this.statusDistribution,
    required this.cachedAt,
  });

  int get totalUsers =>
      statusDistribution.values.fold(0, (a, b) => a + b);

  int get totalScores =>
      scoreDistribution.fold(0, (a, b) => a + b);

  static const Map<String, String> statusLabels = {
    'CURRENT': 'يشاهد الآن',
    'COMPLETED': 'مكتمل',
    'DROPPED': 'متروك',
    'PAUSED': 'متوقف',
    'PLANNING': 'مخطط',
  };

  static const Map<String, IconData> statusIcons = {
    'CURRENT': Icons.play_circle,
    'COMPLETED': Icons.check_circle,
    'DROPPED': Icons.cancel,
    'PAUSED': Icons.pause_circle,
    'PLANNING': Icons.bookmark,
  };

  static const Map<String, Color> statusColors = {
    'CURRENT': Colors.cyan,
    'COMPLETED': Colors.greenAccent,
    'DROPPED': Colors.redAccent,
    'PAUSED': Colors.orangeAccent,
    'PLANNING': Colors.purpleAccent,
  };

  bool isStale({Duration maxAge = const Duration(days: 7)}) {
    return DateTime.now().difference(cachedAt) > maxAge;
  }

  Map<String, dynamic> toJson() => {
        'aniListId': aniListId,
        'malId': malId,
        'title': title,
        'rankedRank': rankedRank,
        'rankedYear': rankedYear,
        'popularRank': popularRank,
        'ratedRank': ratedRank,
        'popularity': popularity,
        'favourites': favourites,
        'meanScore': meanScore,
        'averageScore': averageScore,
        'scoreDistribution': scoreDistribution,
        'statusDistribution': statusDistribution,
        'cachedAt': cachedAt.toIso8601String(),
      };

  factory MalStats.fromJson(Map<String, dynamic> json) => MalStats(
        aniListId: json['aniListId'] as int?,
        malId: json['malId'] as int?,
        title: json['title'] as String? ?? '',
        rankedRank: json['rankedRank'] as int?,
        rankedYear: json['rankedYear'] as int?,
        popularRank: json['popularRank'] as int?,
        ratedRank: json['ratedRank'] as int?,
        popularity: json['popularity'] as int?,
        favourites: json['favourites'] as int?,
        meanScore: (json['meanScore'] as num?)?.toDouble(),
        averageScore: (json['averageScore'] as num?)?.toDouble(),
        scoreDistribution:
            (json['scoreDistribution'] as List?)?.cast<int>() ?? [],
        statusDistribution: (json['statusDistribution'] as Map?)
                ?.map((k, v) => MapEntry(k.toString(), (v as num).toInt())) ??
            {},
        cachedAt: DateTime.tryParse(json['cachedAt'] as String? ?? '') ??
            DateTime.now(),
      );
}