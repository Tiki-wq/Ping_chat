/// Where Ping keeps its data. Both are meant to be public: they only say which
/// project this is. The rules of the database decide who may see what.
const supabaseUrl = String.fromEnvironment('SUPABASE_URL', defaultValue: '');
const supabaseKey = String.fromEnvironment('SUPABASE_KEY', defaultValue: '');

/// Where Ping lives on the web.
const pingAddress = 'https://ping-chat.masea.com.ng/';
