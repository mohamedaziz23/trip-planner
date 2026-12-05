import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/auth/auth_controller.dart';
import '../../core/ui/theme.dart';
import '../../core/util/json.dart';
import 'captcha_logic.dart';

/// Creates the controller of a captcha box wired to `GET /auth/captcha` (public endpoint).
/// Call `controller.load()` once (the field does it when [CaptchaField.autoLoad] is true).
CaptchaController createCaptchaController(WidgetRef ref) {
  final api = ref.read(apiClientProvider); // captured now: the timer may fire when the screen is gone
  return CaptchaController(fetch: () async => CaptchaChallenge.fromJson(asMap(await api.get('/auth/captcha', auth: false))));
}

/// Port of `trip-planner-web/src/components/Captcha.tsx`: SVG image from the API, a refresh button
/// and the answer field. The state lives in [controller] so the screen can read the answer and
/// ask for a fresh challenge after a failed attempt.
class CaptchaField extends StatefulWidget {
  const CaptchaField({super.key, required this.controller, this.errorText, this.autoLoad = true, this.onSubmitted});

  final CaptchaController controller;
  final String? errorText;
  final bool autoLoad;
  final VoidCallback? onSubmitted;

  @override
  State<CaptchaField> createState() => _CaptchaFieldState();
}

class _CaptchaFieldState extends State<CaptchaField> {
  @override
  void initState() {
    super.initState();
    if (widget.autoLoad && widget.controller.challenge == null && !widget.controller.loading) {
      widget.controller.load();
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: widget.controller,
        builder: (context, _) {
          final c = widget.controller;
          final challenge = c.challenge;
          return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('Security check', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
            const SizedBox(height: 6),
            Row(children: [
              Container(
                width: 180,
                height: 60,
                clipBehavior: Clip.antiAlias,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: brandLight.withValues(alpha: 0.4),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: widget.errorText != null ? danger : line),
                ),
                child: _image(c, challenge),
              ),
              const SizedBox(width: 4),
              IconButton(
                tooltip: 'Show another captcha',
                onPressed: c.loading ? null : c.reload,
                icon: const Icon(Icons.refresh, size: 20),
              ),
            ]),
            const SizedBox(height: 8),
            TextField(
              controller: c.answer,
              enabled: challenge != null,
              autocorrect: false,
              enableSuggestions: false,
              maxLength: 10,
              textCapitalization: TextCapitalization.none,
              textInputAction: TextInputAction.done,
              onSubmitted: widget.onSubmitted == null ? null : (_) => widget.onSubmitted!(),
              decoration: InputDecoration(
                labelText: 'Type the characters',
                counterText: '',
                errorText: widget.errorText,
                prefixIcon: const Icon(Icons.shield_outlined, size: 20),
              ),
            ),
          ]);
        },
      );

  Widget _image(CaptchaController c, CaptchaChallenge? challenge) {
    if (challenge != null) {
      return Semantics(
        label: 'Captcha: type the 5 characters shown',
        image: true,
        child: SvgPicture.string(
          challenge.svg,
          width: 180,
          height: 60,
          errorBuilder: (_, _, _) => const Padding(padding: EdgeInsets.all(8), child: Text('Image error, tap refresh', style: TextStyle(color: muted, fontSize: 12))),
        ),
      );
    }
    if (c.loading || c.loadError == null) {
      return const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2));
    }
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: Text(c.loadError!, textAlign: TextAlign.center, style: const TextStyle(color: muted, fontSize: 12), maxLines: 3, overflow: TextOverflow.ellipsis),
    );
  }
}
