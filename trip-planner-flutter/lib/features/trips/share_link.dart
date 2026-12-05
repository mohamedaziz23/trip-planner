import 'dart:typed_data';

import 'package:dio/dio.dart';

import '../../core/api/api_exception.dart';
import '../../core/config/app_config.dart';

/// Link that opens the public read-only page of a trip in THIS app (Flutter route `/share/:token`).
///
/// The API also returns a `url` (built from its `CLIENT_ORIGIN`, i.e. the PWA), but that one can point
/// to another front-end, so the app builds its own link from [AppConfig.webUrl]. [origin] is only
/// overridden by tests.
String shareLinkFor(String token, {String? origin}) {
  var base = origin ?? AppConfig.webUrl;
  while (base.endsWith('/')) {
    base = base.substring(0, base.length - 1);
  }
  return '$base/share/$token';
}

/// File name of a trip PDF: `rome-trip-itinerary.pdf`.
String sharedPdfFileName(String title) {
  final slug = title.replaceAll(RegExp(r'[^a-zA-Z0-9]+'), '-').replaceAll(RegExp(r'^-+|-+$'), '').toLowerCase();
  return '${slug.isEmpty ? 'trip' : slug}-itinerary.pdf';
}

/// Downloads the public read-only PDF of a shared trip (`GET /share/:token/export`, no account,
/// no budget or costs inside).
Future<Uint8List> fetchSharedPdf(String token, {Dio? dio}) async {
  final client = dio ?? Dio(BaseOptions(connectTimeout: const Duration(seconds: 10), receiveTimeout: const Duration(seconds: 45), validateStatus: (_) => true));
  final Response<dynamic> res;
  try {
    res = await client.get<dynamic>(
      '${AppConfig.apiUrl}/share/${Uri.encodeComponent(token)}/export',
      options: Options(responseType: ResponseType.bytes, headers: {'X-Client-Type': 'native'}, validateStatus: (_) => true),
    );
  } on DioException catch (e) {
    throw NetworkException('You appear to be offline', e);
  }
  final status = res.statusCode ?? 0;
  if (status == 404) throw const ApiException(404, 'This share link is invalid or was revoked');
  if (status >= 500) throw const NetworkException();
  if (status < 200 || status >= 300) throw ApiException(status, 'Request failed ($status)');
  return Uint8List.fromList(List<int>.from(res.data as List));
}
