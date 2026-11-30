import 'dart:async';
import 'package:flutter/material.dart';

class LiveCountdown extends StatefulWidget {
  final DateTime targetDate;
  final bool compact;
  final bool showSeconds;
  final Color? color;

  const LiveCountdown({
    super.key,
    required this.targetDate,
    this.compact = true,
    this.showSeconds = false,
    this.color,
  });

  @override
  State<LiveCountdown> createState() => _LiveCountdownState();
}

class _LiveCountdownState extends State<LiveCountdown> {
  Timer? _timer;
  Duration _remaining = Duration.zero;

  @override
  void initState() {
    super.initState();
    _tick();
    _timer = Timer.periodic(
      Duration(seconds: widget.showSeconds ? 1 : 60),
      (_) => _tick(),
    );
  }

  void _tick() {
    final now = DateTime.now();
    final target = DateTime(
      widget.targetDate.year,
      widget.targetDate.month,
      widget.targetDate.day,
    );
    if (mounted) {
      setState(() => _remaining = target.difference(now));
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  bool get _hasStarted => _remaining.isNegative;

  int get _daysDiff {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final targetDay = DateTime(
      widget.targetDate.year,
      widget.targetDate.month,
      widget.targetDate.day,
    );
    return targetDay.difference(today).inDays;
  }

  String get _daysText {
    if (_hasStarted) return 'بدأ العرض';
    if (_daysDiff == 0) return 'اليوم!';
    if (_daysDiff == 1) return 'غداً';
    return 'بعد $_daysDiff يوم';
  }

  @override
  Widget build(BuildContext context) {
    final color = widget.color ?? Colors.orangeAccent;

    if (_hasStarted) {
      return _chip('🎬 بدأ العرض', Icons.play_circle_outline,
          Colors.greenAccent, compact: widget.compact);
    }

    if (_daysDiff == 0) {
      return _chip('🎉 اليوم! باقي ${_remaining.inHours}س',
          Icons.celebration, Colors.greenAccent, compact: widget.compact);
    }

    if (widget.compact) {
      return _chip(_daysText, Icons.timer, color, compact: true);
    }

    return _bigDisplay(color);
  }

  Widget _chip(String text, IconData icon, Color color,
      {required bool compact}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: color.withOpacity(0.15),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: color.withOpacity(0.5)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 12, color: color),
          const SizedBox(width: 4),
          Text(
            text,
            style: TextStyle(
              color: color,
              fontSize: 10,
              fontWeight: FontWeight.bold,
            ),
          ),
        ],
      ),
    );
  }

  Widget _bigDisplay(Color color) {
    final days = _remaining.inDays;
    final hours = _remaining.inHours % 24;
    final minutes = _remaining.inMinutes % 60;
    final seconds = _remaining.inSeconds % 60;

    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
      children: [
        _timeBox('$days', 'يوم', color),
        _timeBox('$hours', 'ساعة', color),
        _timeBox('$minutes', 'دقيقة', color),
        if (widget.showSeconds) _timeBox('$seconds', 'ثانية', color),
      ],
    );
  }

  Widget _timeBox(String value, String label, Color color) {
    return Column(
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: [color.withOpacity(0.25), color.withOpacity(0.05)],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: color.withOpacity(0.5)),
            boxShadow: [
              BoxShadow(
                color: color.withOpacity(0.2),
                blurRadius: 8,
                spreadRadius: 1,
              ),
            ],
          ),
          child: Text(
            value,
            style: TextStyle(
              color: color,
              fontSize: 22,
              fontWeight: FontWeight.w900,
            ),
          ),
        ),
        const SizedBox(height: 4),
        Text(
          label,
          style: const TextStyle(color: Colors.white54, fontSize: 10),
        ),
      ],
    );
  }
}