import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import 'api_key_store.dart';

class AiException implements Exception {
  final String message;
  const AiException(this.message);

  @override
  String toString() => message;
}

/// Thrown internally when a model name is unavailable so the next one is tried.
class _ModelUnavailable implements Exception {
  final String message;
  const _ModelUnavailable(this.message);
}

class AiWord {
  final String word;
  final String translation;
  final String? pronunciation;
  final String? definition;
  final String? example;
  final String? synonyms;
  final String? antonyms;

  const AiWord({
    required this.word,
    required this.translation,
    this.pronunciation,
    this.definition,
    this.example,
    this.synonyms,
    this.antonyms,
  });

  Map<String, dynamic> toImportMap() => {
    'word': word,
    'translation': translation,
    'pronunciation': pronunciation,
    'definition': definition,
    'synonyms': synonyms,
    'antonyms': antonyms,
    'example': example,
  };
}

class AiImage {
  final Uint8List bytes;
  final String mimeType;
  const AiImage(this.bytes, this.mimeType);

  static String detectMime(Uint8List bytes) {
    if (bytes.length > 4) {
      if (bytes[0] == 0x89 && bytes[1] == 0x50) return 'image/png';
      if (bytes[0] == 0x52 && bytes[1] == 0x49) return 'image/webp';
    }
    return 'image/jpeg';
  }
}

class AiService {
  AiService._();

  static const _timeout = Duration(seconds: 90);

  /// Groq vision capable models, tried in order.
  static const groqVisionModels = [
    'meta-llama/llama-4-scout-17b-16e-instruct',
    'meta-llama/llama-4-maverick-17b-128e-instruct',
  ];

  /// Groq text models, tried in order.
  static const groqTextModels = [
    'llama-3.3-70b-versatile',
    'llama-3.1-8b-instant',
  ];

  static const geminiModels = [
    'gemini-2.5-flash',
    'gemini-flash-latest',
    'gemini-2.0-flash',
  ];

  /// Groq limits base64 image requests to ~4MB.
  static const maxImageBytes = 3 * 1024 * 1024;

  static const _systemPrompt =
      '''You are a vocabulary assistant for Uzbek speakers who learn English.
Return ONLY a JSON object of this exact shape, with no commentary and no markdown:
{"words":[{"word":"","translation":"","pronunciation":"","definition":"","example":"","synonyms":[],"antonyms":[]}]}

Field rules:
- "word": the English word or phrase, in its dictionary form unless a phrase is shown.
- "translation": a short, natural Uzbek (Latin script) translation. If the source already shows a translation, reuse it.
- "pronunciation": IPA in slashes, e.g. /ˈmiːtɪŋ/. Empty string if unsure.
- "definition": one short English definition.
- "example": one natural English example sentence using the word.
- "synonyms" / "antonyms": up to 3 each, may be empty arrays.
- Never repeat a word. Never output an empty "word" or "translation".

When an image is provided:
- Look at the whole image carefully and detect ALL English words/phrases that match the user's request.
- If the user gives no request, list every distinct English vocabulary word in the image (skip numbers, page headers and obvious noise).
- If the user asks for bold, highlighted, underlined or circled words, return only those.
- Notebooks and handwriting are common: read them as accurately as you can.
- Do not invent words that are not in the image.

When no image is provided, generate vocabulary exactly as the user requests (respect the number of words they ask for; default to 10).''';

  static String _userPrompt(String? instruction, bool hasImage) {
    final text = instruction?.trim() ?? '';
    if (hasImage) {
      return text.isEmpty
          ? 'Extract all the English vocabulary words from this image.'
          : 'Request: $text\n\nApply this request to the image.';
    }
    return text;
  }

  /// Extracts or generates words using the chosen provider.
  static Future<List<AiWord>> extractWords({
    required AiProvider provider,
    required String apiKey,
    String? instruction,
    AiImage? image,
  }) async {
    if (image == null && (instruction == null || instruction.trim().isEmpty)) {
      throw const AiException('Rasm yoki so\'rov matnini kiriting.');
    }
    if (image != null && image.bytes.length > maxImageBytes) {
      throw const AiException('Rasm hajmi juda katta. Kichikroq rasm tanlang.');
    }

    final userPrompt = _userPrompt(instruction, image != null);
    final raw = switch (provider) {
      AiProvider.groq => await _callGroq(apiKey, userPrompt, image),
      AiProvider.gemini => await _callGemini(apiKey, userPrompt, image),
    };

    final words = parseWords(raw);
    if (words.isEmpty) {
      throw const AiException(
        'AI hech qanday so\'z topa olmadi. So\'rovni aniqroq yozib qayta urinib ko\'ring.',
      );
    }
    return words;
  }

