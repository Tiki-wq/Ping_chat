/// false = demo mode: sample chats held in memory, no setup needed.
/// true  = real accounts and real-time messages through Supabase.
const bool isOnline = bool.fromEnvironment('ONLINE', defaultValue: true);
