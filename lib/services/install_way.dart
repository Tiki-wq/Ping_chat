/// How this device can put Ping on its Home Screen.
enum InstallWay {
  /// Already there, or this browser can't do it.
  none,

  /// The browser shows its own install box.
  prompt,

  /// iPhone and iPad: through the Share button.
  share,

  /// Android browsers that show no install box: through their menu.
  menu,

  /// Inside another app, such as Instagram, which can't add websites.
  otherBrowser,
}
