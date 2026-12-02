# Kayfy

Kayfy is an Android-first messaging app built with Flutter and Supabase.

## Included in this milestone

- Email/password sign up and sign in
- Profile creation from Supabase Auth metadata
- Search registered users by username or display name
- Start or reopen one-to-one conversations
- Send and receive realtime text messages
- Row Level Security on profile, conversation, membership, and message tables
- Kayfy SVG brand mark

## Requirements

- Flutter stable and Android SDK
- A Java version supported by the installed Flutter/Android Gradle toolchain

## Run locally

1. Clone the repository.
2. If the Android platform folder is not present, generate it:

   ```powershell
   flutter create --org com.kayfy --project-name kayfy --platforms=android .
   ```

3. Run `flutter pub get`.
4. Copy `env.example.json` to `env.json` and fill in your Supabase Project URL and Publishable Key.
5. Run:

   ```powershell
   flutter run --dart-define-from-file=env.json
   ```

## Security

- Only use the Supabase publishable key in the Flutter app.
- Never put a Supabase secret/service_role key or database password in the app or GitHub.
- Do not commit `env.json`; it is ignored by Git.
- Keep Row Level Security enabled.

## Next roadmap

- Profile editing and avatars
- Group conversations
- Image, audio, and file messages
- Push notifications
- Voice and video calls
