import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:web/web.dart' as web;

// Some phone browsers don't have this at all.
bool get alertsAvailable => globalContext.has('Notification');

bool get alertsAllowed =>
    alertsAvailable && web.Notification.permission == 'granted';

Future<bool> askForAlerts() async {
  if (!alertsAvailable) return false;
  final answer = await web.Notification.requestPermission().toDart;
  return answer.toDart == 'granted';
}

void showAlert(String title, String text, String tag, void Function()? onOpen) {
  if (web.document.visibilityState == 'visible' && web.document.hasFocus()) {
    return;
  }
  try {
    final note = web.Notification(
        title,
        web.NotificationOptions(
            body: text, tag: tag, icon: 'icons/Icon-192.png'));
    note.onclick = (web.Event _) {
      web.window.focus();
      onOpen?.call();
      note.close();
    }.toJS;
  } catch (_) {
    // Android browsers only allow this from a service worker.
  }
}