  /// Checks that a key works without spending model tokens.
  static Future<void> testKey(AiProvider provider, String apiKey) async {
    final key = apiKey.trim();
    final http.Response res;
    try {
      res = await (switch (provider) {
        AiProvider.groq => http.get(
          Uri.parse('https://api.groq.com/openai/v1/models'),
          headers: {'Authorization': 'Bearer $key'},
        ),
        AiProvider.gemini => http.get(
          Uri.parse(
            'https://generativelanguage.googleapis.com/v1beta/models?pageSize=1',
          ),
          headers: {'x-goog-api-key': key},
        ),
      }).timeout(const Duration(seconds: 20));
    } on SocketException {
      throw const AiException('Internet bilan aloqa yo\'q.');
    } on TimeoutException {
      throw const AiException('Server javob bermadi. Qayta urinib ko\'ring.');
    } on http.ClientException {
      throw const AiException('Internet bilan aloqa yo\'q.');
    }
    if (res.statusCode == 200) return;
    throw _httpError(provider, res);
  }

  // ---------------------------------------------------------------- Groq

  static Future<String> _callGroq(
    String apiKey,
    String userPrompt,
    AiImage? image,
  ) async {
    final models = image != null ? groqVisionModels : groqTextModels;
    final Object content = image == null
        ? userPrompt
        : [
            {'type': 'text', 'text': userPrompt},
            {
              'type': 'image_url',
              'image_url': {
                'url':
                    'data:${image.mimeType};base64,${base64Encode(image.bytes)}',
              },
            },
          ];

    String? lastUnavailable;
    for (final model in models) {
      try {
        return await _groqRequest(apiKey, model, content, jsonMode: true);
      } on _ModelUnavailable catch (e) {
        lastUnavailable = e.message;
      }
    }
    throw AiException(
      lastUnavailable ??
          'Groq modellari hozir mavjud emas. Keyinroq urinib ko\'ring.',
    );
  }

  static Future<String> _groqRequest(
    String apiKey,
    String model,
    Object userContent, {
    required bool jsonMode,
  }) async {
    final body = <String, dynamic>{
      'model': model,
      'temperature': 0.2,
      'max_completion_tokens': 4096,
      'messages': [
        {'role': 'system', 'content': _systemPrompt},
        {'role': 'user', 'content': userContent},
      ],
      if (jsonMode) 'response_format': {'type': 'json_object'},
    };

    final http.Response res;
    try {
      res = await http
          .post(
            Uri.parse('https://api.groq.com/openai/v1/chat/completions'),
            headers: {
              'Authorization': 'Bearer $apiKey',
              'Content-Type': 'application/json',
            },
            body: jsonEncode(body),
          )
          .timeout(_timeout);
    } on SocketException {
      throw const AiException('Internet bilan aloqa yo\'q.');
    } on TimeoutException {
      throw const AiException(
        'Javob kutilganidan uzoq cho\'zildi. Qayta urinib ko\'ring.',
      );
    } on http.ClientException {
      throw const AiException('Internet bilan aloqa yo\'q.');
    }

    if (res.statusCode == 200) {
      final data = jsonDecode(utf8.decode(res.bodyBytes));
      final text = data['choices']?[0]?['message']?['content'];
      if (text is String && text.trim().isNotEmpty) return text;
      throw const AiException('AI bo\'sh javob qaytardi. Qayta urinib ko\'ring.');
    }

    final message = _errorMessage(res);
    final lower = message.toLowerCase();
    if (jsonMode &&
        res.statusCode == 400 &&
        lower.contains('response_format')) {
      return _groqRequest(apiKey, model, userContent, jsonMode: false);
    }
    if (res.statusCode == 404 ||
        lower.contains('decommissioned') ||
        lower.contains('does not exist') ||
        lower.contains('model_not_found')) {
      throw _ModelUnavailable('Groq modeli topilmadi ($model).');
    }
    throw _httpError(AiProvider.groq, res);
  }

  // -------------------------------------------------------------- Gemini

