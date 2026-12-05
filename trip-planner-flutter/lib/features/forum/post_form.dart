import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api/api_exception.dart';
import '../../core/data/data_providers.dart';
import '../../core/ui/responsive.dart';
import '../../core/ui/theme.dart';
import '../../core/ui/widgets.dart';
import '../../core/util/constants.dart';
import '../../core/util/format.dart';
import 'forum_models.dart';
import 'forum_validation.dart';

/// What the post form hands to its owner.
class PostValues {
  const PostValues({required this.title, required this.body, required this.category, required this.tags});

  final String title;
  final String body;
  final String category;
  final List<String> tags;
}

/// Title, body, category and destination tags of a post (new post screen and edit sheet).
/// Validation messages are the API ones; [onSubmit] may throw (API errors are shown on the form).
class PostForm extends ConsumerStatefulWidget {
  const PostForm({super.key, this.initial, required this.submitLabel, required this.onSubmit, this.onCancel});

  final ForumPost? initial;
  final String submitLabel;
  final Future<void> Function(PostValues values) onSubmit;
  final VoidCallback? onCancel;

  @override
  ConsumerState<PostForm> createState() => _PostFormState();
}

class _PostFormState extends ConsumerState<PostForm> {
  late final TextEditingController _title = TextEditingController(text: widget.initial?.title ?? '');
  late final TextEditingController _body = TextEditingController(text: widget.initial?.body ?? '');
  final _tagInput = TextEditingController();
  final _tagFocus = FocusNode();
  late String _category = widget.initial?.category ?? forumCategories.first;
  late List<String> _tags = normaliseTags(widget.initial?.destinationTags ?? const []);

  bool _submitted = false;
  bool _tagsTouched = false;
  bool _saving = false;
  String? _tagNotice;
  String? _error;
  final Map<String, String> _serverErrors = {};

  @override
  void initState() {
    super.initState();
    _tagFocus.addListener(() {
      if (!_tagFocus.hasFocus) _commitTags();
    });
  }

  @override
  void dispose() {
    _title.dispose();
    _body.dispose();
    _tagInput.dispose();
    _tagFocus.dispose();
    super.dispose();
  }

  /// Turns the typed text into tags (comma or enter), like `uniqTags` of the API.
  void _commitTags() {
    final typed = splitTagInput(_tagInput.text);
    _tagInput.clear();
    if (typed.isEmpty) return;
    final merged = normaliseTags([..._tags, ...typed], limit: 1000);
    setState(() {
      _tagsTouched = true;
      _tagNotice = merged.length > forumMaxTags ? 'Five destinations at most' : null;
      _tags = merged.take(forumMaxTags).toList();
    });
  }

  void _onTagChanged(String text) {
    if (text.contains(',')) {
      final i = text.lastIndexOf(',');
      final rest = text.substring(i + 1).trimLeft();
      _tagInput.text = text.substring(0, i);
      _commitTags();
      _tagInput.value = TextEditingValue(text: rest, selection: TextSelection.collapsed(offset: rest.length));
    } else if (_tagNotice != null) {
      setState(() => _tagNotice = null);
    }
  }

  String? get _tagsError => (_submitted || _tagsTouched) ? (_serverErrors['destinationTags'] ?? validateTags(_tags)) : null;

  Future<void> _submit() async {
    _commitTags();
    setState(() {
      _submitted = true;
      _error = null;
      _serverErrors.clear();
    });
    if (validateTitle(_title.text) != null || validateBody(_body.text) != null || validateTags(_tags) != null) return;
    setState(() => _saving = true);
    try {
      await widget.onSubmit(PostValues(title: _title.text.trim(), body: _body.text.trim(), category: _category, tags: _tags));
    } catch (e) {
      if (!mounted) return;
      setState(() {
        if (e is ApiException) {
          for (final f in e.errors) {
            _serverErrors[f.path] = f.message;
          }
        }
        _error = errorMessage(e);
      });
    }
    if (mounted) setState(() => _saving = false);
  }

