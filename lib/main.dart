import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'app_preferences.dart';
import 'config/supabase_config.dart';
import 'screens/auth_screen.dart';
import 'screens/home_screen.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Show the real error text instead of a blank grey box (also in release builds).
  ErrorWidget.builder = (details) => Container(
        padding: const EdgeInsets.all(10),
        color: const Color(0x33FF0000),
        child: Text(
          details.exceptionAsString(),
          maxLines: 12,
          overflow: TextOverflow.ellipsis,
          textDirection: TextDirection.ltr,
          style: const TextStyle(
              color: Color(0xFFB00020),
              fontSize: 12,
              decoration: TextDecoration.none,
              fontWeight: FontWeight.normal),
        ),
      );
  await KayfyPreferences.instance.load();
  if (SupabaseConfig.isConfigured) {
    await Supabase.initialize(
        url: SupabaseConfig.url, publishableKey: SupabaseConfig.publishableKey);
  }
  runApp(const KayfyApp());
}

ThemeData _theme(ColorScheme scheme, bool dark) => ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      scaffoldBackgroundColor:
          dark ? const Color(0xFF07130F) : const Color(0xFFEAF5EF),
      appBarTheme: AppBarTheme(
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        foregroundColor: scheme.onSurface,
        systemOverlayStyle:
            dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: Colors.white.withValues(alpha: dark ? .08 : .6),
        border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(22), borderSide: BorderSide.none),
      ),
      bottomSheetTheme: const BottomSheetThemeData(
          backgroundColor: Colors.transparent, elevation: 0),
    );

class KayfyApp extends StatelessWidget {
  const KayfyApp({super.key});
  @override
  Widget build(BuildContext context) {
    final p = KayfyPreferences.instance;
    return AnimatedBuilder(
      animation: p,
      builder: (context, _) {
        ColorScheme scheme(bool dark) => ColorScheme.fromSeed(
            seedColor: p.seedColor,
            brightness: dark ? Brightness.dark : Brightness.light);
        return MaterialApp(
          title: 'Kayfy',
          debugShowCheckedModeBanner: false,
          locale: p.locale,
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          supportedLocales: const [Locale('ar'), Locale('en')],
          themeMode: p.themeMode,
          theme: _theme(scheme(false), false),
          darkTheme: _theme(scheme(true), true),
          builder: (context, child) => Directionality(
            textDirection: p.isArabic ? TextDirection.rtl : TextDirection.ltr,
            child: child ?? const SizedBox.shrink(),
          ),
          home: !SupabaseConfig.isConfigured
              ? const Scaffold(
                  body: Center(
                      child: Padding(
                          padding: EdgeInsets.all(28),
                          child: Text('Supabase configuration is missing.',
                              textAlign: TextAlign.center))))
              : StreamBuilder<AuthState>(
                  stream: Supabase.instance.client.auth.onAuthStateChange,
                  builder: (context, snapshot) =>
                      Supabase.instance.client.auth.currentSession == null
                          ? const AuthScreen()
                          : const HomeScreen(),
                ),
        );
      },
    );
  }
}
