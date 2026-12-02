class SupabaseConfig {
  const SupabaseConfig._();

  // Publishable keys are designed for client-side apps. Never place a
  // Supabase secret/service_role key in this file.
  static const url = String.fromEnvironment(
    'SUPABASE_URL',
    defaultValue: 'https://isxrrnxnmdztsysngfzi.supabase.co',
  );
  static const publishableKey = String.fromEnvironment(
    'SUPABASE_PUBLISHABLE_KEY',
    defaultValue: 'sb_publishable_bM-f81jLyWez4JUvZmYrvQ_gdgwmQIG',
  );

  static bool get isConfigured =>
      url.isNotEmpty && publishableKey.isNotEmpty;
}
