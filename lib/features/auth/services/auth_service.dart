import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'package:geo_tag_camera/core/constants/app_constants.dart';
import 'package:geo_tag_camera/core/constants/staff_directory.dart';
import 'package:geo_tag_camera/features/auth/models/user_model.dart';

/// Thrown for any login / OTP problem, with a message safe to show users.
class AuthFailure implements Exception {
  final String message;
  const AuthFailure(this.message);
  @override
  String toString() => message;
}

/// Authentication Service
///
/// Citizens log in with mobile number + OTP:
///   1. [sendOtp]   — sends a 6-digit code by SMS
///   2. [verifyOtp] — checks the code; returns true when the number is
///                    already registered (user is now logged in), false when
///                    it is a new number that must finish [completeRegistration].
///
/// With Firebase configured, this uses Firebase Phone Auth and stores profiles
/// in Firestore at `users/{uid}`. Without it (placeholder API key), it runs in
/// demo mode: the OTP is always [demoOtp] and profiles are kept on the device.
class AuthService extends ChangeNotifier {
  static const String demoOtp = '123456';

  UserModel? _currentUser;
  bool _isLoading = false;

  // Pending phone verification state
  String? _pendingPhone; // 10 digits
  String? _verificationId;
  int? _resendToken;
  String? _pendingUid; // set after OTP verified for a new (unregistered) user

  UserModel? get currentUser => _currentUser;
  bool get isLoading => _isLoading;
  bool get isAuthenticated => _currentUser != null;
  String get currentRole => _currentUser?.role ?? UserRole.citizen;
  String? get pendingPhone => _pendingPhone;

  /// True when a real Firebase project is configured and initialised.
  bool get firebaseEnabled {
    try {
      if (Firebase.apps.isEmpty) return false;
      return !Firebase.app().options.apiKey.startsWith('YOUR_');
    } catch (_) {
      return false;
    }
  }

  // ── Session restore ───────────────────────────────────────────────────────

  /// Restore a previous login (called from the splash screen).
  Future<void> restoreSession() async {
    try {
      if (firebaseEnabled) {
        final fbUser = FirebaseAuth.instance.currentUser;
        if (fbUser != null) {
          final profile = await _fetchProfile(fbUser.uid);
          if (profile != null) _currentUser = profile;
        }
      } else {
        final session = await _readJson('session.json');
        if (session is Map<String, dynamic> && session['uid'] != null) {
          _currentUser = UserModel.fromMap(session, session['uid'] as String);
        }
      }
    } catch (e) {
      debugPrint('AuthService.restoreSession: $e');
    }
    notifyListeners();
  }

  // ── OTP login ─────────────────────────────────────────────────────────────

  /// Send an OTP to a 10-digit Indian mobile number.
  /// Returns true if the phone was verified instantly (Android auto-retrieval),
  /// in which case call [finishAutoVerification] instead of asking for the code.
  Future<bool> sendOtp(String phone10, {bool resend = false}) async {
    final digits = phone10.replaceAll(RegExp(r'\D'), '');
    if (digits.length != 10) {
      throw const AuthFailure('Enter a valid 10-digit mobile number.');
    }
    _pendingPhone = digits;
    _pendingUid = null;
    _setLoading(true);

    try {
      if (!firebaseEnabled) {
        await Future.delayed(const Duration(milliseconds: 600));
        return false;
      }

      final completer = Completer<bool>();
      await FirebaseAuth.instance.verifyPhoneNumber(
        phoneNumber: '+91$digits',
        timeout: const Duration(seconds: 60),
        forceResendingToken: resend ? _resendToken : null,
        verificationCompleted: (credential) async {
          // Android read the SMS automatically.
          try {
            await FirebaseAuth.instance.signInWithCredential(credential);
            if (!completer.isCompleted) completer.complete(true);
          } catch (e) {
            if (!completer.isCompleted) completer.completeError(_friendly(e));
          }
        },
        verificationFailed: (e) {
          if (!completer.isCompleted) completer.completeError(_friendly(e));
        },
        codeSent: (verificationId, resendToken) {
          _verificationId = verificationId;
          _resendToken = resendToken;
          if (!completer.isCompleted) completer.complete(false);
        },
        codeAutoRetrievalTimeout: (verificationId) {
          _verificationId = verificationId;
        },
      );
      return await completer.future;
    } finally {
      _setLoading(false);
    }
  }

  /// Check the 6-digit code. Returns true if the user is registered and now
  /// logged in, false if this is a new number that needs registration.
  Future<bool> verifyOtp(String code) async {
    final phone = _pendingPhone;
    if (phone == null) throw const AuthFailure('Please request an OTP first.');
    if (code.trim().length != 6) throw const AuthFailure('Enter the 6-digit OTP.');
    _setLoading(true);

    try {
      if (!firebaseEnabled) {
        await Future.delayed(const Duration(milliseconds: 500));
        if (code.trim() != demoOtp) {
          throw const AuthFailure('Incorrect OTP. Please try again.');
        }
        return await _afterPhoneVerified('phone_$phone');
      }

      if (_verificationId == null) {
        throw const AuthFailure('OTP expired. Please request a new one.');
      }
      final credential = PhoneAuthProvider.credential(
        verificationId: _verificationId!,
        smsCode: code.trim(),
      );
      final result = await FirebaseAuth.instance.signInWithCredential(credential);
      return await _afterPhoneVerified(result.user!.uid);
    } on AuthFailure {
      rethrow;
    } catch (e) {
      throw _friendly(e);
    } finally {
      _setLoading(false);
    }
  }