  @override
  Widget build(BuildContext context) {
    final online = ref.watch(onlineProvider);
    final mode = _submitted ? AutovalidateMode.always : AutovalidateMode.onUserInteraction;
    final tagsError = _tagsError ?? _tagNotice;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (!online)
        const Padding(
          padding: EdgeInsets.only(bottom: 12),
          child: _Notice('Posting needs a connection: moderation and notifications happen on the server.'),
        ),
      if (_error != null) Padding(padding: const EdgeInsets.only(bottom: 12), child: _Notice(_error!, error: true)),
      FieldBox(
        label: 'Title',
        child: TextFormField(
          controller: _title,
          autovalidateMode: mode,
          maxLength: forumTitleMax,
          textCapitalization: TextCapitalization.sentences,
          decoration: InputDecoration(hintText: 'Is three days enough for Lisbon?', errorText: _serverErrors['title']),
          validator: (v) => validateTitle(v ?? ''),
          onChanged: (_) => _serverErrors.remove('title'),
        ),
      ),
      const SizedBox(height: 12),
      FieldBox(
        label: 'Your question or tip',
        child: TextFormField(
          controller: _body,
          autovalidateMode: mode,
          minLines: 6,
          maxLines: 12,
          maxLength: forumBodyMax,
          textCapitalization: TextCapitalization.sentences,
          decoration: InputDecoration(errorText: _serverErrors['body']),
          validator: (v) => validateBody(v ?? ''),
          onChanged: (_) => _serverErrors.remove('body'),
        ),
      ),
      const SizedBox(height: 12),
      if (isWebLayout(context))
        // PWA: category and destinations side by side
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(child: _categoryField()),
          const SizedBox(width: 16),
          Expanded(child: _destinationsField(tagsError)),
        ])
      else ...[
        _categoryField(),
        const SizedBox(height: 12),
        _destinationsField(tagsError),
      ],
      const SizedBox(height: 20),
      Row(mainAxisAlignment: MainAxisAlignment.end, children: [
        if (widget.onCancel != null) TextButton(onPressed: _saving ? null : widget.onCancel, child: const Text('Cancel')),
        const SizedBox(width: 8),
        FilledButton(
          onPressed: _saving || !online ? null : _submit,
          child: _saving ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)) : Text(widget.submitLabel),
        ),
      ]),
    ]);
  }

  Widget _categoryField() => FieldBox(
        label: 'Category',
        child: DropdownButtonFormField<String>(
          initialValue: _category,
          isExpanded: true,
          items: [for (final c in forumCategories) DropdownMenuItem(value: c, child: Text(capitalize(c)))],
          onChanged: (v) => setState(() => _category = v ?? _category),
        ),
      );

  Widget _destinationsField(String? tagsError) {
    return FieldBox(
        label: 'Destinations',
        hint: 'Type a place, then press enter or comma (1 to 5), e.g. lisbon, portugal',
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (_tags.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Wrap(spacing: 6, runSpacing: 6, children: [
                for (final t in _tags)
                  InputChip(
                    label: Text('#$t'),
                    onDeleted: () => setState(() {
                      _tagsTouched = true;
                      _tagNotice = null;
                      _tags = _tags.where((x) => x != t).toList();
                    }),
                    deleteButtonTooltipMessage: 'Remove $t',
                  ),
              ]),
            ),
          TextField(
            controller: _tagInput,
            focusNode: _tagFocus,
            enabled: !_saving,
            textInputAction: TextInputAction.done,
            decoration: InputDecoration(
              hintText: _tags.length >= forumMaxTags ? 'Five destinations at most' : 'Add a destination',
              errorText: tagsError,
              suffixIcon: IconButton(tooltip: 'Add destination', icon: const Icon(Icons.add), onPressed: _commitTags),
            ),
            onChanged: _onTagChanged,
            onSubmitted: (_) {
              _commitTags();
              _tagFocus.requestFocus();
            },
          ),
        ]),
      );
  }
}

class _Notice extends StatelessWidget {
  const _Notice(this.text, {this.error = false});

  final String text;
  final bool error;

  @override
  Widget build(BuildContext context) {
    final color = error ? danger : warning;
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(color: color.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(10)),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Icon(error ? Icons.error_outline : Icons.info_outline, size: 18, color: color),
        const SizedBox(width: 8),
        Expanded(child: Text(text, style: TextStyle(color: color, fontSize: 13))),
      ]),
    );
  }
}
