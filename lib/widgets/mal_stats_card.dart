import 'package:flutter/material.dart';

import '../models/mal_stats.dart';

class MalStatsCard extends StatelessWidget {
  final MalStats stats;
  final Color primaryColor;
  final VoidCallback? onRefresh;

  const MalStatsCard({
    super.key,
    required this.stats,
    required this.primaryColor,
    this.onRefresh,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [
            primaryColor.withOpacity(0.15),
            const Color(0xFF1B1F28),
          ],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: primaryColor.withOpacity(0.4)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // ══════ الرأس ══════
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: primaryColor.withOpacity(0.2),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(Icons.analytics,
                    color: primaryColor, size: 20),
              ),
              const SizedBox(width: 10),
              const Expanded(
                child: Text(
                  'إحصائيات MyAnimeList',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.bold,
                    color: Colors.white,
                  ),
                ),
              ),
              if (onRefresh != null)
                IconButton(
                  tooltip: 'تحديث',
                  icon: Icon(Icons.refresh,
                      color: primaryColor, size: 20),
                  onPressed: onRefresh,
                  constraints: const BoxConstraints(),
                  padding: EdgeInsets.zero,
                ),
            ],
          ),
          const SizedBox(height: 16),

          // ══════ الترتيبات ══════
          if (stats.rankedRank != null ||
              stats.popularRank != null ||
              stats.ratedRank != null) ...[
            Row(
              children: [
                if (stats.rankedRank != null)
                  Expanded(
                    child: _rankBadge(
                      icon: Icons.emoji_events,
                      title: 'ترتيب عالمي',
                      value: '#${_formatNumber(stats.rankedRank!)}',
                      color: const Color(0xFFFFD700),
                    ),
                  ),
                if (stats.rankedRank != null &&
                    (stats.ratedRank != null ||
                        stats.popularRank != null))
                  const SizedBox(width: 8),
                if (stats.ratedRank != null)
                  Expanded(
                    child: _rankBadge(
                      icon: Icons.star,
                      title: 'ترتيب التقييم',
                      value: '#${_formatNumber(stats.ratedRank!)}',
                      color: const Color(0xFFFFC857),
                    ),
                  ),
                if (stats.ratedRank != null && stats.popularRank != null)
                  const SizedBox(width: 8),
                if (stats.popularRank != null)
                  Expanded(
                    child: _rankBadge(
                      icon: Icons.people,
                      title: 'الشعبية',
                      value: '#${_formatNumber(stats.popularRank!)}',
                      color: Colors.cyan,
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 12),
          ],

          // ══════ الأرقام الكبيرة ══════
          Row(
            children: [
              if (stats.popularity != null)
                Expanded(
                  child: _bigNumber(
                    icon: Icons.groups,
                    value: _formatNumber(stats.popularity!),
                    label: 'أعضاء',
                    color: Colors.purpleAccent,
                  ),
                ),
              if (stats.popularity != null && stats.favourites != null)
                const SizedBox(width: 8),
              if (stats.favourites != null)
                Expanded(
                  child: _bigNumber(
                    icon: Icons.favorite,
                    value: _formatNumber(stats.favourites!),
                    label: 'مفضلة',
                    color: const Color(0xFFFF5364),
                  ),
                ),
              if (stats.favourites != null && stats.meanScore != null)
                const SizedBox(width: 8),
              if (stats.meanScore != null)
                Expanded(
                  child: _bigNumber(
                    icon: Icons.star_rounded,
                    value: stats.meanScore!.toStringAsFixed(1),
                    label: 'المتوسط',
                    color: const Color(0xFFFFC857),
                  ),
                ),
            ],
          ),

          // ══════ توزيع التقييمات ══════
          if (stats.totalScores > 0) ...[
            const SizedBox(height: 20),
            Row(children: [
              Icon(Icons.bar_chart,
                  color: primaryColor, size: 18),
              const SizedBox(width: 6),
              const Text('توزيع التقييمات',
                  style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.bold,
                      color: Colors.white)),
              const Spacer(),
              Text(
                '${_formatNumber(stats.totalScores)} تقييم',
                style: const TextStyle(
                    fontSize: 10, color: Colors.white54),
              ),
            ]),
            const SizedBox(height: 10),
            ...List.generate(10, (i) {
              // i=0 → score 10, i=9 → score 100
              final scoreValue = (i + 1) * 10;
              final count = stats.scoreDistribution[i];
              final percent =
                  stats.totalScores > 0 ? count / stats.totalScores : 0.0;

              return Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: _scoreBar(
                  score: scoreValue,
                  count: count,
                  percent: percent,
                  primaryColor: primaryColor,
                ),
              );
            }).reversed,
          ],

          // ══════ توزيع الحالات ══════
          if (stats.statusDistribution.isNotEmpty) ...[
            const SizedBox(height: 16),
            Row(children: [
              Icon(Icons.pie_chart,
                  color: primaryColor, size: 18),
              const SizedBox(width: 6),
              const Text('حالة المشاهدين',
                  style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.bold,
                      color: Colors.white)),
              const Spacer(),
              Text(
                '${_formatNumber(stats.totalUsers)} مستخدم',
                style: const TextStyle(
                    fontSize: 10, color: Colors.white54),
              ),
            ]),
            const SizedBox(height: 10),
            ..._buildStatusBars(),
          ],
        ],
      ),
    );
  }

  // ══════════════════════════════════════════════════════════════
  // مكونات فرعية
  // ══════════════════════════════════════════════════════════════
  Widget _rankBadge({
    required IconData icon,
    required String title,
    required String value,
    required Color color,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 6),
      decoration: BoxDecoration(
        color: color.withOpacity(0.1),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withOpacity(0.4)),
      ),
      child: Column(
        children: [
          Icon(icon, color: color, size: 20),
          const SizedBox(height: 4),
          Text(value,
              style: TextStyle(
                  color: color,
                  fontSize: 14,
                  fontWeight: FontWeight.w900)),
          Text(title,
              style:
                  const TextStyle(fontSize: 9, color: Colors.white54)),
        ],
      ),
    );
  }

  Widget _bigNumber({
    required IconData icon,
    required String value,
    required String label,
    required Color color,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 8),
      decoration: BoxDecoration(
        color: color.withOpacity(0.08),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: color.withOpacity(0.3)),
      ),
      child: Column(
        children: [
          Icon(icon, color: color, size: 22),
          const SizedBox(height: 6),
          Text(value,
              style: TextStyle(
                  color: color,
                  fontSize: 18,
                  fontWeight: FontWeight.w900)),
          const SizedBox(height: 2),
          Text(label,
              style:
                  const TextStyle(fontSize: 10, color: Colors.white60)),
        ],
      ),
    );
  }

  Widget _scoreBar({
    required int score,
    required int count,
    required double percent,
    required Color primaryColor,
  }) {
    final color = score >= 80
        ? Colors.greenAccent
        : score >= 60
            ? Colors.cyan
            : score >= 40
                ? Colors.amber
                : Colors.redAccent;

    return Row(
      children: [
        SizedBox(
          width: 28,
          child: Text('$score',
              textAlign: TextAlign.center,
              style: TextStyle(
                  fontSize: 10,
                  color: color,
                  fontWeight: FontWeight.bold)),
        ),
        const SizedBox(width: 6),
        Expanded(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: percent,
              minHeight: 8,
              backgroundColor: Colors.white10,
              valueColor: AlwaysStoppedAnimation<Color>(
                  color.withOpacity(0.7)),
            ),
          ),
        ),
        const SizedBox(width: 6),
        SizedBox(
          width: 42,
          child: Text(
            '${(percent * 100).toStringAsFixed(1)}%',
            style: const TextStyle(
                fontSize: 9, color: Colors.white54),
          ),
        ),
      ],
    );
  }

  List<Widget> _buildStatusBars() {
    final order = ['CURRENT', 'COMPLETED', 'PLANNING', 'PAUSED', 'DROPPED'];
    final total = stats.totalUsers;

    return order.map((key) {
      final count = stats.statusDistribution[key] ?? 0;
      if (count == 0) return const SizedBox.shrink();

      final percent = total > 0 ? count / total : 0.0;
      final color = MalStats.statusColors[key] ?? Colors.grey;
      final icon = MalStats.statusIcons[key] ?? Icons.circle;
      final label = MalStats.statusLabels[key] ?? key;

      return Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Row(
          children: [
            Icon(icon, color: color, size: 14),
            const SizedBox(width: 6),
            SizedBox(
              width: 70,
              child: Text(label,
                  style: const TextStyle(
                      fontSize: 10, color: Colors.white70)),
            ),
            Expanded(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: LinearProgressIndicator(
                  value: percent,
                  minHeight: 6,
                  backgroundColor: Colors.white10,
                  valueColor:
                      AlwaysStoppedAnimation<Color>(color),
                ),
              ),
            ),
            const SizedBox(width: 6),
            SizedBox(
              width: 60,
              child: Text(
                _formatNumber(count),
                textAlign: TextAlign.end,
                style: TextStyle(
                    fontSize: 9,
                    color: color,
                    fontWeight: FontWeight.bold),
              ),
            ),
          ],
        ),
      );
    }).toList();
  }

  String _formatNumber(int n) {
    if (n >= 1000000) {
      return '${(n / 1000000).toStringAsFixed(1)}M';
    }
    if (n >= 1000) {
      return '${(n / 1000).toStringAsFixed(1)}K';
    }
    return '$n';
  }
}