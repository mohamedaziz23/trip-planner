import 'dart:ui' as ui;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api/api_client.dart';
import '../../core/api/api_exception.dart';
import '../../core/auth/auth_controller.dart';
import '../../core/data/data_providers.dart';
import '../../core/models/user.dart';
import '../../core/ui/theme.dart';
import '../../core/ui/toast.dart';
import '../../core/ui/widgets.dart';
import '../../core/util/json.dart';
import 'avatar_crop.dart';

/// Biggest photo the API accepts (`imageUpload`: 5 MB).
const maxAvatarSourceBytes = 5 * 1024 * 1024;

/// Profile photo: choose, crop / zoom, save or remove. Port of `trip-planner-web/src/components/AvatarEditor.tsx`.
///
/// [web] = the PWA layout (a bordered box with a big avatar and the hint text, no name / email since
/// the profile form below has them); otherwise the compact mobile header card content.
/// After a change the new user JSON goes through `authProvider.setUser`, which updates every avatar
/// of the app (top bar, trips, journal...) that reads the current user.
class AvatarEditor extends ConsumerStatefulWidget {
  const AvatarEditor({super.key, required this.user, this.web = false});

  final AppUser user;
  final bool web;

  @override
  ConsumerState<AvatarEditor> createState() => _AvatarEditorState();
}

enum _Busy { save, remove }

class _AvatarEditorState extends ConsumerState<AvatarEditor> {
  _Busy? _busy;

  Future<void> _change() async {
    ui.Image? image;
    try {
      final file = await ImagePicker().pickImage(source: ImageSource.gallery, maxWidth: 1600, imageQuality: 90);
      if (file == null) return;
      if (await file.length() > maxAvatarSourceBytes) {
        toast('The image must be 5 MB or less', error: true);
        return;
      }
      try {
        image = await decodeAvatarSource(await file.readAsBytes());
      } catch (_) {
        toast('This image could not be read. Try another one.', error: true);
        return;
      }
      if (!mounted) return;
      final cropped = await showAvatarCropDialog(context, image);
      if (cropped == null || !mounted) return;
      setState(() => _busy = _Busy.save);
      final form = await ApiClient.imageForm('avatar', [XFile.fromData(cropped, name: 'avatar.png', mimeType: 'image/png')]);
      final data = await ref.read(apiClientProvider).post('/users/me/avatar', form: form);
      await ref.read(authProvider.notifier).setUser(asMap(data));
      toast('Profile photo updated');
    } catch (e) {
      toast(errorMessage(e), error: true);
    } finally {
      image?.dispose();
      if (mounted) setState(() => _busy = null);
    }
  }

  Future<void> _remove() async {
    final ok = await confirmDialog(
      context,
      title: 'Remove your profile photo?',
      message: 'Your initials will be shown instead.',
      confirmLabel: 'Remove',
      destructive: true,
    );
    if (!ok || !mounted) return;
    setState(() => _busy = _Busy.remove);
    try {
      final data = await ref.read(apiClientProvider).delete('/users/me/avatar');
      await ref.read(authProvider.notifier).setUser(asMap(data));
      toast('Profile photo removed');
    } catch (e) {
      toast(errorMessage(e), error: true);
    } finally {
      if (mounted) setState(() => _busy = null);
    }
  }

  Widget _spinner() => const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2));

  List<Widget> _buttons(bool online) {
    final user = widget.user;
    final busy = _busy != null;
    return [
      OutlinedButton.icon(
        onPressed: (busy || !online) ? null : _change,
        icon: _busy == _Busy.save ? _spinner() : Icon(widget.web ? Icons.upload_outlined : Icons.photo_camera_outlined, size: 18),
        label: Text(user.avatarUrl == null && widget.web ? 'Upload a photo' : 'Change photo'),
      ),
      if (user.avatarUrl != null)
        TextButton.icon(
          onPressed: (busy || !online) ? null : _remove,
          style: TextButton.styleFrom(foregroundColor: danger),
          icon: _busy == _Busy.remove ? _spinner() : const Icon(Icons.delete_outline, size: 18),
          label: const Text('Remove photo'),
        ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final user = widget.user;
    final online = ref.watch(onlineProvider);
    if (widget.web) {
      return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('Profile photo', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14)),
        const SizedBox(height: 8),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(borderRadius: BorderRadius.circular(12), border: Border.all(color: line)),
          child: Wrap(spacing: 20, runSpacing: 12, crossAxisAlignment: WrapCrossAlignment.center, children: [
            UserAvatar(name: user.name, url: user.avatarUrl, radius: 48),
            ConstrainedBox(
              constraints: const BoxConstraints(minWidth: 200, maxWidth: 440),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(
                  online ? 'Choose an image, then move and zoom it to frame your face. JPEG, PNG, WebP, GIF or AVIF, 5 MB max.' : 'Changing the photo needs a connection.',
                  style: const TextStyle(color: muted, fontSize: 13.5),
                ),
                const SizedBox(height: 10),
                Wrap(spacing: 8, runSpacing: 4, children: _buttons(online)),
              ]),
            ),
          ]),
        ),
      ]);
    }
    return Row(children: [
      UserAvatar(name: user.name, url: user.avatarUrl, radius: 36),
      const SizedBox(width: 16),
      Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(user.name, style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700), overflow: TextOverflow.ellipsis),
          Text(user.email, style: const TextStyle(color: muted), overflow: TextOverflow.ellipsis),
          const SizedBox(height: 4),
          if (user.isAdmin) const TagBadge('Administrator'),
          const SizedBox(height: 8),
          Wrap(spacing: 8, runSpacing: 4, children: _buttons(online)),
        ]),
      ),
    ]);
  }
}
