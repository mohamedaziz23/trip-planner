import 'package:material_ui/material_ui.dart';

import 'theme.dart';

/// Lets any code (providers, sync engine) show a message without a BuildContext.
final GlobalKey<ScaffoldMessengerState> messengerKey = GlobalKey<ScaffoldMessengerState>();

/// Short message at the bottom of the screen.
void toast(String message, {bool error = false}) {
  final messenger = messengerKey.currentState;
  if (messenger == null) return;
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: error ? danger : ink,
        duration: Duration(seconds: error ? 5 : 3),
      ),
    );
}
