// Saves bytes as a file and opens / shares / downloads it, depending on the platform:
// - Android / iOS: written to the temp folder, opened in the PDF viewer (or shared)
// - web: browser download
export 'file_saver_stub.dart' if (dart.library.js_interop) 'file_saver_web.dart' if (dart.library.io) 'file_saver_io.dart';
