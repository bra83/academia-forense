import 'dart:convert';
import 'dart:typed_data';
import 'package:audio_core/audio_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  final samples = Uint8List.fromList([1, 0, 2, 0, 3, 0, 4, 0]);
  String response(Uint8List bytes, String mime) => jsonEncode({
    'candidates': [{'content': {'parts': [
      {'text': 'metadata'},
      {'inlineData': {'mimeType': mime, 'data': base64Encode(bytes)}}
    ]}}]
  });
  GeminiTtsClient client(Uint8List bytes, String mime) => GeminiTtsClient(
    apiKey: 'fake-test-key',
    httpClient: MockClient((request) async {
      expect(request.url.path, '/v1beta/models/gemini-3.8-flash-lite-tts:generateContent');
      expect(request.url.query, isEmpty);
      expect(request.headers['x-goog-api-key'], 'fake-test-key');
      final body = jsonDecode(request.body);
      expect(body['generationConfig']['responseModalities'], ['AUDIO']);
      return http.Response(response(bytes, mime), 200);
    }),
  );

  test('complete WAV with padded JUNK chunk is normalized without losing samples', () async {
    final original = WavHeaderBuilder.packagePcmToWav(samples);
    final extended = Uint8List.fromList([
      ...original.sublist(0, 12),
      74,85,78,75, 3,0,0,0, 7,8,9,0,
      ...original.sublist(12),
    ]);
    ByteData.sublistView(extended).setUint32(4, extended.length - 8, Endian.little);
    final c = client(extended, 'audio/wav');
    addTearDown(c.close);
    final audio = await c.synthesize(chunkId: '1', text: 'Olá.');
    expect(audio.rawPcm, samples);
    expect(audio.wavBytes, original);
    expect(audio.sampleRate, 24000);
  });

  test('PCM MIME sample rate is respected', () async {
    final c = client(samples, 'audio/L16;codec=pcm;rate=16000');
    addTearDown(c.close);
    final audio = await c.synthesize(chunkId: '2', text: 'Teste');
    expect(audio.sampleRate, 16000);
    expect(audio.rawPcm, samples);
    expect(WavHeaderBuilder.parseAndValidateWav(audio.wavBytes).sampleRate, 16000);
  });

  test('truncated WAV is not passed to Android', () async {
    final wav = WavHeaderBuilder.packagePcmToWav(samples);
    final c = client(Uint8List.fromList(wav.sublist(0, wav.length - 2)), 'audio/wav');
    addTearDown(c.close);
    await expectLater(c.synthesize(chunkId: '3', text: 'Teste'), throwsFormatException);
  });

  test('odd PCM sample rejected', () async {
    final c = client(Uint8List.fromList([1,2,3]), 'audio/L16;rate=24000');
    addTearDown(c.close);
    await expectLater(c.synthesize(chunkId: '4', text: 'Teste'), throwsA(isA<GeminiTtsException>()));
  });

  test('unsupported audio codec rejected instead of masquerading as PCM', () async {
    final c = client(samples, 'audio/mpeg');
    addTearDown(c.close);
    await expectLater(c.synthesize(chunkId: '5', text: 'Teste'), throwsA(isA<GeminiTtsException>()));
  });

  test('manual model stays selected and prefixed ID is normalized', () async {
    final c = GeminiTtsClient(apiKey: 'fake-test-key', model: 'models/gemini-3.8-flash-tts',
      httpClient: MockClient((request) async {
        expect(request.url.path, '/v1beta/models/gemini-3.8-flash-tts:generateContent');
        return http.Response(response(samples, 'audio/L16;rate=24000'), 200);
      }));
    addTearDown(c.close);
    await c.synthesize(chunkId: '6', text: 'Teste');
  });
}
