import 'dart:async';
import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter/foundation.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:flutter_facebook_auth/flutter_facebook_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import '../../../shared/services/firebase_service.dart';
import '../../../shared/services/storage_service.dart';
import '../services/auth_login_config.dart';
import '../services/provider_sign_in_feedback.dart';

abstract class AuthEvent {}
class AuthCheckRequested extends AuthEvent {}
class SignInRequested extends AuthEvent {final String email;final String password;SignInRequested(this.email,this.password);}
class SignUpRequested extends AuthEvent {final String email;final String password;final Map<String,dynamic> userData;SignUpRequested(this.email,this.password,this.userData);}
class PhoneAuthRequested extends AuthEvent {final String phoneNumber;PhoneAuthRequested(this.phoneNumber);}
class PhoneCodeSubmitted extends AuthEvent {final String verificationId;final String smsCode;PhoneCodeSubmitted(this.verificationId,this.smsCode);}
class WhatsAppAuthRequested extends AuthEvent {final String phoneNumber;WhatsAppAuthRequested(this.phoneNumber);}
class WhatsAppCodeSubmitted extends AuthEvent {final String phoneNumber;final String code;WhatsAppCodeSubmitted(this.phoneNumber,this.code);}
class GoogleSignInRequested extends AuthEvent {}
class AppleSignInRequested extends AuthEvent {}
class FacebookSignInRequested extends AuthEvent {}
class GuestSignInRequested extends AuthEvent {}
class SignOutRequested extends AuthEvent {}
class _PhoneVerificationCompleted extends AuthEvent {final PhoneAuthCredential credential;final String phoneNumber;_PhoneVerificationCompleted(this.credential,this.phoneNumber);}
class _PhoneVerificationFailed extends AuthEvent {final FirebaseAuthException error;_PhoneVerificationFailed(this.error);}
class _PhoneCodeDispatched extends AuthEvent {final String verificationId;_PhoneCodeDispatched(this.verificationId);}

abstract class AuthState {}
class AuthInitial extends AuthState {}
class AuthLoading extends AuthState {}
class Authenticated extends AuthState {final User user;final Map<String,dynamic>? userData;Authenticated(this.user,this.userData);}
class PhoneCodeSent extends AuthState {final String verificationId;final bool isWhatsApp;PhoneCodeSent(this.verificationId,{this.isWhatsApp=false});}
class EmailVerificationRequired extends AuthState {final User user;EmailVerificationRequired(this.user);}
class AccountRestricted extends AuthState {
 final User user; final String status; final Map<String,dynamic> data;
 AccountRestricted(this.user,this.status,this.data);
}
class Unauthenticated extends AuthState {}
class AuthError extends AuthState {final String message;AuthError(this.message);}

class AuthBloc extends Bloc<AuthEvent,AuthState>{
 static final String _workerBaseUrl = 'https://' + ['shadow-live', 'moamengamy19966', 'workers', 'dev'].join('.');
 final FirebaseService _firebaseService;final StorageService _storageService;ConfirmationResult? _webConfirmationResult;
 AuthBloc(this._firebaseService,this._storageService):super(AuthInitial()){
  on<AuthCheckRequested>(_onAuthCheckRequested);on<SignInRequested>(_onSignInRequested);on<SignUpRequested>(_onSignUpRequested);on<PhoneAuthRequested>(_onPhoneAuthRequested);on<PhoneCodeSubmitted>(_onPhoneCodeSubmitted);on<WhatsAppAuthRequested>(_onWhatsAppAuthRequested);on<WhatsAppCodeSubmitted>(_onWhatsAppCodeSubmitted);on<GoogleSignInRequested>(_onGoogleSignInRequested);on<AppleSignInRequested>(_onAppleSignInRequested);on<FacebookSignInRequested>(_onFacebookSignInRequested);on<GuestSignInRequested>(_onGuestSignInRequested);on<SignOutRequested>(_onSignOutRequested);on<_PhoneVerificationCompleted>(_onPhoneVerificationCompleted);on<_PhoneVerificationFailed>(_onPhoneVerificationFailed);on<_PhoneCodeDispatched>(_onPhoneCodeDispatched);
 }
 bool _needsEmailVerification(User user)=>!user.isAnonymous&&user.providerData.any((p)=>p.providerId=='password')&&!user.emailVerified;
 Future<bool> _providerEnabled(String provider,Emitter<AuthState> emit)async{
  final enabled=await AuthLoginConfigService.providerEnabled(provider);
  if(enabled)return true;
  emit(AuthError('طريقة تسجيل الدخول هذه معطلة حالياً من إدارة MEMO LIVE.'));
  return false;
 }
 Future<void> _sendVerification(User user)async{if(_needsEmailVerification(user)){await FirebaseAuth.instance.setLanguageCode('ar');await user.sendEmailVerification();}}

