// Brings an old password over the first time somebody signs in after the move.
//
// Nobody can read the passwords in Firebase, not even the owner. But Firebase
// still says whether one is right. If it is, it is saved here, and Firebase
// isn't asked again for this account.
import { createClient } from 'npm:@supabase/supabase-js@2';

// The public key of the Firebase project, which is also in the old website.
const FIREBASE_KEY = 'AIzaSyD79yGaXNj40hKhRcdWMSg9Yxk8h_BIY8Q';

const headers = {
  'access-control-allow-origin': '*',
  'access-control-allow-headers': 'authorization, apikey, content-type',
  'content-type': 'application/json',
};
const say = (status: number, body: unknown) =>
  new Response(JSON.stringify(body), { status, headers });

Deno.serve(async (request) => {
  if (request.method === 'OPTIONS') return new Response('ok', { headers });
  try {
    const { email, password } = await request.json();
    if (typeof email !== 'string' || typeof password !== 'string' ||
        email.length > 320 || password.length > 1000) {
      return say(400, { error: 'invalid' });
    }
    const admin = createClient(Deno.env.get('SUPABASE_URL')!,
      Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!,
      { auth: { persistSession: false, autoRefreshToken: false } });

    // Only for people who were moved and have not signed in since.
    const { data: waiting } = await admin.rpc('old_account', { address: email });
    if (!waiting) return say(401, { error: 'no' });

    const answer = await fetch(
      'https://identitytoolkit.googleapis.com/v1/accounts:signInWithPassword?key=' + FIREBASE_KEY,
      {
        method: 'POST',
        headers: { 'content-type': 'application/json' },
        body: JSON.stringify({ email, password, returnSecureToken: false }),
      });
    const found = await answer.json();
    if (!answer.ok || found.localId !== waiting.uid) return say(401, { error: 'no' });

    const { error } = await admin.auth.admin.updateUserById(waiting.id, {
      password,
      app_metadata: { uid: waiting.uid, old: false },
    });
    return error ? say(500, { error: 'later' }) : say(200, { ok: true });
  } catch {
    return say(500, { error: 'later' });
  }
});
