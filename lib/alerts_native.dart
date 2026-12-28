/// Phones get their notifications in another way.
bool get alertsAvailable => false;
bool get alertsAllowed => false;

Future<bool> askForAlerts() async => false;

void showAlert(
    String title, String text, String tag, void Function()? onOpen) {}
