/// false = demo mode: sample chats held in memory, no setup needed.
/// true  = real accounts and real-time messages through Firebase.
///
/// Change defaultValue to true once you finish the Firebase steps in README.md.
const bool useFirebase = bool.fromEnvironment('FIREBASE', defaultValue: true);
