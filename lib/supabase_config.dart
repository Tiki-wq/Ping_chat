/// Where Ping keeps its data. Both are meant to be public: they only say which
/// project this is. The rules of the database decide who may see what.
const supabaseUrl = 'https://qwhheepefsqezlwxsmbe.supabase.co';
const supabaseKey = 'sb_publishable_HvC7iEqFhWx-Lx6yR8GQpA_NgAOkWzY';

/// The public "site key" of Cloudflare Turnstile, which keeps robots from making
/// accounts. Empty: no check. See "Keep robots out" in README.md.
const turnstileKey = String.fromEnvironment('PING_TURNSTILE');

/// Where Ping lives on the web.
const pingAddress = 'https://ping-chat.masea.com.ng/';
