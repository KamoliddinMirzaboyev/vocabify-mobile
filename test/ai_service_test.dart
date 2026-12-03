import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:vocabify_app/core/services/ai_service.dart';
import 'package:vocabify_app/core/services/api_key_store.dart';

void main() {
  group('AiService.parseWords', () {
    test('parses the standard {"words": [...]} shape', () {
      final words = AiService.parseWords('''
{"words":[
  {"word":"serendipity","translation":"tasodif","pronunciation":"/x/",
   "definition":"luck","example":"Pure serendipity.",
   "synonyms":["chance","fluke"],"antonyms":[]}
]}''');
      expect(words, hasLength(1));
      expect(words.first.word, 'serendipity');
      expect(words.first.synonyms, 'chance, fluke');
      expect(words.first.antonyms, isNull);
      expect(words.first.toImportMap()['example'], 'Pure serendipity.');
    });

    test('tolerates markdown fences and surrounding text', () {
      final words = AiService.parseWords(
        'Mana natija:\n```json\n[{"word":"run","translation":"yugurmoq"}]\n```',
      );
      expect(words.single.word, 'run');
    });

    test('drops duplicates and incomplete entries', () {
      final words = AiService.parseWords('''
{"words":[
  {"word":"Cat","translation":"mushuk"},
  {"word":"cat","translation":"mushuk"},
  {"word":"dog","translation":""},
  {"word":"","translation":"x"},
  "garbage"
]}''');
      expect(words.map((w) => w.word), ['Cat']);
    });

    test('returns empty list for non-JSON', () {
      expect(AiService.parseWords('sorry, no words'), isEmpty);
      expect(AiService.parseWords(''), isEmpty);
    });
  });

  test('AiImage.detectMime recognises png, webp and defaults to jpeg', () {
    expect(
      AiImage.detectMime(Uint8List.fromList([0x89, 0x50, 0x4E, 0x47, 0x0D])),
      'image/png',
    );
    expect(
      AiImage.detectMime(Uint8List.fromList([0x52, 0x49, 0x46, 0x46, 0x00])),
      'image/webp',
    );
    expect(
      AiImage.detectMime(Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE0, 0x00])),
      'image/jpeg',
    );
  });

  test('extractWords rejects an empty request without calling the network', () {
    expect(
      () => AiService.extractWords(
        provider: AiProvider.groq,
        apiKey: 'k',
        instruction: '  ',
      ),
      throwsA(isA<AiException>()),
    );
  });
}
