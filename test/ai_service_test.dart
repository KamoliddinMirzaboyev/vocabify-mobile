import 'dart:typed_data';

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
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

    test('strips <think> blocks before parsing JSON', () {
      final words = AiService.parseWords(
        '<think>internal reasoning {"word":"ignore"}</think>\n'
        '{"words":[{"word":"resilient","translation":"chidamli"}]}',
      );
      expect(words, hasLength(1));
      expect(words.single.word, 'resilient');
    });

    test('autofillWord rejects empty input without calling network', () {
      expect(
        () => AiService.autofillWord(
          provider: AiProvider.groq,
          apiKey: 'k',
          word: '   ',
        ),
        throwsA(isA<AiException>()),
      );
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

  test('parseWords recovers complete words from truncated JSON', () {
    final words = AiService.parseWords(
      r'{"words":[{"word":"a","translation":"x"},'
      r'{"word":"b","translation":"y, \"q\" }"},{"word":"c","transl',
    );
    expect(words.map((w) => w.word), ['a', 'b']);
    expect(words[1].translation, 'y, "q" }');
  });

  test('ApiKeyStore.sanitizeKey cleans pasted keys', () {
    expect(ApiKeyStore.sanitizeKey('  "Bearer gsk_abc\n"  '), 'gsk_abc');
    expect(ApiKeyStore.sanitizeKey('AIza\n xyz'), 'AIzaxyz');
  });

  group('AiService network', () {
    tearDown(() => AiService.clientFactory = http.Client.new);

    String groqBody(String content) => jsonEncode({
      'choices': [
        {
          'message': {'content': content},
        },
      ],
    });
    const wordJson = '{"words":[{"word":"run","translation":"yugurmoq"}]}';

    test('Groq: sends key + text model and parses words', () async {
      late http.Request seen;
      AiService.clientFactory = () => MockClient((req) async {
        seen = req;
        return http.Response(groqBody(wordJson), 200);
      });
      final words = await AiService.extractWords(
        provider: AiProvider.groq,
        apiKey: ' Bearer gsk_test ',
        instruction: '1 ta so\'z',
      );
      expect(words.single.word, 'run');
      expect(seen.headers['Authorization'], 'Bearer gsk_test');
      final body = jsonDecode(seen.body);
      expect(body['model'], AiService.groqTextModels.first);
      expect(body['messages'][1]['content'], '1 ta so\'z');
    });

    test('Groq: image requests use a vision model with image_url', () async {
      late Map body;
      AiService.clientFactory = () => MockClient((req) async {
        body = jsonDecode(req.body);
        return http.Response(groqBody(wordJson), 200);
      });
      await AiService.extractWords(
        provider: AiProvider.groq,
        apiKey: 'k',
        image: AiImage(Uint8List.fromList([1, 2, 3]), 'image/jpeg'),
      );
      expect(AiService.groqVisionModels, contains(body['model']));
      final content = body['messages'][1]['content'] as List;
      expect(
        content.last['image_url']['url'],
        startsWith('data:image/jpeg;base64,'),
      );
    });

    test('Groq: falls back to the next model when one is gone', () async {
      final models = <String>[];
      AiService.clientFactory = () => MockClient((req) async {
        final model = jsonDecode(req.body)['model'] as String;
        models.add(model);
        if (models.length == 1) {
          return http.Response(
            jsonEncode({
              'error': {'message': 'model_decommissioned'},
            }),
            400,
          );
        }
        return http.Response(groqBody(wordJson), 200);
      });
      final words = await AiService.extractWords(
        provider: AiProvider.groq,
        apiKey: 'k',
        instruction: 'x',
      );
      expect(words, hasLength(1));
      expect(models, AiService.groqTextModels.take(2).toList());
    });

    test('Groq: retries without JSON mode when it is rejected', () async {
      final modes = <bool>[];
      AiService.clientFactory = () => MockClient((req) async {
        final hasFormat = jsonDecode(req.body).containsKey('response_format');
        modes.add(hasFormat);
        if (hasFormat) {
          return http.Response(
            jsonEncode({
              'error': {'message': 'response_format unsupported'},
            }),
            400,
          );
        }
        return http.Response(groqBody(wordJson), 200);
      });
      await AiService.extractWords(
        provider: AiProvider.groq,
        apiKey: 'k',
        instruction: 'x',
      );
      expect(modes, [true, false]);
    });

    test('maps 401 / 429 to friendly Uzbek errors', () async {
      for (final entry in {401: 'noto\'g\'ri', 429: 'limiti'}.entries) {
        AiService.clientFactory = () => MockClient(
          (_) async => http.Response(
            jsonEncode({
              'error': {'message': 'nope'},
            }),
            entry.key,
          ),
        );
        await expectLater(
          () => AiService.extractWords(
            provider: AiProvider.gemini,
            apiKey: 'k',
            instruction: 'x',
          ),
          throwsA(
            isA<AiException>().having(
              (e) => e.message,
              'message',
              contains(entry.value),
            ),
          ),
        );
      }
    });

    test('Gemini: sends key header and inline image, parses parts', () async {
      late http.Request seen;
      AiService.clientFactory = () => MockClient((req) async {
        seen = req;
        return http.Response(
          jsonEncode({
            'candidates': [
              {
                'content': {
                  'parts': [
                    {'text': wordJson},
                  ],
                },
              },
            ],
          }),
          200,
        );
      });
      final words = await AiService.extractWords(
        provider: AiProvider.gemini,
        apiKey: 'AIza',
        instruction: 'bold',
        image: AiImage(Uint8List.fromList([9]), 'image/png'),
      );
      expect(words.single.translation, 'yugurmoq');
      expect(seen.headers['x-goog-api-key'], 'AIza');
      expect(seen.url.path, contains('gemini-2.5-flash'));
      final parts = jsonDecode(seen.body)['contents'][0]['parts'] as List;
      expect(parts.last['inlineData']['mimeType'], 'image/png');
    });

    test('Gemini: moves on to the next model when overloaded', () async {
      var calls = 0;
      AiService.clientFactory = () => MockClient((req) async {
        calls++;
        if (calls == 1) return http.Response('{}', 503);
        return http.Response(
          jsonEncode({
            'candidates': [
              {
                'content': {
                  'parts': [
                    {'text': wordJson},
                  ],
                },
              },
            ],
          }),
          200,
        );
      });
      final words = await AiService.extractWords(
        provider: AiProvider.gemini,
        apiKey: 'k',
        instruction: 'x',
      );
      expect(words, hasLength(1));
      expect(calls, 2);
    });

    test('testKey accepts 200 and rejects 401', () async {
      AiService.clientFactory = () =>
          MockClient((_) async => http.Response('{}', 200));
      await AiService.testKey(AiProvider.groq, 'k');

      AiService.clientFactory = () => MockClient(
        (_) async => http.Response(
          jsonEncode({
            'error': {'message': 'bad'},
          }),
          401,
        ),
      );
      expect(
        () => AiService.testKey(AiProvider.gemini, 'k'),
        throwsA(isA<AiException>()),
      );
    });
  });
}
