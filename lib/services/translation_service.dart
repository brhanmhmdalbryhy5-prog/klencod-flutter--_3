import 'dart:convert';
import 'package:http/http.dart' as http;

class TranslationService {
  static final Map<String, String> _cache = {};

  static const Map<String, String> _genresMap = {
    'Action': 'أكشن',
    'Adventure': 'مغامرة',
    'Comedy': 'كوميدي',
    'Drama': 'دراما',
    'Fantasy': 'فانتازيا',
    'Horror': 'رعب',
    'Mahou Shoujo': 'فتيات سحر',
    'Mecha': 'ميكا',
    'Music': 'موسيقي',
    'Mystery': 'غموض',
    'Psychological': 'نفسي',
    'Romance': 'رومانسي',
    'Sci-Fi': 'خيال علمي',
    'Slice of Life': 'شريحة من الحياة',
    'Sports': 'رياضة',
    'Supernatural': 'قوى خارقة',
    'Thriller': 'إثارة',
    'Ecchi': 'إيتشي',
    'Hentai': 'للبالغين',
    'School': 'مدرسي',
    'Shounen': 'شونين',
    'Seinen': 'سينين',
    'Shoujo': 'شوجو',
    'Josei': 'جوسي',
    'Historical': 'تاريخي',
    'Military': 'حربي',
    'Space': 'فضاء',
    'Police': 'بوليسي',
    'Family': 'عائلي',
    'Game': 'ألعاب',
    'Martial Arts': 'فنون قتالية',
    'Samurai': 'ساموراي',
    'Demons': 'شياطين',
    'Isekai': 'إيسيكاي',
    'Vampire': 'فامباير',
    'Magic': 'سحر',
    'Kids': 'أطفال',
    'Parody': 'محاكاة ساخرة',
    'Cars': 'سيارات',
    'Dementia': 'خرف',
    'Harem': 'حريم',
    'Reverse Harem': 'حريم معكوس',
    'Yaoi': 'ياوي',
    'Yuri': 'يوري',
    'Gore': 'دموي',
    'Survival': 'بقاء',
    'Time Travel': 'السفر بالزمن',
    'Cyberpunk': 'سايبر بانك',
    'Post-Apocalyptic': 'ما بعد الكارثة',
  };

  /// ترجمة النص من الإنجليزية للعربية
  static Future<String> translate(
    String text, {
    String from = 'en',
    String to = 'ar',
  }) async {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return '';

    // تحقق من الكاش
    final cacheKey = '$from|$to|$trimmed';
    if (_cache.containsKey(cacheKey)) {
      return _cache[cacheKey]!;
    }

    // إذا كان النص إنجليزي قصير جداً، حاول الترجمة
    try {
      // تقسيم النص الطويل إلى أجزاء (Google Translate limit ~5000 char)
      final chunks = _splitText(trimmed, 4000);
      final translated = <String>[];

      for (final chunk in chunks) {
        final result = await _translateChunk(chunk, from, to);
        translated.add(result);
      }

      final finalResult = translated.join(' ');
      _cache[cacheKey] = finalResult;
      return finalResult;
    } catch (_) {
      return text;
    }
  }

  static List<String> _splitText(String text, int maxLen) {
    if (text.length <= maxLen) return [text];
    final chunks = <String>[];
    final words = text.split(' ');
    final current = StringBuffer();

    for (final word in words) {
      if (current.length + word.length + 1 > maxLen) {
        chunks.add(current.toString().trim());
        current.clear();
      }
      current.write('$word ');
    }
    if (current.isNotEmpty) chunks.add(current.toString().trim());
    return chunks;
  }

  static Future<String> _translateChunk(
      String text, String from, String to) async {
    final url = 'https://translate.googleapis.com/translate_a/single'
        '?client=gtx&sl=$from&tl=$to&dt=t&q=${Uri.encodeComponent(text)}';

    final res = await http.get(
      Uri.parse(url),
      headers: {
        'User-Agent': 'Mozilla/5.0 (Linux; Android 10) AppleWebKit/537.36',
      },
    ).timeout(const Duration(seconds: 12));

    if (res.statusCode != 200) throw Exception('HTTP ${res.statusCode}');

    final data = jsonDecode(utf8.decode(res.bodyBytes));

    if (data is! List || data.isEmpty) return text;

    final first = data[0];
    if (first is! List) return text;

    final buffer = StringBuffer();
    for (final segment in first) {
      if (segment is List && segment.isNotEmpty) {
        buffer.write(segment[0]?.toString() ?? '');
      }
    }

    return buffer.toString();
  }

  /// ترجمة قائمة أنواع إلى العربية (بدون اتصال)
  static String translateGenres(String genres) {
    if (genres.isEmpty) return '';
    return genres
        .split(RegExp(r'[,،]'))
        .map((g) => g.trim())
        .where((g) => g.isNotEmpty)
        .map((g) => _genresMap[g] ?? g)
        .join('، ');
  }

  /// تنظيف النص من وسوم HTML
  static String cleanHtml(String text) {
    return text
        .replaceAll(RegExp(r'<br\s*/?>'), '\n')
        .replaceAll(RegExp(r'<[^>]*>'), '')
        .replaceAll(RegExp(r'&amp;'), '&')
        .replaceAll(RegExp(r'&quot;'), '"')
        .replaceAll(RegExp(r'&#039;'), "'")
        .replaceAll(RegExp(r'&lt;'), '<')
        .replaceAll(RegExp(r'&gt;'), '>')
        .trim();
  }

  static void clearCache() => _cache.clear();
}