import 'dart:convert';

import 'package:flutter/foundation.dart';

/// Shared by the JSON import screens: sample payload, the AI prompt users can
/// paste into a chatbot, and a tolerant parser for the result.
class JsonImportHelper {
  JsonImportHelper._();

  static const String sampleJson = '''[
  {
    "word": "serendipity",
    "translation": "tasodifiy yaxshi narsa topish",
    "example": "Meeting her was pure serendipity."
  }
]''';

  static const String aiPromptTemplate = '''Quyidagi so'zlarni berilgan JSON formatiga o'tkazib ber. Har bir so'z uchun inglizcha so'z (word), o'zbekcha tarjimasi (translation) va inglizcha misol gap (example) bo'lsin. Faqat toza JSON formatida javob qaytar (boshqa hech qanday izoh yoki belgilarsiz):

[
  {
    "word": "serendipity",
    "translation": "tasodifiy yaxshi narsa topish",
    "example": "Meeting her was pure serendipity."
  }
]

So'zlar ro'yxati:
''';

  static List<Map<String, dynamic>> parse(String rawText) {
    var text = rawText.trim();
    if (text.isEmpty) return [];

    // Strip markdown fences
    text = text.replaceAll(RegExp(r'```json\s*', caseSensitive: false), '');
    text = text.replaceAll(RegExp(r'```\s*'), '');

    final startBracket = text.indexOf('[');
    final endBracket = text.lastIndexOf(']');

    if (startBracket != -1 && endBracket != -1 && endBracket > startBracket) {
      text = text.substring(startBracket, endBracket + 1);
    } else {
      final startBrace = text.indexOf('{');
      final endBrace = text.lastIndexOf('}');
      if (startBrace != -1 && endBrace != -1 && endBrace > startBrace) {
        text = text.substring(startBrace, endBrace + 1);
      }
    }

    try {
      final parsed = jsonDecode(text);
      if (parsed is List) {
        return parsed
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
      } else if (parsed is Map) {
        return [Map<String, dynamic>.from(parsed)];
      }
    } catch (e) {
      debugPrint('JSON parse error: $e');
    }
    return [];
  }

}
