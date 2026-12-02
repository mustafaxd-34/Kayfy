import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
class AuthScreen extends StatefulWidget { const AuthScreen({super.key}); @override State<AuthScreen> createState()=>_AuthScreenState(); }
class _AuthScreenState extends State<AuthScreen>{
 final _formKey=GlobalKey<FormState>(); final _email=TextEditingController(),_phone=TextEditingController(),_password=TextEditingController(),_name=TextEditingController(),_username=TextEditingController(),_otp=TextEditingController();
 bool _register=false,_phoneMode=false,_awaitingOtp=false,_busy=false,_hidePassword=true; String? _message;
 SupabaseClient get _client=>Supabase.instance.client;
 @override void dispose(){_email.dispose();_phone.dispose();_password.dispose();_name.dispose();_username.dispose();_otp.dispose();super.dispose();}
 String _e164(String v){var d=v.replaceAll(RegExp(r'[^0-9]'),'');if(d.startsWith('00'))d=d.substring(2);if(d.startsWith('0'))d='20${d.substring(1)}';if(!d.startsWith('20')&&d.length==11)d='20$d';return '+$d';}
 Future<void> _submit() async{
  if(!_formKey.currentState!.validate())return;setState(()=>_busy=true);
  try{
   if(_phoneMode){
    final phone=_e164(_phone.text);
    if(_awaitingOtp){await _client.auth.verifyOTP(phone:phone,token:_otp.text.trim(),type:OtpType.sms);if(mounted)setState(()=>_awaitingOtp=false);}
    else{await _client.auth.signInWithOtp(phone:phone,shouldCreateUser:true,data:_register?{'display_name':_name.text.trim(),'username':_username.text.trim().toLowerCase()}:null);if(mounted)setState(()=>_awaitingOtp=true);}
   }else if(_register){
    final r=await _client.auth.signUp(email:_email.text.trim(),password:_password.text,data:{'display_name':_name.text.trim(),'username':_username.text.trim().toLowerCase()},emailRedirectTo:'kayfy://login-callback');
    if(mounted)setState(()=>_register=false);
    if(r.session==null&&mounted)setState(()=>_message='تم إنشاء الحساب. افتح رسالة تأكيد البريد الإلكتروني ثم سجّل الدخول.');
   }else{await _client.auth.signInWithPassword(email:_email.text.trim(),password:_password.text);}
  }on AuthException catch(e){if(mounted)setState(()=>_message=e.message);}catch(_){if(mounted)setState(()=>_message='حدث خطأ. تأكد من البيانات والاتصال ثم حاول مرة أخرى.');}
  finally{if(mounted)setState(()=>_busy=false);}
 }
 @override Widget build(BuildContext context){const green=Color(0xFF073B2E);return Scaffold(body:SafeArea(child:Center(child:SingleChildScrollView(padding:const EdgeInsets.all(24),child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:440),child:Form(key:_formKey,child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
 Center(child:SizedBox(width:100,height:100,child:ClipRRect(borderRadius:BorderRadius.circular(25),child:SvgPicture.asset('assets/brand/kayfy_mark.svg')))),
 const SizedBox(height:16),const Text('Kayfy',textAlign:TextAlign.center,style:TextStyle(fontSize:34,fontWeight:FontWeight.w800,color:green)),const SizedBox(height:8),
 Text(_awaitingOtp?'تأكيد رقم الهاتف':(_register?'أنشئ حسابك وابدأ التواصل':'أهلاً بعودتك'),textAlign:TextAlign.center),const SizedBox(height:24),
 if(!_awaitingOtp)...[
 SegmentedButton<bool>(segments:const [ButtonSegment(value:false,label:Text('البريد الإلكتروني'),icon:Icon(Icons.email_outlined)),ButtonSegment(value:true,label:Text('رقم الهاتف'),icon:Icon(Icons.phone_android))],selected:{_phoneMode},onSelectionChanged:(v)=>setState(()=>_phoneMode=v.first)),
 const SizedBox(height:16),
 if(_register)...[
 TextFormField(controller:_name,decoration:const InputDecoration(labelText:'الاسم الظاهر'),validator:(v)=>(v==null||v.trim().length<2)?'اكتب اسمك':null),const SizedBox(height:12),
 TextFormField(controller:_username,decoration:const InputDecoration(labelText:'اسم المستخدم',prefixText:'@'),validator:(v)=>RegExp(r'^[a-zA-Z0-9_]{3,30}$').hasMatch((v??'').trim())?null:'استخدم 3 إلى 30 حرفًا أو رقمًا أو _'),const SizedBox(height:12),
 ],
 if(_phoneMode)TextFormField(controller:_phone,keyboardType:TextInputType.phone,decoration:const InputDecoration(labelText:'رقم الهاتف',hintText:'01xxxxxxxxx'),validator:(v)=>(v==null||v.replaceAll(RegExp(r'\D'),'').length<10)?'اكتب رقم هاتف صحيح':null)
 else...[
 TextFormField(controller:_email,keyboardType:TextInputType.emailAddress,decoration:const InputDecoration(labelText:'البريد الإلكتروني'),validator:(v)=>(v==null||!v.contains('@')||!v.contains('.'))?'اكتب بريدًا صحيحًا':null),const SizedBox(height:12),
 TextFormField(controller:_password,obscureText:_hidePassword,decoration:InputDecoration(labelText:'كلمة المرور',suffixIcon:IconButton(onPressed:()=>setState(()=>_hidePassword=!_hidePassword),icon:Icon(_hidePassword?Icons.visibility:Icons.visibility_off))),validator:(v)=>(v==null||v.length<6)?'كلمة المرور 6 أحرف على الأقل':null),
 ]],
 if(_awaitingOtp)TextFormField(controller:_otp,keyboardType:TextInputType.number,maxLength:6,decoration:const InputDecoration(labelText:'كود التحقق المرسل SMS'),validator:(v)=>(v==null||v.trim().length!=6)?'أدخل كود التحقق المكوّن من 6 أرقام':null),
 if(_message!=null)Padding(padding:const EdgeInsets.only(top:12),child:Text(_message!,textAlign:TextAlign.center,style:const TextStyle(color:green))),
 const SizedBox(height:18),FilledButton(onPressed:_busy?null:_submit,style:FilledButton.styleFrom(backgroundColor:green,padding:const EdgeInsets.symmetric(vertical:16)),child:_busy?const SizedBox(width:20,height:20,child:CircularProgressIndicator(strokeWidth:2,color:Colors.white)):Text(_awaitingOtp?'تأكيد الكود':(_phoneMode?'إرسال كود SMS':(_register?'إنشاء حساب':'تسجيل الدخول')))),
 if(_awaitingOtp)TextButton(onPressed:_busy?null:()=>setState(()=>_awaitingOtp=false),child:const Text('تغيير رقم الهاتف'))
 else TextButton(onPressed:_busy?null:()=>setState(()=>_register=!_register),child:Text(_register?'لديك حساب؟ سجّل الدخول':'ليس لديك حساب؟ أنشئ حسابًا')),
 ]))))));}
}
