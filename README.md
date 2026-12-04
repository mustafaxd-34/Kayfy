# Kayfy

Kayfy is an Android-first messaging app built with Flutter and Supabase.

## Features in the current app
- Email/password registration and sign-in.
- Public user profiles and username search.
- One-to-one conversations.
- Group conversations.
- Realtime text messaging.
- Conversation list and sign-out.
- Supabase Row Level Security policies.
- Glass (glassmorphism) UI.
- Replies, emoji reactions, edit and delete-for-everyone.
- Read receipts (✓ / ✓✓), typing indicator, unread badges.
- Pin, mute and archive chats; chat filters and search.
- Image messages (private Supabase Storage bucket).
- Emoji keyboard, profile picture, bio and name editing (Settings), contact info page.

## Run locally
1. Install Flutter stable, Android Studio, and Java 17.
2. If the Android platform folder is absent, generate it:
   ```powershell
   flutter create --org com.kayfy --project-name kayfy --platforms=android .
   ```
3. Create `env.json` in the project root:
   ```json
   {
     "SUPABASE_URL": "https://YOUR_PROJECT_REF.supabase.co",
     "SUPABASE_PUBLISHABLE_KEY": "YOUR_PUBLISHABLE_KEY"
   }
   ```
4. Run:
   ```powershell
   flutter pub get
   flutter run --dart-define-from-file=env.json
   ```

## Build APK
The GitHub Actions workflow `.github/workflows/android.yml` builds a release APK on pushes to main/master or when manually dispatched. The APK is uploaded as a workflow artifact.

## Supabase
SQL migrations live in `supabase/migrations/`. Keep Row Level Security enabled.
Never commit `env.json`, a database password, or a Supabase secret/service-role key. The Flutter client must only use the publishable key.

## Roadmap
- Profile editing and avatars
- File/voice attachments
- Push notifications, last seen/online status
- Status/stories, forwarding, starred messages
- Voice/video calling (requires a signaling and TURN infrastructure plan)
