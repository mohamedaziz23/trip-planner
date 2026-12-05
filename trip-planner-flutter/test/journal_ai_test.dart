import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:trip_planner/core/api/api_client.dart';
import 'package:trip_planner/core/api/api_exception.dart';
import 'package:trip_planner/core/api/session_store.dart';
import 'package:trip_planner/core/config/app_config.dart';
import 'package:trip_planner/features/journal/journal_ai_logic.dart';

void main() {
  streamingClientTests();
  group('suggestMood', () {
    test('picks the mood with the most keywords', () {
      expect(suggestMood('What an amazing, unforgettable day!'), 'amazing');
      expect(suggestMood('We were exhausted and needed a nap'), 'tired');
      expect(suggestMood('Unfortunately it rained and I felt homesick'), 'sad');
      expect(suggestMood('A lovely, relaxing afternoon'), 'happy');
    });

    test('null when nothing stands out', () {
      expect(suggestMood('We took the 9:15 train to the station'), isNull);
      expect(suggestMood(''), isNull);
    });
  });

  group('EnhanceResult', () {
    test('parses title and body and suggests a mood from the improved text', () {
      final r = EnhanceResult.parse({'title': ' Sunny day ', 'body': ' We had a wonderful day. '}, title: 'sunny day', body: 'we had a wonderfull day');
      expect(r.title, 'Sunny day');
      expect(r.body, 'We had a wonderful day.');
      expect(r.mood, 'amazing');
    });

    test('keeps the draft when the answer is unusable', () {
      final r = EnhanceResult.parse({'body': '  '}, title: 'T', body: 'We walked.');
      expect(r.title, 'T');
      expect(r.body, 'We walked.');
      expect(EnhanceResult.parse(null, title: '', body: 'x').body, 'x');
    });

    test('empty title from the API is accepted', () {
      final r = EnhanceResult.parse({'title': '', 'body': 'Fine.'}, title: 'Old', body: 'fine');
      expect(r.title, '');
    });

    test('differsFrom', () {
      const r = EnhanceResult(title: 'T', body: 'B', mood: 'happy');
      expect(r.differsFrom(title: 'T', body: 'B', mood: 'happy'), isFalse);
      expect(r.differsFrom(title: 'T', body: 'B', mood: 'sad'), isTrue);
      expect(r.differsFrom(title: 'T', body: 'b', mood: 'happy'), isTrue);
      const noMood = EnhanceResult(title: 'T', body: 'B');
      expect(noMood.differsFrom(title: ' T ', body: 'B ', mood: 'sad'), isFalse);
    });
  });

  group('aiUnavailableHint', () {
    test('offline first, then unconfigured, otherwise usable', () {
      expect(aiUnavailableHint(online: false, aiEnabled: true), 'Connect to the internet to use AI');
      expect(aiUnavailableHint(online: true, aiEnabled: false), 'AI is not configured on this server');
      expect(aiUnavailableHint(online: true, aiEnabled: true), isNull);
      expect(aiUnavailableHint(online: true, aiEnabled: null), isNull);
    });
  });

  group('storyStates', () {
    test('accumulates chunks and ends done', () async {
      final states = await storyStates(Stream.fromIterable(['Once ', '', 'upon ', 'a time.'])).toList();
      expect(states.map((s) => s.status), [StoryStatus.loading, StoryStatus.streaming, StoryStatus.streaming, StoryStatus.streaming, StoryStatus.done]);
      expect(states.map((s) => s.text), ['', 'Once ', 'Once upon ', 'Once upon a time.', 'Once upon a time.']);
      expect(states.last.busy, isFalse);
    });

    test('an API error before any text ends in error', () async {
      final states = await storyStates(Stream<String>.error(const ApiException(503, 'The AI service is busy right now.'))).toList();
      expect(states.last.status, StoryStatus.error);
      expect(states.last.error, 'The AI service is busy right now.');
      expect(states.last.hasText, isFalse);
    });

    test('an error after some text keeps the text', () async {
      Stream<String> source() async* {
        yield 'Day one.';
        throw const NetworkException('The connection was interrupted');
      }

      final states = await storyStates(source()).toList();
      expect(states.last.status, StoryStatus.error);
      expect(states.last.text, 'Day one.');
      expect(states.last.error, 'The connection was interrupted');
    });

    test('an empty story is an error', () async {
      final states = await storyStates(Stream.fromIterable(['', '  '])).toList();
      expect(states.last.status, StoryStatus.error);
    });
  });

  group('story book', () {
    test('path and file name', () {
      expect(bookPath('abc', BookFormat.pdf), '/trips/abc/journal/book?format=pdf');
      expect(bookPath('abc', BookFormat.pptx), '/trips/abc/journal/book?format=pptx');
      expect(bookFileName('Summer in Rome!', BookFormat.pdf), 'summer-in-rome--story.pdf');
      expect(bookFileName('***', BookFormat.pptx), '--story.pptx');
      expect(bookFileName('',BookFormat.pptx), 'trip-story.pptx');
      expect(BookFormat.pptx.mimeType, contains('presentationml'));
    });
  });
}