  static Future<String> _callGemini(
    String apiKey,
    String userPrompt,
    AiImage? image,
  ) async {
    final parts = <Map<String, dynamic>>[
      {'text': userPrompt},
      if (image != null)
        {
          'inlineData': {
            'mimeType': image.mimeType,
            'data': base64Encode(image.bytes),
          },
        },
    ];
    final body = jsonEncode({
      'systemInstruction': {
        'parts': [
          {'text': _systemPrompt},
        ],
      },
      'contents': [
        {'role': 'user', 'parts': parts},
      ],
      'generationConfig': {
        'temperature': 0.2,
        'responseMimeType': 'application/json',
      },
    });

    String? lastUnavailable;
    for (final model in geminiModels) {
      final http.Response res;
      try {
        res = await http
            .post(
              Uri.parse(
                'https://generativelanguage.googleapis.com/v1beta/models/$model:generateContent',
              ),
              headers: {
                'x-goog-api-key': apiKey,
                'Content-Type': 'application/json',
              },
              body: body,
            )
            .timeout(_timeout);
      } on SocketException {
        throw const AiException('Internet bilan aloqa yo\'q.');
      } on TimeoutException {
        throw const AiException(
          'Javob kutilganidan uzoq cho\'zildi. Qayta urinib ko\'ring.',
        );
      } on http.ClientException {
        throw const AiException('Internet bilan aloqa yo\'q.');
      }

      if (res.statusCode == 200) {
        final data = jsonDecode(utf8.decode(res.bodyBytes));
        final block = data['promptFeedback']?['blockReason'];
        if (block != null) {
          throw AiException('Gemini so\'rovni rad etdi ($block).');
        }
        final candParts = data['candidates']?[0]?['content']?['parts'];
        if (candParts is List) {
          final text = candParts
              .map((p) => p is Map ? p['text'] : null)
              .whereType<String>()
              .join();
          if (text.trim().isNotEmpty) return text;
        }
        throw const AiException(
          'AI bo\'sh javob qaytardi. Qayta urinib ko\'ring.',
        );
      }

      if (res.statusCode == 404) {
        lastUnavailable = 'Gemini modeli topilmadi ($model).';
        continue;
      }
      throw _httpError(AiProvider.gemini, res);
    }
    throw AiException(
      lastUnavailable ??
          'Gemini modellari hozir mavjud emas. Keyinroq urinib ko\'ring.',
    );
  }

  // ------------------------------------------------------------- helpers

  static String _errorMessage(http.Response res) {
    try {
      final data = jsonDecode(utf8.decode(res.bodyBytes));
      final err = data['error'];
      if (err is Map && err['message'] != null) return err['message'].toString();
      if (err is String) return err;
    } catch (_) {}
    return 'HTTP ${res.statusCode}';
  }

  static AiException _httpError(AiProvider provider, http.Response res) {
    final detail = _errorMessage(res);
    switch (res.statusCode) {
      case 400:
        if (detail.toLowerCase().contains('api key')) {
          return AiException('${provider.label} API kaliti noto\'g\'ri.');
        }
        return AiException('So\'rov qabul qilinmadi: $detail');
      case 401:
      case 403:
        return AiException(
          '${provider.label} API kaliti noto\'g\'ri yoki ruxsat yo\'q.',
        );
      case 413:
        return const AiException('Rasm juda katta. Kichikroq rasm tanlang.');
      case 429:
        return AiException(
          '${provider.label} so\'rovlar limiti tugadi. Birozdan so\'ng urinib ko\'ring.',
        );
      default:
        if (res.statusCode >= 500) {
          return AiException(
            '${provider.label} serveri hozir band. Keyinroq urinib ko\'ring.',
          );
        }
        return AiException('${provider.label} xatosi: $detail');
    }
  }

  static String? _joinList(dynamic v) {
    if (v == null) return null;
    final text = v is List
        ? v
              .where((e) => e != null && e.toString().trim().isNotEmpty)
              .map((e) => e.toString().trim())
              .join(', ')
        : v.toString().trim();
    return text.isEmpty ? null : text;
  }

  /// Parses a model response into words. Tolerates markdown fences and extra
  /// text around the JSON, and drops duplicates / incomplete entries.
  static List<AiWord> parseWords(String raw) {
    var text = raw.trim();
    text = text.replaceAll(RegExp(r'```(?:json)?', caseSensitive: false), '');

    dynamic parsed;
    for (final pair in const [('{', '}'), ('[', ']')]) {
      final s = text.indexOf(pair.$1);
      final e = text.lastIndexOf(pair.$2);
      if (s == -1 || e <= s) continue;
      try {
        parsed = jsonDecode(text.substring(s, e + 1));
        break;
      } catch (_) {}
    }
    if (parsed == null) return [];

    List<dynamic> list;
    if (parsed is List) {
      list = parsed;
    } else if (parsed is Map) {
      final inner = parsed['words'] ?? parsed['items'] ?? parsed['vocabulary'];
      list = inner is List ? inner : [parsed];
    } else {
      return [];
    }

    final seen = <String>{};
    final result = <AiWord>[];
    for (final item in list) {
      if (item is! Map) continue;
      final word = item['word']?.toString().trim() ?? '';
      final translation = item['translation']?.toString().trim() ?? '';
      if (word.isEmpty || translation.isEmpty) continue;
      if (!seen.add(word.toLowerCase())) continue;
      result.add(
        AiWord(
          word: word,
          translation: translation,
          pronunciation: _joinList(item['pronunciation']),
          definition: _joinList(item['definition']),
          example: _joinList(item['example'] ?? item['example_sentence']),
          synonyms: _joinList(item['synonyms']),
          antonyms: _joinList(item['antonyms']),
        ),
      );
    }
    return result;
  }
}
