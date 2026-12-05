import 'package:material_ui/material_ui.dart';

/// Scrolling body of a trip tab in the web layout (no outer centering: the trip page already centers
/// the tabs in a ~1120 px column). Scrolls itself when it gets a bounded height, and simply lays its
/// children out in a column when the parent already scrolls (unbounded height).
class WebTabBody extends StatelessWidget {
  const WebTabBody({super.key, required this.children, this.controller, this.padding = const EdgeInsets.fromLTRB(0, 16, 0, 32)});

  final List<Widget> children;
  final ScrollController? controller;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) => Material(
        type: MaterialType.transparency,
        child: LayoutBuilder(
          builder: (context, constraints) {
            if (constraints.hasBoundedHeight) {
              return ListView(controller: controller, padding: padding, children: children);
            }
            return Padding(padding: padding, child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children));
          },
        ),
      );
}

/// Small filled / outlined button height used in section headers (PWA `Button size="sm"`).
const Size webSmallButton = Size(0, 36);
