import 'package:flutter/material.dart';
import '../app_preferences.dart';
import '../widgets/glass.dart';

class SettingsScreen extends StatelessWidget {
 const SettingsScreen({super.key});
 static const colors=[Color(0xFF073B2E),Color(0xFF2457A6),Color(0xFF6D3FA0),Color(0xFFB34B65),Color(0xFFB36A20),Color(0xFF247D83)];
 @override Widget build(BuildContext context) {
  final p=KayfyPreferences.instance;
  return AnimatedBuilder(animation:p,builder:(context,_)=>GlassScaffold(
   appBar:AppBar(title:Text(KayfyText.settings)),
   body:ListView(padding:const EdgeInsets.all(18),children:[
    Text(KayfyText.language,style:Theme.of(context).textTheme.titleMedium),const SizedBox(height:10),
    SegmentedButton<String>(segments:const [ButtonSegment(value:'ar',label:Text('العربية')),ButtonSegment(value:'en',label:Text('English'))],selected:{p.locale.languageCode},onSelectionChanged:(v)=>p.setLanguage(v.first)),
    const SizedBox(height:28),Text(KayfyText.appearance,style:Theme.of(context).textTheme.titleMedium),const SizedBox(height:10),
    SegmentedButton<ThemeMode>(segments:[ButtonSegment(value:ThemeMode.light,label:Text(KayfyText.light),icon:const Icon(Icons.light_mode_outlined)),ButtonSegment(value:ThemeMode.dark,label:Text(KayfyText.dark),icon:const Icon(Icons.dark_mode_outlined))],selected:{p.themeMode},onSelectionChanged:(v)=>p.setTheme(v.first)),
    const SizedBox(height:28),Text(KayfyText.themeColor,style:Theme.of(context).textTheme.titleMedium),const SizedBox(height:14),
    Wrap(spacing:14,runSpacing:14,children:colors.map((c)=>InkWell(onTap:()=>p.setSeedColor(c),borderRadius:BorderRadius.circular(30),child:CircleAvatar(radius:23,backgroundColor:c,child:p.seedColor.toARGB32()==c.toARGB32()?const Icon(Icons.check,color:Colors.white):null))).toList()),
    const SizedBox(height:28),ListTile(leading:const Icon(Icons.lock_outline),title:Text(KayfyText.account),subtitle:const Text('Kayfy')),
   ])
  ));
 }
}
