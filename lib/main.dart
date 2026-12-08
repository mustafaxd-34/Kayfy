import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'app_preferences.dart';
import 'config/supabase_config.dart';
import 'screens/auth_screen.dart';
import 'screens/home_screen.dart';
import 'services/push_service.dart';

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
  await PushService.init();
  if (SupabaseConfig.isConfigured) {
    await Supabase.initialize(
        url: SupabaseConfig.url, publishableKey: SupabaseConfig.publishableKey);
  }
  runApp(const KayfyApp());
}

ThemeData _theme(Color accent, bool dark) {
  final text = dark ? const Color(0xFFE9EDEF) : const Color(0xFF111B21);
  final sub = dark ? const Color(0xFF8696A0) : const Color(0xFF667781);
  final bar = dark ? const Color(0xFF1F2C34) : const Color(0xFFF7F7F7);
  final surface = dark ? const Color(0xFF111B21) : Colors.white;
  final scheme = ColorScheme.fromSeed(
    seedColor: accent,
    brightness: dark ? Brightness.dark : Brightness.light,
  ).copyWith(
    primary: accent,
    onPrimary: Colors.white,
    surface: surface,
    onSurface: text,
  );
  return ThemeData(
    useMaterial3: true,
    fontFamily: 'IBMPlexSansArabic',
    colorScheme: scheme,
    scaffoldBackgroundColor: surface,
    appBarTheme: AppBarTheme(
      backgroundColor: bar,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
      foregroundColor: text,
      centerTitle: false,
      titleTextStyle: TextStyle(
          fontFamily: 'IBMPlexSansArabic',
          fontSize: 17,
          fontWeight: FontWeight.w600,
          color: text),
      systemOverlayStyle:
          dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark,
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: bar,
      surfaceTintColor: Colors.transparent,
      indicatorColor: Colors.transparent,
      elevation: 0,
      height: 62,
      labelTextStyle: WidgetStateProperty.resolveWith((s) => TextStyle(
          fontFamily: 'IBMPlexSansArabic',
          fontSize: 11,
          fontWeight: FontWeight.w600,
          color: s.contains(WidgetState.selected) ? accent : sub)),
      iconTheme: WidgetStateProperty.resolveWith((s) => IconThemeData(
          size: 26, color: s.contains(WidgetState.selected) ? accent : sub)),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: dark ? const Color(0xFF202C33) : const Color(0xFFF0F2F5),
      border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
    ),
    dividerTheme: DividerThemeData(
        color: dark ? const Color(0x33FFFFFF) : const Color(0x1F000000),
        thickness: .5,
        space: .5),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: dark ? const Color(0xFF1F2C34) : Colors.white,
      surfaceTintColor: Colors.transparent,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(18))),
    ),
    snackBarTheme: const SnackBarThemeData(behavior: SnackBarBehavior.floating),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: accent,
        foregroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
    ),
    chipTheme: ChipThemeData(
      shape: const StadiumBorder(),
      side: BorderSide.none,
      backgroundColor: dark ? const Color(0xFF202C33) : const Color(0xFFF0F2F5),
      selectedColor: accent.withValues(alpha: .22),
    ),
  );
}

class KayfyApp extends StatelessWidget {
  const KayfyApp({super.key});
  @override
  Widget build(BuildContext context) {
    final p = KayfyPreferences.instance;
    return AnimatedBuilder(
      animation: p,
      builder: (context, _) {
        return MaterialApp(
          title: 'Kayfy',
          debugShowCheckedModeBanner: false,
          locale: p.locale,
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          supportedLocales: const [Locale('ar'), Locale('en')],
          themeMode: p.themeMode,
          theme: _theme(p.seedColor, false),
          darkTheme: _theme(p.seedColor, true),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(p.textScale)),
            child: Directionality(
              textDirection: p.isArabic ? TextDirection.rtl : TextDirection.ltr,
              child: child ?? const SizedBox.shrink(),
            ),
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
