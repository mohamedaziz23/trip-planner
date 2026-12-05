import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:material_ui/material_ui.dart';

import 'theme.dart';

// Two designs, one app:
// - the BROWSER gets the layout of the old PWA (top bar, wide multi-column pages, centered dialogs);
// - Android / iOS keep the mobile layout (bottom navigation, full-screen pages, bottom sheets).
// A very narrow browser window (a phone browser) falls back to the mobile layout, exactly like the PWA did.

/// Tailwind `sm`: below it the PWA switched to its mobile layout.
const double webBreakpoint = 640;

/// Tailwind `lg`: multi-column pages start here.
const double desktopBreakpoint = 1024;

/// Tailwind `max-w-6xl`: width of the page content.
const double pageMaxWidth = 1152;

/// true in a browser wide enough for the PWA-style layout.
bool isWebLayout(BuildContext context) => kIsWeb && MediaQuery.sizeOf(context).width >= webBreakpoint;

/// true in a wide browser window (two or three columns).
bool isDesktopLayout(BuildContext context) => kIsWeb && MediaQuery.sizeOf(context).width >= desktopBreakpoint;

/// Centers page content and caps its width.
class PageContainer extends StatelessWidget {
  const PageContainer({super.key, required this.child, this.maxWidth = pageMaxWidth, this.padding = const EdgeInsets.symmetric(horizontal: 16, vertical: 24)});

  final Widget child;
  final double maxWidth;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) => Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(constraints: BoxConstraints(maxWidth: maxWidth), child: Padding(padding: padding, child: child)),
      );
}

/// Title row of a web page (like the PWA `PageHeader`): title and subtitle on the left, actions on the right.
class WebPageHeader extends StatelessWidget {
  const WebPageHeader({super.key, required this.title, this.subtitle, this.actions = const [], this.leading});

  final String title;
  final String? subtitle;
  final List<Widget> actions;

  /// Optional widget before the title (a back button).
  final Widget? leading;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 24),
        child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
          if (leading != null) Padding(padding: const EdgeInsets.only(right: 8), child: leading),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800, color: ink)),
              if (subtitle != null) Padding(padding: const EdgeInsets.only(top: 4), child: Text(subtitle!, style: const TextStyle(color: muted))),
            ]),
          ),
          if (actions.isNotEmpty) Wrap(spacing: 8, children: actions),
        ]),
      );
}
