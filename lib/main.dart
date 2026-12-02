import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'app_preferences.dart';
import 'config/supabase_config.dart';
import 'screens/auth_screen.dart';
import 'screens/home_screen.dart';
Future<void> main() async {
 WidgetsFlutterBinding.ensureInitialized();
 await KayfyPreferences.instance.load();
 if(SupabaseConfig.isConfigured){await Supabase.initialize(url:SupabaseConfig.url,publishableKey:SupabaseConfig.publishableKey);}
 runApp(const KayfyApp());
}
class KayfyApp extends StatelessWidget{
 const KayfyApp({super.key});
 @override Widget build(BuildContext context){
  final p=KayfyPreferences.instance;
  return AnimatedBuilder(animation:p,builder:(context,_){
   final dark=p.themeMode==ThemeMode.dark;
   final scheme=ColorScheme.fromSeed(seedColor:p.seedColor,brightness:dark?Brightness.dark:Brightness.light);
   return MaterialApp(
    title:'Kayfy',debugShowCheckedModeBanner:false,locale:p.locale,supportedLocales:const [Locale('ar'),Locale('en')],
    themeMode:p.themeMode,
    theme:ThemeData(useMaterial3:true,colorScheme:scheme,scaffoldBackgroundColor:const Color(0xFFF6F8F6),appBarTheme:AppBarTheme(backgroundColor:p.seedColor,foregroundColor:Colors.white),inputDecorationTheme:InputDecorationTheme(filled:true,fillColor:Colors.white,border:OutlineInputBorder(borderRadius:BorderRadius.circular(16),borderSide:BorderSide.none))),
    darkTheme:ThemeData(useMaterial3:true,colorScheme:scheme,scaffoldBackgroundColor:const Color(0xFF101B17),appBarTheme:AppBarTheme(backgroundColor:p.seedColor,foregroundColor:Colors.white),inputDecorationTheme:InputDecorationTheme(filled:true,fillColor:const Color(0xFF1D2A24),border:OutlineInputBorder(borderRadius:BorderRadius.circular(16),borderSide:BorderSide.none))),
    builder:(context,child)=>Directionality(textDirection:p.isArabic?TextDirection.rtl:TextDirection.ltr,child:child??const SizedBox.shrink()),
    home:!SupabaseConfig.isConfigured?const Scaffold(body:Center(child:Padding(padding:EdgeInsets.all(28),child:Text('Supabase configuration is missing.',textAlign:TextAlign.center)))):StreamBuilder<AuthState>(stream:Supabase.instance.client.auth.onAuthStateChange,builder:(context,snapshot)=>Supabase.instance.client.auth.currentSession==null?const AuthScreen():const HomeScreen()),
   );
  });
 }
}
