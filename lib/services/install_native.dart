import 'package:flutter/foundation.dart';

import 'install_way.dart';

/// The installed app has nothing to add.
class Install extends ChangeNotifier {
  Install._();

  static final Install instance = Install._();

  InstallWay get way => InstallWay.none;

  Future<bool> prompt() async => false;
}
