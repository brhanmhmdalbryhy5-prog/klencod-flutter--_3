import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../main.dart';
import '../models/anime.dart';
import '../models/anime_extra.dart';
import '../services/anime_extra_service.dart';

class TrailerScreen extends StatefulWidget {
  final Anime anime;
  const TrailerScreen({super.key, required this.anime});

  @override
  State<TrailerScreen> createState() => _TrailerScreenState();
}

class _TrailerScreenState extends State<TrailerScreen> {
  AnimeTrailer? _trailer;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final t = await AnimeExtraService().fetchTrailer(widget.anime);
    if (!mounted) return;
    setState(() { _trailer = t; _loading = false; });
  }

  Future<void> _open() async {
    if (_trailer == null) return;
    final uri = Uri.parse(_trailer!.youtubeUrl);
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  @override
  Widget build(BuildContext context) {
    final c = primaryColorNotifier.value;
    return Scaffold(
      backgroundColor: const Color(0xFF111318),
      appBar: AppBar(backgroundColor: c, foregroundColor: Colors.white, title: Text('الإعلان الرسمي — ${widget.anime.title}', maxLines: 1, overflow: TextOverflow.ellipsis), centerTitle: true),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _trailer == null
              ? Center(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(Icons.videocam_off, size: 70, color: Colors.white24),
                      const SizedBox(height: 16),
                      const Text('لا يوجد إعلان لهذا الأنمي', style: TextStyle(fontSize: 16, color: Colors.white70)),
                    ],
                  ),
                )
              : Column(
                  children: [
                    Expanded(
                      child: GestureDetector(
                        onTap: _open,
                        child: Center(
                          child: Stack(alignment: Alignment.center, children: [
                            AspectRatio(
                              aspectRatio: 16 / 9,
                              child: CachedNetworkImage(
                                imageUrl: _trailer!.thumbnail,
                                fit: BoxFit.cover,
                              ),
                            ),
                            Container(
                              padding: const EdgeInsets.all(20),
                              decoration: const BoxDecoration(color: Colors.black54, shape: BoxShape.circle),
                              child: const Icon(Icons.play_arrow, size: 60, color: Colors.white),
                            ),
                          ]),
                        ),
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.all(16),
                      color: const Color(0xFF1B1F28),
                      child: Column(
                        children: [
                          Text(widget.anime.title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold), textAlign: TextAlign.center),
                          const SizedBox(height: 8),
                          SizedBox(
                            width: double.infinity,
                            child: FilledButton.icon(
                              onPressed: _open,
                              style: FilledButton.styleFrom(backgroundColor: Colors.redAccent, padding: const EdgeInsets.symmetric(vertical: 14)),
                              icon: const Icon(Icons.play_circle),
                              label: const Text('تشغيل على YouTube'),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
    );
  }
}