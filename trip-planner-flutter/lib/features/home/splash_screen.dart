import 'package:material_ui/material_ui.dart';

import '../auth/auth_widgets.dart';

/// Shown while the stored session is being restored.
class SplashScreen extends StatelessWidget {
  const SplashScreen({super.key});

  @override
  Widget build(BuildContext context) => const Scaffold(
        body: Center(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            AppLogo(size: 72),
            SizedBox(height: 24),
            CircularProgressIndicator(),
          ]),
        ),
      );
}
