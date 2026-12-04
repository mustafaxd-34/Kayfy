# Kayfy v2 — setup guide

## 1) Database (Supabase → SQL Editor), run in order
1. `supabase/migrations/202612030003_profile_avatars.sql` (if not run yet)
2. `supabase/migrations/202612040001_kayfy_v2.sql`  ← new: ticks, last seen, group photo, delete-for-me, starred, block, files/voice, push tokens

## 2) Password reset by email code
Supabase → Authentication → Email Templates → **Reset Password**. Put the code in the template body:

    <h2>Reset your Kayfy password</h2>
    <p>Your code: <b>{{ .Token }}</b></p>

## 3) Push notifications (when the app is closed) — optional
1. Create a Firebase project → add an **Android app** with package name `com.kayfy.kayfy`.
2. Download `google-services.json` and put it at the **repository root** (next to `pubspec.yaml`).
   The GitHub workflow copies it into the Android project automatically.
3. Firebase → Project settings → Service accounts → **Generate new private key** (JSON).
4. Install the Supabase CLI, then:

       supabase secrets set FIREBASE_SERVICE_ACCOUNT='<paste the whole JSON on one line>'
       supabase secrets set WEBHOOK_SECRET='any-long-random-string'
       supabase functions deploy notify-message --no-verify-jwt

5. Supabase → Database → **Webhooks** → Create: table `messages`, event **INSERT**, type
   *Supabase Edge Functions* → `notify-message`, add HTTP header `x-webhook-secret` = the same secret.

Without `google-services.json` the app still builds and works (in-app banners only).

## 4) New Storage notes
* `chat-media` (private): photos, voice, files, video — 50 MB max per file.
* `avatars` (public): profile and group pictures.
