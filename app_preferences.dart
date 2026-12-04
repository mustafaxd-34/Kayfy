import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
class KayfyPreferences extends ChangeNotifier {
  KayfyPreferences._();
  static final instance = KayfyPreferences._();
  Locale _locale = const Locale('ar');
  ThemeMode _themeMode = ThemeMode.light;
  Color _seedColor = const Color(0xFF00A884);
  String _wallpaper = '';
  double _textScale = 1.0;
  bool _banners = true;
  bool _showLastSeen = true;
  Locale get locale => _locale;
  ThemeMode get themeMode => _themeMode;
  Color get seedColor => _seedColor;
  /// '' = none, 'preset:N' = gradient preset, otherwise a local image path.
  String get wallpaper => _wallpaper;
  double get textScale => _textScale;
  bool get banners => _banners;
  bool get showLastSeen => _showLastSeen;
  bool get isArabic => _locale.languageCode == 'ar';
  Future<void> load() async {
    final p = await SharedPreferences.getInstance();
    _locale = Locale(p.getString('language') ?? 'ar');
    _themeMode = p.getString('theme') == 'dark' ? ThemeMode.dark : ThemeMode.light;
    _seedColor = Color(p.getInt('accent') ?? 0xFF00A884);
    _wallpaper = p.getString('wallpaper') ?? '';
    _textScale = p.getDouble('textScale') ?? 1.0;
    _banners = p.getBool('banners') ?? true;
    _showLastSeen = p.getBool('showLastSeen') ?? true;
    notifyListeners();
  }
  Future<void> setLanguage(String v) async { _locale=Locale(v); final p=await SharedPreferences.getInstance(); await p.setString('language',v); notifyListeners(); }
  Future<void> setTheme(ThemeMode v) async { _themeMode=v; final p=await SharedPreferences.getInstance(); await p.setString('theme',v==ThemeMode.dark?'dark':'light'); notifyListeners(); }
  Future<void> setSeedColor(Color v) async { _seedColor=v; final p=await SharedPreferences.getInstance(); await p.setInt('accent',v.toARGB32()); notifyListeners(); }
  Future<void> setWallpaper(String v) async { _wallpaper=v; final p=await SharedPreferences.getInstance(); await p.setString('wallpaper',v); notifyListeners(); }
  Future<void> setTextScale(double v) async { _textScale=v; final p=await SharedPreferences.getInstance(); await p.setDouble('textScale',v); notifyListeners(); }
  Future<void> setBanners(bool v) async { _banners=v; final p=await SharedPreferences.getInstance(); await p.setBool('banners',v); notifyListeners(); }
  Future<void> setShowLastSeen(bool v) async { _showLastSeen=v; final p=await SharedPreferences.getInstance(); await p.setBool('showLastSeen',v); notifyListeners(); }
}
class KayfyText {
 static bool get ar=>KayfyPreferences.instance.isArabic;
 static String get settings=>ar?'الإعدادات':'Settings';
 static String get chats=>ar?'المحادثات':'Chats';
 static String get newChat=>ar?'محادثة جديدة':'New chat';
 static String get search=>ar?'ابحث بالاسم أو اليوزر':'Search name or username';
 static String get noChats=>ar?'لسه مفيش محادثات':'No chats yet';
 static String get startChat=>ar?'ابدأ محادثة':'Start a chat';
 static String get group=>ar?'مجموعة':'Group';
 static String get privateChat=>ar?'محادثة خاصة':'Private chat';
 static String get messageHint=>ar?'اكتب رسالة...':'Type a message...';
 static String get language=>ar?'اللغة':'Language';
 static String get appearance=>ar?'المظهر':'Appearance';
 static String get light=>ar?'فاتح':'Light';
 static String get dark=>ar?'داكن':'Dark';
 static String get themeColor=>ar?'لون التطبيق':'App color';
 static String get account=>ar?'الحساب':'Account';
 static String get logout=>ar?'تسجيل الخروج':'Log out';
}

String tr(String ar, String en) => KayfyText.ar ? ar : en;
