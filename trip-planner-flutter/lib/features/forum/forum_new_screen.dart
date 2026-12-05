import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/ui/responsive.dart';
import '../../core/ui/theme.dart';
import '../../core/ui/toast.dart';
import 'forum_repository.dart';
import 'post_form.dart';

/// Write a new post (route `/forum/new`). Online only: moderation and notifications happen on the server.
class ForumNewScreen extends ConsumerWidget {
  const ForumNewScreen({super.key});

  static const _hint = 'You will automatically follow your post and be notified of replies.';

  void _back(BuildContext context) => context.canPop() ? context.pop() : context.go('/forum');

  Widget _form(BuildContext context, WidgetRef ref) => PostForm(
        submitLabel: 'Publish',
        onCancel: () => _back(context),
        onSubmit: (v) async {
          final repo = ref.read(forumRepositoryProvider);
          final post = await repo.createPost(title: v.title, body: v.body, category: v.category, tags: v.tags);
          ref.read(forumVersionProvider.notifier).bump();
          toast('Post published');
          if (context.mounted) context.pushReplacement('/forum/${post.id}');
        },
      );

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (isWebLayout(context)) {
      // PWA: centered max-w-3xl column, page header with a back button, the form in a card.
      return Scaffold(
        backgroundColor: Colors.transparent,
        body: SingleChildScrollView(
          child: PageContainer(
            maxWidth: 768,
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              WebPageHeader(
                title: 'New forum post',
                subtitle: _hint,
                leading: IconButton(tooltip: 'Back to the forum', onPressed: () => _back(context), icon: const Icon(Icons.arrow_back)),
              ),
              Card(child: Padding(padding: const EdgeInsets.all(24), child: _form(context, ref))),
            ]),
          ),
        ),
      );
    }
    return Scaffold(
      appBar: AppBar(title: const Text('New post')),
      body: SingleChildScrollView(
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        padding: const EdgeInsets.all(16),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              const Text(_hint, style: TextStyle(color: muted, fontSize: 13)),
              const SizedBox(height: 14),
              Card(child: Padding(padding: const EdgeInsets.all(16), child: _form(context, ref))),
            ]),
          ),
        ),
      ),
    );
  }
}
