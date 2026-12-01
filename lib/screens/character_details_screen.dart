import 'dart:io';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../main.dart';
import '../models/anime_extra.dart';
import '../services/anime_extra_service.dart';

class CharacterDetailsScreen extends StatefulWidget {
  final int characterId;
  final String fallbackName;
  const CharacterDetailsScreen({super.key, required this.characterId, required this.fallbackName});

  @override
  State<CharacterDetailsScreen> createState() => _CharacterDetailsScreenState();
}

class _CharacterDetailsScreenState extends State<CharacterDetailsScreen> {
  CharacterDetail? _detail;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final d = await AnimeExtraService().fetchCharacterDetails(widget.characterId);
    if (!mounted) return;
    setState(() { _detail = d; _loading = false; });
  }

  @override
  Widget build(BuildContext context) {
    final c = primaryColorNotifier.value;
    return Scaffold(
      backgroundColor: const Color(0xFF111318),
      appBar: AppBar(backgroundColor: c, foregroundColor: Colors.white, title: const Text('تفاصيل الشخصية'), centerTitle: true),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _detail == null
              ? const Center(child: Text('تعذر جلب البيانات', style: TextStyle(color: Colors.white70)))
              : ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    Center(
                      child: ClipOval(
                        child: _detail!.imageUrl != null
                            ? CachedNetworkImage(imageUrl: _detail!.imageUrl!, width: 140, height: 140, fit: BoxFit.cover)
                            : Container(width: 140, height: 140, color: Colors.white10, child: Icon(Icons.person, size: 60, color: c)),
                      ),
                    ),
                    const SizedBox(height: 14),
                    Text(_detail!.name, textAlign: TextAlign.center, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
                    if (_detail!.nativeName != null) ...[
                      const SizedBox(height: 4),
                      Text(_detail!.nativeName!, textAlign: TextAlign.center, style: const TextStyle(fontSize: 14, color: Colors.white54)),
                    ],
                    const SizedBox(height: 16),
                    Wrap(spacing: 8, runSpacing: 8, alignment: WrapAlignment.center, children: [
                      if (_detail!.gender != null) _chip(Icons.person_outline, _detail!.gender!, c),
                      if (_detail!.age != null) _chip(Icons.cake, '${_detail!.age} سنة', c),
                      if (_detail!.bloodType != null) _chip(Icons.bloodtype, _detail!.bloodType!, c),
                      if (_detail!.dateOfBirth != null) _chip(Icons.calendar_today, _detail!.dateOfBirth!, c),
                      _chip(Icons.favorite, '${_detail!.favourites} مفضل', const Color(0xFFFF5364)),
                    ]),
                    if (_detail!.description != null && _detail!.description!.isNotEmpty) ...[
                      const SizedBox(height: 20),
                      Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(color: const Color(0xFF1B1F28), borderRadius: BorderRadius.circular(14)),
                        child: Text(_detail!.description!, style: const TextStyle(fontSize: 13, height: 1.7, color: Colors.white70)),
                      ),
                    ],
                  ],
                ),
    );
  }

  Widget _chip(IconData icon, String text, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: color.withOpacity(0.15),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: color.withOpacity(0.4)),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(icon, size: 14, color: color),
        const SizedBox(width: 5),
        Text(text, style: TextStyle(fontSize: 11, color: color, fontWeight: FontWeight.bold)),
      ]),
    );
  }
}