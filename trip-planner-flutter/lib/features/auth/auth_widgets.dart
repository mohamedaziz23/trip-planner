import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api/api_exception.dart';
import '../../core/config/app_config.dart';
import '../../core/ui/theme.dart';
import '../../core/ui/toast.dart';

/// App logo (pin on a rounded square, like the PWA icon). [inverted] = white square on a coloured background.
class AppLogo extends StatelessWidget {
  const AppLogo({super.key, this.size = 56, this.inverted = false});

  final double size;
  final bool inverted;

  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: inverted ? Colors.white : brand,
          borderRadius: BorderRadius.circular(size * 0.26),
          boxShadow: inverted ? [BoxShadow(color: Colors.black.withValues(alpha: 0.18), blurRadius: 18, offset: const Offset(0, 6))] : null,
        ),
        child: Icon(Icons.location_on, color: inverted ? brand : Colors.white, size: size * 0.62),
      );
}

const _features = [
  (Icons.map_outlined, 'Itinerary on a map', 'Add places, drag them into days, see each route.'),
  (Icons.account_balance_wallet_outlined, 'Shared budget', 'Any currency, converted automatically, with alerts.'),
  (Icons.checklist, 'Smart packing list', 'Generated from your trip type, season and travellers.'),
  (Icons.auto_awesome, 'AI trip assistant', 'Describe your trip in a sentence, confirm, done.'),
  (Icons.cloud_off_outlined, 'Works offline', 'Every trip you opened stays usable; changes sync later.'),
];

/// Left panel of the wide layout: brand, promise and feature list on a teal gradient.
class _BrandPanel extends StatelessWidget {
  const _BrandPanel();

  Widget _circle(double size, double alpha) => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(shape: BoxShape.circle, color: Colors.white.withValues(alpha: alpha)),
      );

  @override
  Widget build(BuildContext context) => Container(
        decoration: const BoxDecoration(gradient: LinearGradient(colors: [brand, brandDark], begin: Alignment.topLeft, end: Alignment.bottomRight)),
        child: Stack(children: [
          Positioned(right: -90, top: -90, child: _circle(300, 0.06)),
          Positioned(left: -120, bottom: -140, child: _circle(380, 0.06)),
          Positioned(right: 60, bottom: 90, child: _circle(90, 0.07)),
          Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 64, vertical: 48),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 520),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                  Row(children: [
                    const AppLogo(size: 52, inverted: true),
                    const SizedBox(width: 14),
                    Text('Trip Planner', style: Theme.of(context).textTheme.headlineSmall?.copyWith(color: Colors.white, fontWeight: FontWeight.w800)),
                  ]),
                  const SizedBox(height: 44),
                  Text(
                    'Plan the whole trip together, in one app that works offline.',
                    style: Theme.of(context).textTheme.headlineLarge?.copyWith(color: Colors.white, fontWeight: FontWeight.w800, height: 1.15),
                  ),
                  const SizedBox(height: 14),
                  Text(
                    'Itinerary, budget, packing list and memories for your group — even when roaming is not available.',
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(color: brandLight, height: 1.4),
                  ),
                  const SizedBox(height: 36),
                  for (final f in _features)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 16),
                      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Container(
                          width: 40,
                          height: 40,
                          decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.14), borderRadius: BorderRadius.circular(12)),
                          child: Icon(f.$1, color: Colors.white, size: 21),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text(f.$2, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 15)),
                            const SizedBox(height: 2),
                            Text(f.$3, style: TextStyle(color: Colors.white.withValues(alpha: 0.78), fontSize: 13.5, height: 1.3)),
                          ]),
                        ),
                      ]),
                    ),
                ]),
              ),
            ),
          ),
        ]),
      );
}

/// Compact brand header of the narrow (phone) layout.
class _MobileHeader extends StatelessWidget {
  const _MobileHeader();

  @override
  Widget build(BuildContext context) => Container(
        width: double.infinity,
        decoration: const BoxDecoration(
          gradient: LinearGradient(colors: [brand, brandDark], begin: Alignment.topLeft, end: Alignment.bottomRight),
          borderRadius: BorderRadius.vertical(bottom: Radius.circular(32)),
        ),
        child: SafeArea(
          bottom: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(24, 28, 24, 32),
            child: Column(children: [
              const AppLogo(size: 60, inverted: true),
              const SizedBox(height: 14),
              Text('Trip Planner', style: Theme.of(context).textTheme.headlineSmall?.copyWith(color: Colors.white, fontWeight: FontWeight.w800)),
              const SizedBox(height: 4),
              Text('Plan the whole trip together — even offline.', textAlign: TextAlign.center, style: TextStyle(color: Colors.white.withValues(alpha: 0.85))),
            ]),
          ),
        ),
      );
}

/// Layout shared by login, sign-up and password screens: brand panel + form on wide screens,
/// brand header + form on phones.
class AuthScaffold extends StatelessWidget {
  const AuthScaffold({super.key, required this.title, this.subtitle, required this.child, this.footer, this.showServerButton = false});