 Map<String,dynamic> _safeProfileSeed(Map<String,dynamic> source){
  const allowed={'displayName','username','bio','gender','birthDate','country','location','profileImage','avatarUrl','coverImage','interests','email','phone'};
  return Map.fromEntries(source.entries.where((e)=>allowed.contains(e.key)));
 }

   Future<Map<String, dynamic>> _profile(User user, [Map<String, dynamic> seed = const {}]) async {
    final safeSeed = _safeProfileSeed(seed);
    var data = await _firebaseService.getUserProfile(user.uid);
    if (data == null) {
      await _firebaseService.createUserProfile(user.uid, {
        ...safeSeed,
        'uid': user.uid,
        'email': user.email ?? safeSeed['email'] ?? '',
        'phone': user.phoneNumber ?? safeSeed['phone'] ?? '',
      });
      data = await _firebaseService.getUserProfile(user.uid) ?? {};
    } else if (data['setupStep'] == null || data['setupComplete'] == null) {
      final patch = <String, dynamic>{};
      if (data['setupStep'] == null) patch['setupStep'] = 'profile';
      if (data['setupComplete'] == null) patch['setupComplete'] = false;
      unawaited(_firebaseService.updateUserProfile(user.uid, patch));
      data = {...data, ...patch};
    }
    unawaited(_firebaseService.touchLastLogin(user.uid));
    data = {...data, 'isOnline': true};
    unawaited(_storageService.saveUser(data));
    return data;
  }

  Future<void> _ensureVerifiedEmailToken(User user) async {
    final passwordUser = user.providerData.any((p) => p.providerId == 'password');
    if (!passwordUser) return;
    if (user.emailVerified) return;
    for (var attempt = 0; attempt < 4; attempt++) {
      await user.reload();
      final current = FirebaseAuth.instance.currentUser ?? user;
      if (!current.emailVerified) {
        throw FirebaseAuthException(code: 'email-not-verified');
      }
      final token = await current.getIdTokenResult(true);
      if (token.claims?['email_verified'] == true) return;
      if (attempt < 3) {
        await Future<void>.delayed(Duration(milliseconds: 600 * (attempt + 1)));
      }
    }
    throw FirebaseAuthException(
      code: 'email-verification-sync-pending',
      message: 'Email verification is still syncing. Please try again.',
    );
  }

    Future<void> _emitUser(User user, Emitter<AuthState> emit, {Map<String, dynamic> seed = const {}}) async {
    await _ensureVerifiedEmailToken(user);
    final current = FirebaseAuth.instance.currentUser ?? user;

        final cachedUser = await _storageService.getUser();
    if (cachedUser != null &&
        cachedUser['uid'] == current.uid &&
        (cachedUser['accountStatus'] ?? 'active') == 'active') {
      emit(Authenticated(current, cachedUser));
      unawaited(_syncUserInBackground(current, seed));
      return;
    }

    if (!current.isAnonymous) {
      final snap = await FirebaseFirestore.instance.collection('users').doc(current.uid).get();
      final raw = snap.data() ?? <String, dynamic>{};
      final status = (raw['accountStatus'] ?? 'active').toString();
      if (status != 'active') {
        await _storageService.removeUser();
        await _storageService.removeToken();
        emit(AccountRestricted(current, status, raw));
        return;
      }
    }
    final data = await _profile(current, seed);
    emit(Authenticated(current, data));
  }

