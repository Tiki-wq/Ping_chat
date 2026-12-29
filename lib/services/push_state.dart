enum PushState {
  /// This device can't have them, or there is no server yet.
  unavailable,

  /// iPhones only allow them once Ping is on the Home Screen.
  needsHome,
  off,
  on,

  /// Refused in the settings of the browser or phone.
  denied,
}