  final String title;
  final String? subtitle;
  final Widget child;
  final Widget? footer;
  final bool showServerButton;

  Widget _form(BuildContext context) => ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 440),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Card(
            elevation: 0,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(26, 28, 26, 26),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Text(title, style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800)),
                if (subtitle != null) Padding(padding: const EdgeInsets.only(top: 6), child: Text(subtitle!, style: const TextStyle(color: muted, height: 1.35))),
                const SizedBox(height: 22),
                child,
              ]),
            ),
          ),
          if (footer != null) Padding(padding: const EdgeInsets.only(top: 18), child: Center(child: footer)),
          if (showServerButton) const ServerButton(),
        ]),
      );

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: canvas,
        body: LayoutBuilder(builder: (context, constraints) {
          final wide = constraints.maxWidth >= 900;
          if (wide) {
            return Row(children: [
              const Expanded(flex: 11, child: _BrandPanel()),
              Expanded(
                flex: 9,
                child: Center(child: SingleChildScrollView(padding: const EdgeInsets.all(32), child: _form(context))),
              ),
            ]);
          }
          return SingleChildScrollView(
            child: Column(children: [
              const _MobileHeader(),
              Padding(padding: const EdgeInsets.fromLTRB(20, 24, 20, 28), child: Center(child: _form(context))),
            ]),
          );
        }),
      );
}

/// Password field with a lock icon and a show/hide toggle.
class PasswordField extends StatefulWidget {
  const PasswordField({super.key, required this.controller, this.label = 'Password', this.errorText, this.autofillHints, this.onSubmitted, this.textInputAction});

  final TextEditingController controller;
  final String label;
  final String? errorText;
  final Iterable<String>? autofillHints;
  final ValueChanged<String>? onSubmitted;
  final TextInputAction? textInputAction;

  @override
  State<PasswordField> createState() => _PasswordFieldState();
}

class _PasswordFieldState extends State<PasswordField> {
  bool _hidden = true;

  @override
  Widget build(BuildContext context) => TextField(
        controller: widget.controller,
        obscureText: _hidden,
        autofillHints: widget.autofillHints,
        onSubmitted: widget.onSubmitted,
        textInputAction: widget.textInputAction,
        decoration: InputDecoration(
          labelText: widget.label,
          errorText: widget.errorText,
          prefixIcon: const Icon(Icons.lock_outline, size: 20),
          suffixIcon: IconButton(
            tooltip: _hidden ? 'Show password' : 'Hide password',
            icon: Icon(_hidden ? Icons.visibility_outlined : Icons.visibility_off_outlined, size: 20),
            onPressed: () => setState(() => _hidden = !_hidden),
          ),
        ),
      );
}

/// Red box with an error message.
class ErrorBanner extends StatelessWidget {
  const ErrorBanner(this.message, {super.key});

  final String message;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(color: const Color(0xFFFEE2E2), borderRadius: BorderRadius.circular(10)),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Icon(Icons.error_outline, color: danger, size: 20),
          const SizedBox(width: 8),
          Expanded(child: Text(message, style: const TextStyle(color: Color(0xFF991B1B)))),
        ]),
      );
}

/// Discreet way to point the app to another API (useful on a real phone: http://192.168.x.x:4000).
/// Only an icon is shown: the server address is technical detail that stays inside the dialog.
class ServerButton extends ConsumerWidget {
  const ServerButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => Padding(
        padding: const EdgeInsets.only(top: 4),
        child: Center(
          child: IconButton(
            tooltip: 'Connection settings',
            onPressed: () => showServerDialog(context),
            icon: Icon(Icons.settings_outlined, size: 20, color: muted.withValues(alpha: 0.7)),
          ),
        ),
      );
}

Future<void> showServerDialog(BuildContext context) async {
  final controller = TextEditingController(text: AppConfig.baseUrl);
  final saved = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Connection settings'),
      content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('Address of the Trip Planner API. On a phone use the IP of your computer, e.g. http://192.168.1.20:4000', style: TextStyle(color: muted, fontSize: 13)),
        const SizedBox(height: 12),
        TextField(controller: controller, keyboardType: TextInputType.url, decoration: const InputDecoration(labelText: 'Server URL')),
      ]),
      actions: [
        TextButton(
          onPressed: () async {
            await AppConfig.resetBaseUrl();
            if (ctx.mounted) Navigator.of(ctx).pop(true);
          },
          child: const Text('Reset'),
        ),
        TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('Cancel')),
        FilledButton(
          onPressed: () async {
            await AppConfig.setBaseUrl(controller.text);
            if (ctx.mounted) Navigator.of(ctx).pop(true);
          },
          child: const Text('Save'),
        ),
      ],
    ),
  );
  controller.dispose();
  if (saved == true && context.mounted) {
    toast('Connection settings saved');
    (context as Element).markNeedsBuild();
  }
}

/// Message for a failed login / sign-up call.
String authErrorMessage(Object err) {
  if (err is ApiException && err.status == 429) return 'Too many attempts, wait a few minutes.';
  return errorMessage(err);
}