  /// Use after [sendOtp] returned true (SMS auto-verified on Android).
  Future<bool> finishAutoVerification() async {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) throw const AuthFailure('Verification failed. Try again.');
    return _afterPhoneVerified(uid);
  }

  Future<bool> _afterPhoneVerified(String uid) async {
    final existing = await _fetchProfile(uid);
    if (existing != null) {
      await _setSession(existing);
      return true;
    }
    _pendingUid = uid;
    return false;
  }

  /// Save a new citizen's profile after their phone number was verified.
  Future<UserModel> completeRegistration({
    required String name,
    String? email,
    String? address,
  }) async {
    final uid = _pendingUid;
    final phone = _pendingPhone;
    if (uid == null || phone == null) {
      throw const AuthFailure('Session expired. Please verify your number again.');
    }
    _setLoading(true);
    try {
      final user = UserModel(
        uid: uid,
        name: name.trim(),
        email: (email ?? '').trim(),
        phone: '+91$phone',
        address: (address ?? '').trim().isEmpty ? null : address!.trim(),
        role: UserRole.citizen,
        createdAt: DateTime.now(),
      );

      if (firebaseEnabled) {
        await FirebaseFirestore.instance.collection('users').doc(uid).set(user.toMap());
      } else {
        final users = await _readUsers();
        users[uid] = user.toMap();
        await _writeJson('users.json', users);
      }

      _pendingUid = null;
      await _setSession(user);
      return user;
    } catch (e) {
      if (e is AuthFailure) rethrow;
      throw AuthFailure('Could not save your details: $e');
    } finally {
      _setLoading(false);
    }
  }

  // ── Staff logins (demo accounts) ──────────────────────────────────────────

  /// Municipal admin demo login.
  void devSwitchRole(String role) {
    _currentUser = UserModel(
      uid: 'dev_${role}_123',
      name: 'Demo ${role.toUpperCase()}',
      email: '$role@municipal.gov.in',
      role: role,
      createdAt: DateTime.now(),
    );
    notifyListeners();
  }

  /// Log in as one of the department in-charges (field worker role).
  /// The uid equals the staff ID so the worker sees exactly the tasks
  /// the admin assigned to that ID.
  void loginAsStaff(StaffMember staff) {
    _currentUser = UserModel(
      uid: staff.id,
      name: staff.name,
      email: '${staff.id.toLowerCase()}@pcmc.gov.in',
      phone: staff.phone,
      role: UserRole.worker,
      createdAt: DateTime.now(),
    );
    notifyListeners();
  }

  /// Sign out current user
  Future<void> logout() async {
    final wasCitizen = _currentUser?.role == UserRole.citizen;
    _currentUser = null;
    _pendingPhone = null;
    _pendingUid = null;
    _verificationId = null;
    if (wasCitizen) {
      try {
        if (firebaseEnabled) await FirebaseAuth.instance.signOut();
        await _deleteFile('session.json');
      } catch (e) {
        debugPrint('AuthService.logout: $e');
      }
    }
    notifyListeners();
  }

  // ── Helpers ───────────────────────────────────────────────────────────────

  Future<UserModel?> _fetchProfile(String uid) async {
    if (firebaseEnabled) {
      final doc = await FirebaseFirestore.instance.collection('users').doc(uid).get();
      if (!doc.exists || doc.data() == null) return null;
      return UserModel.fromMap(doc.data()!, doc.id);
    }
    final users = await _readUsers();
    final map = users[uid];
    if (map is Map<String, dynamic>) return UserModel.fromMap(map, uid);
    return null;
  }

  Future<void> _setSession(UserModel user) async {
    _currentUser = user;
    if (!firebaseEnabled) {
      // Firebase keeps its own session; demo mode stores it on the device.
      await _writeJson('session.json', user.toMap());
    }
    notifyListeners();
  }

  Future<Map<String, dynamic>> _readUsers() async {
    final data = await _readJson('users.json');
    return data is Map<String, dynamic> ? data : <String, dynamic>{};
  }

  Future<File> _file(String name) async {
    final dir = await getApplicationDocumentsDirectory();
    return File(p.join(dir.path, 'auth', name));
  }

  Future<Object?> _readJson(String name) async {
    try {
      final f = await _file(name);
      if (!await f.exists()) return null;
      return jsonDecode(await f.readAsString());
    } catch (e) {
      debugPrint('AuthService._readJson($name): $e');
      return null;
    }
  }

  Future<void> _writeJson(String name, Object data) async {
    final f = await _file(name);
    await f.parent.create(recursive: true);
    await f.writeAsString(jsonEncode(data));
  }

  Future<void> _deleteFile(String name) async {
    final f = await _file(name);
    if (await f.exists()) await f.delete();
  }

  AuthFailure _friendly(Object e) {
    if (e is AuthFailure) return e;
    if (e is FirebaseAuthException) {
      switch (e.code) {
        case 'invalid-verification-code':
          return const AuthFailure('Incorrect OTP. Please try again.');
        case 'session-expired':
        case 'code-expired':
          return const AuthFailure('OTP expired. Please request a new one.');
        case 'invalid-phone-number':
          return const AuthFailure('That mobile number is not valid.');
        case 'too-many-requests':
          return const AuthFailure('Too many attempts. Please try again later.');
        case 'network-request-failed':
          return const AuthFailure('No internet connection.');
        case 'app-not-authorized':
        case 'invalid-app-credential':
        case 'missing-client-identifier':
          return const AuthFailure(
              'This app is not yet authorised for phone login in Firebase (add the SHA-1 key).');
        default:
          return AuthFailure(e.message ?? 'Login failed (${e.code}).');
      }
    }
    if (e is FirebaseException) {
      return AuthFailure(e.message ?? 'Server error (${e.code}).');
    }
    return AuthFailure('Something went wrong: $e');
  }

  void _setLoading(bool value) {
    _isLoading = value;
    notifyListeners();
  }
}