  Future<void> _syncUserInBackground(User current, Map<String, dynamic> seed) async {
    try {
      if (!current.isAnonymous) {
        final snap = await FirebaseFirestore.instance.collection('users').doc(current.uid).get();
        final raw = snap.data() ?? <String, dynamic>{};
        final status = (raw['accountStatus'] ?? 'active').toString();
        if (status != 'active') {
          await _storageService.removeUser();
          await _storageService.removeToken();
          add(AuthCheckRequested());
          return;
        }
      }
      await _profile(current, seed);
    } catch (_) {}
  }
 Future<void> _onAuthCheckRequested(AuthCheckRequested event,Emitter<AuthState> emit)async{emit(AuthLoading());try{final user=FirebaseAuth.instance.currentUser;if(user==null){emit(Unauthenticated());return;}if(user.isAnonymous){emit(Authenticated(user,{'uid':user.uid,'username':'ضيف','role':'guest','isGuest':true,'coins':0,'diamonds':0}));return;}await user.reload();final current=FirebaseAuth.instance.currentUser??user;if(_needsEmailVerification(current)){emit(EmailVerificationRequired(current));return;}await _emitUser(current,emit);}catch(e){emit(AuthError(e.toString()));}}

 Future<UserCredential> _providerCredential(AuthProvider provider)async{return kIsWeb?FirebaseAuth.instance.signInWithPopup(provider):FirebaseAuth.instance.signInWithProvider(provider);}
 Future<void> _onAppleSignInRequested(AppleSignInRequested event,Emitter<AuthState> emit)async{emit(AuthLoading());try{if(!await _providerEnabled('apple',emit))return;final p=OAuthProvider('apple.com')..addScope('email')..addScope('name');final c=await _providerCredential(p);final u=c.user;if(u==null){emit(Unauthenticated());return;}await _emitUser(u,emit);}on FirebaseAuthException catch(e){if(e.code=='popup-closed-by-user'||e.code=='cancelled-popup-request'){emit(Unauthenticated());}else{emit(AuthError(providerSignInErrorMessage('Apple', e)));}}catch(e){emit(AuthError(e.toString()));}}
  Future<void> _onGoogleSignInRequested(GoogleSignInRequested event, Emitter<AuthState> emit) async {
  emit(AuthLoading());
  try {
   if (!await _providerEnabled('google', emit)) return;
   if (kIsWeb) {
    final p = GoogleAuthProvider()..setCustomParameters({'prompt': 'select_account'});
    final c = await FirebaseAuth.instance.signInWithPopup(p);
    final u = c.user;
    if (u == null) { emit(Unauthenticated()); return; }
    await _emitUser(u, emit);
    return;
   }
   final googleUser = await GoogleSignIn().signIn();
   if (googleUser == null) {
    emit(Unauthenticated());
    return;
   }
   final googleAuth = await googleUser.authentication;
   final cred = GoogleAuthProvider.credential(
    accessToken: googleAuth.accessToken,
    idToken: googleAuth.idToken,
   );
   final c = await FirebaseAuth.instance.signInWithCredential(cred);
   final u = c.user;
   if (u == null) { emit(Unauthenticated()); return; }
   await _emitUser(u, emit);
  } on FirebaseAuthException catch (e) {
   if (e.code == 'popup-closed-by-user' || e.code == 'cancelled-popup-request') {
    emit(Unauthenticated());
   } else {
    emit(AuthError(providerSignInErrorMessage('Google', e)));
   }
  } catch (e) {
   emit(AuthError(e.toString()));
  }
 }

