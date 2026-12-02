# Kayfy

Kayfy is an Android-first messaging app built with Flutter and Supabase.

## Current foundation

- Flutter application scaffold
- Supabase Flutter SDK dependency
- Environment-based Supabase configuration
- Initial brand colors and welcome screen
- Supabase database migration for profiles, conversations, members, and messages

## Requirements

- Flutter stable
- Android SDK
- Java version supported by the installed Flutter/Android Gradle toolchain

## Local setup

1. Install Flutter and Android Studio.
2. Generate the Android platform folder if it is not present:

   ```powershell
   flutter create --org com.kayfy --project-name kayfy --platforms=android .
   ```

3. Install dependencies:

   ```powershell
   flutter pub get
   ```

4. Copy `env.example.json` to `env.json`.
5. Set your Supabase Project URL and Publishable Key in `env.json`.
6. Run on a connected Android device:

   ```powershell
   flutter run --dart-define-from-file=env.json
   ```

## Security

- Never commit `env.json`, a Supabase secret key, or the database password.
- The mobile app must only use the Supabase publishable key.
- Keep Row Level Security enabled and review policies before production release.

## Supabase migration

SQL migration files are stored in `supabase/migrations/`.

## Roadmap

1. Authentication and profiles
2. User discovery
3. One-to-one conversations
4. Realtime text messages
5. Media attachments and voice messages
6. Groups and stories
7. Push notifications
8. Voice/video calling
