import 'dart:async';

import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/api/api_exception.dart';
import '../../core/auth/auth_controller.dart';
import '../../core/data/data_providers.dart';
import '../../core/db/local_db.dart';
import '../../core/models/trip.dart';
import '../../core/ui/responsive.dart';
import '../../core/ui/theme.dart';
import '../../core/ui/toast.dart';
import '../../core/ui/widgets.dart';
import '../../core/util/file_saver.dart';
import '../../core/util/json.dart';
import 'share_link.dart';

/// Public share link of a trip (owner only): create, QR code, copy, share, open, public PDF, revoke.
///
/// The link and the QR code are built on the device from the stored `shareToken` (see
/// [shareLinkFor]), so they show offline too; creating, revoking and checking the link need a connection.
class ShareLinkCard extends ConsumerStatefulWidget {
  const ShareLinkCard({super.key, required this.trip});

  final Trip trip;

  @override
  ConsumerState<ShareLinkCard> createState() => _ShareLinkCardState();
}

class _ShareLinkCardState extends ConsumerState<ShareLinkCard> {
  bool _busy = false;
  bool _pdfBusy = false;
  String? _verifiedToken;

  Trip get trip => widget.trip;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _verify());
  }

  /// A link revoked from another device must disappear here too: GET answers 404 when it is disabled.
  Future<void> _verify() async {
    final token = trip.shareToken;
    if (!mounted || token == null || _verifiedToken == token || !ref.read(onlineProvider)) return;
    _verifiedToken = token;
    try {
      await ref.read(apiClientProvider).get('/trips/${trip.id}/share');
    } on ApiException catch (err) {
      if (err.status == 404) await LocalDb.merge(Entity.trips, trip.id, {'shareToken': null});
    } catch (_) {
      // offline or server down: keep what we have
    }
  }

  Future<void> _enable() async {
    setState(() => _busy = true);
    try {
      final data = asMap(await ref.read(apiClientProvider).post('/trips/${trip.id}/share'));
      await LocalDb.merge(Entity.trips, trip.id, {'shareToken': data['shareToken']});
      _verifiedToken = strOrNull(data['shareToken']);
      toast('Share link created');
    } catch (err) {
      toast(errorMessage(err), error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _revoke() async {
    final ok = await confirmDialog(
      context,
      title: 'Revoke the link?',
      message: 'People who have it will no longer be able to open the itinerary.',
      confirmLabel: 'Revoke link',
      destructive: true,
    );
    if (!ok) return;
    setState(() => _busy = true);
    try {
      await ref.read(apiClientProvider).delete('/trips/${trip.id}/share');
      await LocalDb.merge(Entity.trips, trip.id, {'shareToken': null});
      toast('Share link revoked');
    } catch (err) {
      toast(errorMessage(err), error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _downloadPdf(String token) async {
    setState(() => _pdfBusy = true);
    try {
      await saveAndOpenBytes(await fetchSharedPdf(token), sharedPdfFileName(trip.title));
    } catch (err) {
      toast(errorMessage(err), error: true);
    } finally {
      if (mounted) setState(() => _pdfBusy = false);
    }
  }

  Future<void> _open(String url) async {
    if (!await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication)) toast('The link could not be opened', error: true);
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<bool>(onlineProvider, (_, online) {
      if (online) unawaited(_verify());
    });
    final online = ref.watch(onlineProvider);
    final token = trip.shareToken;
    final url = token == null ? null : shareLinkFor(token);
    final web = isWebLayout(context);

    return SectionCard(
      title: 'Public share link',
      subtitle: 'Anyone with the link can see the itinerary read-only, without an account, and download it as a PDF. '
          'The budget, expenses and journal stay private.',
      child: url == null
          ? Align(
              alignment: Alignment.centerLeft,
              child: FilledButton.icon(
                onPressed: online && !_busy ? _enable : null,
                icon: _busy ? const SizedBox(height: 16, width: 16, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.link),
                label: Text(online ? 'Create share link' : 'Needs a connection'),
              ),
            )
          : LayoutBuilder(builder: (context, c) {
              final qr = _QrBox(url: url);
              final details = _details(url, token!, online);
              if (web && c.maxWidth >= 480) {
                return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [qr, const SizedBox(width: 20), Expanded(child: details)]);
              }
              return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [Center(child: qr), const SizedBox(height: 14), details]);
            }),
    );
  }

  Widget _details(String url, String token, bool online) {
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(8), border: Border.all(color: line)),
        child: SelectableText(url, style: const TextStyle(fontSize: 13, color: brandDark)),
      ),
      const SizedBox(height: 8),
      const Text(
        'Scan the QR code with a phone, or send the link to family and friends. It is also printed on the exported PDF.',
        style: TextStyle(color: muted, fontSize: 12),
      ),
      const SizedBox(height: 10),
      Wrap(spacing: 8, runSpacing: 8, children: [
        OutlinedButton.icon(
          onPressed: () async {
            await Clipboard.setData(ClipboardData(text: url));
            toast('Link copied');
          },
          icon: const Icon(Icons.copy, size: 18),
          label: const Text('Copy'),
        ),
        OutlinedButton.icon(
          onPressed: () => SharePlus.instance.share(ShareParams(text: url, subject: trip.title)),
          icon: const Icon(Icons.share_outlined, size: 18),
          label: const Text('Share'),
        ),
        OutlinedButton.icon(
          onPressed: () => _open(url),
          icon: const Icon(Icons.open_in_new, size: 18),
          label: const Text('Open'),
        ),
        OutlinedButton.icon(
          onPressed: online && !_pdfBusy ? () => _downloadPdf(token) : null,
          icon: _pdfBusy ? const SizedBox(height: 16, width: 16, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.picture_as_pdf_outlined, size: 18),
          label: const Text('Public PDF'),
        ),
        TextButton.icon(
          onPressed: online && !_busy ? _revoke : null,
          icon: const Icon(Icons.link_off, size: 18),
          label: const Text('Revoke link'),
        ),
      ]),
    ]);
  }
}

/// QR code of the share link on a white tile (always dark on white so every scanner reads it).
class _QrBox extends StatelessWidget {
  const _QrBox({required this.url});

  final String url;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(6),
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(8), border: Border.all(color: line)),
        child: QrImageView(
          data: url,
          size: 140,
          padding: EdgeInsets.zero,
          backgroundColor: Colors.white,
          semanticsLabel: 'QR code of the share link',
          eyeStyle: const QrEyeStyle(eyeShape: QrEyeShape.square, color: brandDark),
          dataModuleStyle: const QrDataModuleStyle(dataModuleShape: QrDataModuleShape.square, color: brandDark),
        ),
      );
}
