import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:trip_planner/core/api/api_exception.dart';
import 'package:trip_planner/core/config/app_config.dart';
import 'package:trip_planner/features/trips/share_link.dart';

void main() {
  final token = 'a' * 64;

  group('shareLinkFor', () {
    test('points to the Flutter route /share/:token of the web origin', () {
      expect(shareLinkFor(token, origin: 'http://localhost:5000'), 'http://localhost:5000/share/$token');
    });

    test('ignores trailing slashes', () {
      expect(shareLinkFor(token, origin: 'https://app.example.com//'), 'https://app.example.com/share/$token');
    });

    test('defaults to AppConfig.webUrl', () {
      expect(shareLinkFor(token), '${AppConfig.webUrl}/share/$token');
    });
  });

  group('sharedPdfFileName', () {
    test('slugifies the title', () {
      expect(sharedPdfFileName('Rome, Italy: 5 days!'), 'rome-italy-5-days-itinerary.pdf');
    });

    test('falls back to "trip" for a title without letters', () {
      expect(sharedPdfFileName('???'), 'trip-itinerary.pdf');
    });
  });

  group('fetchSharedPdf', () {
    Dio dioReplying(int status, Object body) => Dio()
      ..httpClientAdapter = _FakeAdapter((options) {
        expect(options.path, endsWith('/share/$token/export'));
        expect(options.headers.containsKey('Authorization'), isFalse, reason: 'public endpoint: no token');
        return ResponseBody.fromBytes(body is List<int> ? body : (body as String).codeUnits, status);
      });

    test('returns the PDF bytes', () async {
      final bytes = await fetchSharedPdf(token, dio: dioReplying(200, [37, 80, 68, 70]));
      expect(bytes, [37, 80, 68, 70]);
    });

    test('maps 404 to a revoked-link error', () async {
      await expectLater(fetchSharedPdf(token, dio: dioReplying(404, '{}')), throwsA(isA<ApiException>().having((e) => e.status, 'status', 404)));
    });

    test('maps 5xx to a network error', () async {
      await expectLater(fetchSharedPdf(token, dio: dioReplying(502, 'bad gateway')), throwsA(isA<NetworkException>()));
    });
  });
}

class _FakeAdapter implements HttpClientAdapter {
  _FakeAdapter(this._reply);

  final ResponseBody Function(RequestOptions) _reply;

  @override
  Future<ResponseBody> fetch(RequestOptions options, Stream<List<int>>? requestStream, Future<void>? cancelFuture) async => _reply(options);

  @override
  void close({bool force = false}) {}
}