/// Keeps the refresh token in memory (the real store needs the platform keychain).
class _MemoryStore extends SessionStore {
  String? _refresh;

  @override
  Future<String?> readRefreshToken() async => _refresh;

  @override
  Future<void> saveRefreshToken(String? token) async => _refresh = token;
}

/// The streaming / download helpers of [ApiClient] against a small local server (no real API needed).
void streamingClientTests() {
  group('ApiClient streaming', () {
    late HttpServer server;
    late ApiClient api;
    String? lastAuth;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      await AppConfig.setBaseUrl('http://127.0.0.1:${server.port}');
      api = ApiClient(_MemoryStore());
      await api.startSession(accessToken: 'test-token');
      server.listen((req) async {
        lastAuth = req.headers.value('authorization');
        final res = req.response;
        final path = req.uri.path;
        if (path.endsWith('/ok/journal/story')) {
          res.headers.contentType = ContentType('text', 'plain', charset: 'utf-8');
          res.bufferOutput = false;
          // "é" (2 bytes) split across two chunks must be reassembled
          const bytes = [...[72, 105, 32], 0xC3];
          res.add(bytes);
          await res.flush();
          await Future<void>.delayed(const Duration(milliseconds: 30));
          res.add([0xA9, 33]);
        } else if (path.endsWith('/busy/journal/story')) {
          res.statusCode = 503;
          res.headers.contentType = ContentType.json;
          res.write(jsonEncode({'data': null, 'message': 'The AI service is busy right now. Please try again in a moment.', 'errors': null}));
        } else if (path.endsWith('/book')) {
          res.statusCode = 429;
          res.headers.contentType = ContentType.json;
          res.write(jsonEncode({'data': null, 'message': 'Too many requests, slow down.', 'errors': null}));
        } else {
          res.statusCode = 404;
        }
        await res.close();
      });
    });

    tearDown(() async => server.close(force: true));

    test('streamText decodes chunks (even a split UTF-8 character) and sends the token', () async {
      final text = await storyStates(api.streamText('POST', '/trips/ok/journal/story')).last;
      expect(text.status, StoryStatus.done);
      expect(text.text, 'Hi é!');
      expect(lastAuth, 'Bearer test-token');
    });

    test('streamText throws the API error envelope before any chunk', () async {
      await expectLater(
        api.streamText('POST', '/trips/busy/journal/story').toList(),
        throwsA(isA<ApiException>().having((e) => e.status, 'status', 503).having((e) => e.message, 'message', contains('busy'))),
      );
    });

    test('download surfaces the error message of a 4xx envelope', () async {
      await expectLater(
        api.download(bookPath('x', BookFormat.pdf)),
        throwsA(isA<ApiException>().having((e) => e.status, 'status', 429).having((e) => e.message, 'message', 'Too many requests, slow down.')),
      );
    });

    test('a plain 404 without envelope is a generic failure', () async {
      await expectLater(api.download('/nothing'), throwsA(isA<ApiException>().having((e) => e.message, 'message', 'Request failed (404)')));
    });
  });
}