 Future<void> _onFacebookSignInRequested(FacebookSignInRequested event, Emitter<AuthState> emit) async {
  emit(AuthLoading());
  try {
   if (!await _providerEnabled('facebook', emit)) return;
   if (kIsWeb) {
    final p = FacebookAuthProvider()..addScope('email');
    final c = await FirebaseAuth.instance.signInWithPopup(p);
    final u = c.user;
    if (u == null) { emit(Unauthenticated()); return; }
    await _emitUser(u, emit);
    return;
   }
   final result = await FacebookAuth.instance.login(permissions: ['email', 'public_profile']);
   if (result.status == LoginStatus.cancelled) {
    emit(Unauthenticated());
    return;
   }
   if (result.status != LoginStatus.success || result.accessToken == null) {
    emit(AuthError(result.message ?? 'تعذر تسجيل الدخول عبر فيسبوك'));
    return;
   }
   final cred = FacebookAuthProvider.credential(result.accessToken!.tokenString);
   final c = await FirebaseAuth.instance.signInWithCredential(cred);
   final u = c.user;
   if (u == null) { emit(Unauthenticated()); return; }
   await _emitUser(u, emit);
  } on FirebaseAuthException catch (e) {
   if (e.code == 'popup-closed-by-user' || e.code == 'cancelled-popup-request') {
    emit(Unauthenticated());
   } else {
    emit(AuthError(providerSignInErrorMessage('Facebook', e)));
   }
  } catch (e) {
   emit(AuthError(e.toString()));
  }
 }
 Future<void> _onSignInRequested(SignInRequested event,Emitter<AuthState> emit)async{emit(AuthLoading());try{if(!await _providerEnabled('email',emit))return;final c=await _firebaseService.signInWithEmail(event.email,event.password);final u=c.user;if(u==null){emit(Unauthenticated());return;}await u.reload();final current=FirebaseAuth.instance.currentUser??u;if(_needsEmailVerification(current)){emit(EmailVerificationRequired(current));return;}await _emitUser(current,emit,seed:{'email':event.email});}catch(e){emit(AuthError(e.toString()));}}
 Future<void> _onSignUpRequested(SignUpRequested event,Emitter<AuthState> emit)async{emit(AuthLoading());try{if(!await _providerEnabled('email',emit))return;final c=await _firebaseService.signUpWithEmail(event.email,event.password);final u=c.user;if(u==null){emit(Unauthenticated());return;}try{await _sendVerification(u);}catch(_){}emit(EmailVerificationRequired(u));}catch(e){emit(AuthError(e.toString()));}}

 Future<void> _onWhatsAppAuthRequested(WhatsAppAuthRequested event,Emitter<AuthState> emit)async{
  emit(AuthLoading());
  try{
   final res=await http.post(
    Uri.parse('$_workerBaseUrl/api/auth/whatsapp/send'),
    headers:{'Content-Type':'application/json'},
    body:jsonEncode({'phoneNumber':event.phoneNumber}),
   ).timeout(const Duration(seconds:20));
   final body=jsonDecode(res.body) as Map<String,dynamic>;
   if(res.statusCode>=200&&res.statusCode<300&&body['ok']==true){
    emit(PhoneCodeSent(event.phoneNumber,isWhatsApp:true));
   }else{
    emit(AuthError((body['message']??'تعذر إرسال رمز واتساب').toString()));
   }
  }catch(e){
   emit(AuthError('خطأ في الاتصال بخادم واتساب: $e'));
  }
 }

 Future<void> _onWhatsAppCodeSubmitted(WhatsAppCodeSubmitted event,Emitter<AuthState> emit)async{
  emit(AuthLoading());
  try{
   final res=await http.post(
    Uri.parse('$_workerBaseUrl/api/auth/whatsapp/verify'),
    headers:{'Content-Type':'application/json'},
    body:jsonEncode({'phoneNumber':event.phoneNumber,'code':event.code}),
   ).timeout(const Duration(seconds:20));
   final body=jsonDecode(res.body) as Map<String,dynamic>;
   if(res.statusCode>=200&&res.statusCode<300&&body['ok']==true&&body['customToken']!=null){
    final cred=await FirebaseAuth.instance.signInWithCustomToken(body['customToken'].toString());
    final u=cred.user;
    if(u==null){emit(Unauthenticated());return;}
    await _emitUser(u,emit,seed:{'phone':event.phoneNumber});
   }else{
    emit(AuthError((body['message']??'رمز التحقق غير صحيح').toString()));
   }
  }catch(e){
   emit(AuthError('فشل التحقق من رمز واتساب: $e'));
  }
 }

