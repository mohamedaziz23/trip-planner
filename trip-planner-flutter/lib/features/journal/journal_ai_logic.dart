import '../../core/api/api_exception.dart';
import '../../core/util/json.dart';

// Pure logic of the journal AI features (story, enhance, story book). No Flutter, no network.

// ------------------------------------------------------------------ mood from the text

/// Emotional keywords per mood (same lists as `suggestMood` in `trip-planner-web/src/lib/constants.ts`).
const Map<String, List<String>> moodKeywords = {
  'amazing': ['amazing', 'incredible', 'awesome', 'wonderful', 'fantastic', 'breathtaking', 'excited', 'thrilled', 'magical', 'stunning', 'unforgettable', 'spectacular', 'best', 'wow', 'loved', 'perfect'],
  'happy': ['happy', 'great', 'lovely', 'nice', 'enjoyed', 'enjoy', 'fun', 'glad', 'delicious', 'beautiful', 'pleasant', 'smile', 'cheerful', 'content', 'relaxing', 'sunny'],
  'tired': ['tired', 'exhausted', 'exhausting', 'sleepy', 'jet lag', 'jetlag', 'drained', 'worn out', 'long day', 'aching', 'sore', 'feet hurt', 'nap'],
  'sad': ['sad', 'disappointed', 'disappointing', 'unfortunately', 'rained', 'ruined', 'miss', 'homesick', 'awful', 'terrible', 'lost', 'stressed', 'cried', 'gloomy', 'lonely'],
};

/// Suggests a mood from free text by counting emotional keywords; null when nothing stands out.
/// The first mood with the highest score wins (ties go to the more positive one, as in the PWA).
String? suggestMood(String text) {
  final t = text.toLowerCase();
  String? best;
  var bestScore = 0;
  moodKeywords.forEach((mood, words) {
    final score = words.where(t.contains).length;
    if (score > bestScore) {
      bestScore = score;
      best = mood;
    }
  });
  return best;
}

// ------------------------------------------------------------------ enhance

/// What `POST /trips/:id/journal/enhance` proposes for a draft entry.
class EnhanceResult {
  const EnhanceResult({required this.title, required this.body, this.mood});

  final String title;
  final String body;

  /// Mood suggested from the improved wording; null when the text does not point to one.
  final String? mood;

  /// Reads the `{ title, body }` answer. Falls back to the original draft when the answer is unusable,
  /// like the API itself does.
  factory EnhanceResult.parse(dynamic data, {required String title, required String body}) {
    final map = asMap(data);
    final newBody = str(map['body']).trim();
    if (newBody.isEmpty) return EnhanceResult(title: title.trim(), body: body.trim(), mood: suggestMood('$title $body'));
    final newTitle = map['title'] is String ? str(map['title']).trim() : title.trim();
    return EnhanceResult(title: newTitle, body: newBody, mood: suggestMood('$newTitle $newBody'));
  }

  /// true when the proposal differs from the draft (title, body, or a different mood).
  bool differsFrom({required String title, required String body, required String mood}) =>
      this.title != title.trim() || this.body != body.trim() || (this.mood != null && this.mood != mood);
}

// ------------------------------------------------------------------ availability

/// Why an AI action is unavailable (shown as a hint), or null when it can be used.
/// [aiEnabled] is `GET /ai/status` (null while unknown: not blocking).
String? aiUnavailableHint({required bool online, required bool? aiEnabled}) {
  if (!online) return 'Connect to the internet to use AI';
  if (aiEnabled == false) return 'AI is not configured on this server';
  return null;
}

// ------------------------------------------------------------------ story stream

enum StoryStatus { loading, streaming, done, error }

/// Snapshot of the story view: nothing yet, text arriving, finished, or failed.
class StoryState {
  const StoryState(this.status, {this.text = '', this.error});

  const StoryState.loading() : this(StoryStatus.loading);

  final StoryStatus status;
  final String text;
  final String? error;

  bool get busy => status == StoryStatus.loading || status == StoryStatus.streaming;
  bool get hasText => text.trim().isNotEmpty;
}

/// Turns the raw chunks of the story stream into view states: `loading`, then one `streaming` state per
/// non-empty chunk with all the text received so far, then `done`. A failure before any text, or an empty
/// story, ends in `error`; a failure after some text keeps what was received and reports the error.
Stream<StoryState> storyStates(Stream<String> chunks) async* {
  yield const StoryState.loading();
  final buffer = StringBuffer();
  try {
    await for (final chunk in chunks) {
      if (chunk.isEmpty) continue;
      buffer.write(chunk);
      yield StoryState(StoryStatus.streaming, text: buffer.toString());
    }
  } catch (e) {
    yield StoryState(StoryStatus.error, text: buffer.toString(), error: errorMessage(e));
    return;
  }
  if (buffer.toString().trim().isEmpty) {
    yield const StoryState(StoryStatus.error, error: 'The AI did not return a story. Please try again.');
    return;
  }
  yield StoryState(StoryStatus.done, text: buffer.toString());
}

// ------------------------------------------------------------------ story book

/// Output format of `GET /trips/:id/journal/book`.
enum BookFormat {
  pdf('pdf', 'PDF book', 'application/pdf'),
  pptx('pptx', 'PowerPoint slides', 'application/vnd.openxmlformats-officedocument.presentationml.presentation');

  const BookFormat(this.extension, this.label, this.mimeType);

  final String extension;
  final String label;
  final String mimeType;

  String get path => 'format=$extension';
}

/// Request path of the story book of a trip.
String bookPath(String tripId, BookFormat format) => '/trips/$tripId/journal/book?${format.path}';

/// `my-trip-story.pdf` (same slug rule as the API's Content-Disposition).
String bookFileName(String tripTitle, BookFormat format) {
  final slug = tripTitle.replaceAll(RegExp(r'[^a-zA-Z0-9]+'), '-').toLowerCase();
  return '${slug.isEmpty ? 'trip' : slug}-story.${format.extension}';
}