 Future<void> _onPhoneAuthRequested(PhoneAuthRequested event,Emitter<AuthState> emit)async{emit(AuthLoading());try{if(!await _providerEnabled('phone',emit))return;if(kIsWeb){_webConfirmationResult=await FirebaseAuth.instance.signInWithPhoneNumber(event.phoneNumber);emit(PhoneCodeSent('web'));return;}await _firebaseService.verifyPhoneNumber(phoneNumber:event.phoneNumber,verificationCompleted:(credential)=>add(_PhoneVerificationCompleted(credential,event.phoneNumber)),verificationFailed:(error)=>add(_PhoneVerificationFailed(error)),codeSent:(id,_)=>add(_PhoneCodeDispatched(id)),codeAutoRetrievalTimeout:(id)=>add(_PhoneCodeDispatched(id)));}catch(e){emit(AuthError(e.toString()));}}
 Future<void> _onPhoneVerificationCompleted(_PhoneVerificationCompleted event,Emitter<AuthState> emit)async{emit(AuthLoading());try{if(!await _providerEnabled('phone',emit))return;final c=await FirebaseAuth.instance.signInWithCredential(event.credential);final u=c.user;if(u==null){emit(Unauthenticated());return;}await _emitUser(u,emit,seed:{'phone':event.phoneNumber});}catch(e){emit(AuthError(e.toString()));}}
 Future<void> _onPhoneVerificationFailed(_PhoneVerificationFailed event,Emitter<AuthState> emit)async{emit(AuthError(event.error.message??event.error.code));}
 Future<void> _onPhoneCodeDispatched(_PhoneCodeDispatched event,Emitter<AuthState> emit)async{if(state is! Authenticated)emit(PhoneCodeSent(event.verificationId));}
 Future<void> _onPhoneCodeSubmitted(PhoneCodeSubmitted event,Emitter<AuthState> emit)async{emit(AuthLoading());try{if(!await _providerEnabled('phone',emit))return;late UserCredential c;if(kIsWeb){final result=_webConfirmationResult;if(result==null){emit(AuthError('انتهت جلسة التحقق، أعد إرسال الرمز'));return;}c=await result.confirm(event.smsCode);}else{c=await _firebaseService.signInWithPhoneCode(verificationId:event.verificationId,smsCode:event.smsCode);}final u=c.user;if(u==null){emit(Unauthenticated());return;}await _emitUser(u,emit);}catch(e){emit(AuthError(e.toString()));}}
 Future<void> _onGuestSignInRequested(GuestSignInRequested event,Emitter<AuthState> emit)async{emit(AuthLoading());try{if(!await _providerEnabled('guest',emit))return;final c=await _firebaseService.signInAnonymously();final u=c.user;if(u==null){emit(AuthError('تعذر إنشاء جلسة الضيف'));return;}emit(Authenticated(u,{'uid':u.uid,'username':'ضيف','role':'guest','coins':0,'diamonds':0,'balance':0,'vipLevel':0,'isOnline':true,'isGuest':true}));}catch(e){emit(AuthError(e.toString()));}}
 Future<void> _onSignOutRequested(SignOutRequested event,Emitter<AuthState> emit)async{emit(AuthLoading());try{final user=FirebaseAuth.instance.currentUser;if(user!=null&&!user.isAnonymous){try{await _firebaseService.updateUserProfile(user.uid,{'isOnline':false}).timeout(const Duration(seconds:8));}catch(_){}}await _firebaseService.signOut();await _storageService.removeUser();await _storageService.removeToken();_webConfirmationResult=null;emit(Unauthenticated());}catch(e){emit(AuthError(e.toString()));}}
}
