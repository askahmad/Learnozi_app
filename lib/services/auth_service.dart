import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/user_profile.dart';
import 'adaptive_service.dart';
import 'document_service.dart';
import 'flashcard_service.dart';
import 'quiz_service.dart';
import 'quota_service.dart';
import 'storage_service.dart';
import 'study_planner_service.dart';
import 'user_service.dart';

class AuthService extends ChangeNotifier {
  static final AuthService _instance = AuthService._internal();
  factory AuthService() => _instance;
  AuthService._internal();

  FirebaseAuth? _customAuth;
  FirebaseAuth get _auth => _customAuth ?? FirebaseAuth.instance;

  GoogleSignIn? _customGoogleSignIn;
  GoogleSignIn get _googleSignIn => _customGoogleSignIn ?? GoogleSignIn();

  bool _isDemoActive = false;
  bool get isDemoActive => _isDemoActive;

  bool _isCheckingGoogleAuth = false;
  bool get isCheckingGoogleAuth => _isCheckingGoogleAuth;

  bool _isCompletingProfile = false;
  bool get isCompletingProfile => _isCompletingProfile;

  String? _hydratedUid;
  Stream<User?>? _authStateStream;

  // Current User stream to listen to login/logout state changes (cached so StreamBuilder stays subscribed)
  Stream<User?> get authStateChanges {
    try {
      return _authStateStream ??= _auth.authStateChanges();
    } catch (_) {
      return const Stream.empty();
    }
  }

  // Get current logged-in user
  User? get currentUser {
    try {
      return _auth.currentUser;
    } catch (_) {
      return null;
    }
  }

  static const String _registeredEmailsKey = 'registered_emails';

  Future<void> _markEmailRegistered(String? email) async {
    final normalized = email?.trim().toLowerCase() ?? '';
    if (normalized.isEmpty) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final list = prefs.getStringList(_registeredEmailsKey) ?? <String>[];
      if (!list.contains(normalized)) {
        list.add(normalized);
        await prefs.setStringList(_registeredEmailsKey, list);
      }
    } catch (_) {}
    try {
      final prof = UserService().profile;
      await FirebaseFirestore.instance
          .collection(_registeredEmailsKey)
          .doc(normalized)
          .set({
        'email': normalized,
        if (prof.name.isNotEmpty && prof.email.trim().toLowerCase() == normalized)
          'name': prof.name,
        if (prof.email.trim().toLowerCase() == normalized)
          'education': prof.academicLevelString,
        'registeredAt': DateTime.now().toIso8601String(),
      }, SetOptions(merge: true)).timeout(const Duration(seconds: 3));
    } catch (_) {}
  }

  Future<bool> _isEmailRegistered(String? email) async {
    final normalized = email?.trim().toLowerCase() ?? '';
    if (normalized.isEmpty) return false;
    try {
      final prefs = await SharedPreferences.getInstance();
      final list = prefs.getStringList(_registeredEmailsKey) ?? <String>[];
      if (list.contains(normalized)) return true;
    } catch (_) {}
    try {
      final doc = await FirebaseFirestore.instance
          .collection(_registeredEmailsKey)
          .doc(normalized)
          .get()
          .timeout(const Duration(seconds: 4));
      if (doc.exists) return true;
    } catch (_) {}
    return false;
  }

  // 1. User Registration (Sign Up)
  Future<String?> signUp({
    required String name,
    required String email,
    required String password,
  }) async {
    _isCompletingProfile = true;
    StorageService().setDemoMode(false);
    try {
      final UserCredential credential = await _auth
          .createUserWithEmailAndPassword(
            email: email.trim(),
            password: password.trim(),
          )
          .timeout(const Duration(seconds: 12));

      // Save display name & trigger verification email without blocking UI
      final user = credential.user;
      if (user != null) {
        try {
          await user.updateDisplayName(name.trim()).timeout(const Duration(seconds: 4));
        } catch (_) {}
        user.sendEmailVerification().catchError((e) {
          debugPrint('Verification email send error: $e');
        });
      }

      _isDemoActive = false;
      return null; // Success (no error)
    } on FirebaseAuthException catch (e) {
      _isCompletingProfile = false;
      switch (e.code) {
        case 'email-already-in-use':
          return 'This email is already registered. Please sign in instead.';
        case 'invalid-email':
          return 'The email address format is invalid.';
        case 'weak-password':
          return 'The password is too weak. Please use at least 6 characters.';
        case 'network-request-failed':
          return 'Network error: Please check your internet connection.';
        default:
          return e.message ?? 'Registration failed. Please try again.';
      }
    } catch (e) {
      _isCompletingProfile = false;
      if (e.toString().contains('TimeoutException')) {
        return 'Network error: Connection timed out. Please check your internet.';
      }
      return 'An unexpected error occurred during registration.';
    }
  }

  void _resetNonUserServicesToDefaults() {
    QuotaService().resetInMemory();
    AdaptiveService().resetToDefaults();
    FlashcardService().resetToDefaults();
    StudyPlannerService().resetToDefaults();
    QuizService().resetToDefaults();
    DocumentService().resetToDefaults();
  }

  Future<void> _hydrateNonUserServices() async {
    await Future.wait([
      QuotaService().loadFromStorage(),
      AdaptiveService().loadFromStorage(),
      FlashcardService().loadFromStorage(),
      StudyPlannerService().loadFromStorage(),
      QuizService().loadFromStorage(),
      DocumentService().loadFromStorage(),
    ]);
  }

  Future<void> _hydrateAllUserServices(User? user, {String? fallbackName}) async {
    _hydratedUid = user?.uid;
    await Future.wait([
      UserService().loadFromStorage(
        fallbackName: user?.displayName ?? fallbackName,
        fallbackEmail: user?.email,
      ),
      _hydrateNonUserServices(),
    ]);
  }

  /// Ensures UID-scoped services are hydrated if Firebase Auth restored a user after main().
  Future<void> ensureUserHydrated(User user) async {
    if (_hydratedUid == user.uid || _isDemoActive) return;
    _hydratedUid = user.uid;
    StorageService().setDemoMode(false);
    await _hydrateAllUserServices(user);
  }

  // 2. User Login (Sign In)
  static const String defaultAdminEmail = 'admin@learnozi.pk';
  static const String defaultAdminPassword = 'Admin@2026';

  Future<String?> signIn({
    required String email,
    required String password,
  }) async {
    final normalizedEmail = email.trim().toLowerCase();
    final trimmedPassword = password.trim();
    _isCompletingProfile = false;
    StorageService().setDemoMode(false);

    // Official Built-in Admin Account Login
    if (normalizedEmail == defaultAdminEmail) {
      if (trimmedPassword != defaultAdminPassword) {
        return 'Incorrect admin password entered.';
      }
      try {
        await _auth.signInWithEmailAndPassword(
          email: defaultAdminEmail,
          password: defaultAdminPassword,
        );
        _isDemoActive = false;
      } on FirebaseAuthException catch (e) {
        if (e.code == 'user-not-found' || e.code == 'invalid-credential') {
          try {
            final cred = await _auth.createUserWithEmailAndPassword(
              email: defaultAdminEmail,
              password: defaultAdminPassword,
            );
            await cred.user?.updateDisplayName('Learnozi Administrator');
            _isDemoActive = false;
          } catch (_) {
            return 'Unable to sign in to admin account. Please check your internet connection.';
          }
        } else if (e.code == 'network-request-failed') {
          return 'Network error: Please check your internet connection.';
        } else if (e.code == 'too-many-requests') {
          return 'Too many login attempts. Please wait a moment and try again.';
        } else {
          return e.message ?? 'Admin login failed. Please try again.';
        }
      } catch (e) {
        if (e.toString().contains('no-app')) {
          loginAsDemoAdmin();
          return null;
        }
        return 'An unexpected error occurred during admin login.';
      }

      _hydratedUid = _auth.currentUser?.uid;
      _resetNonUserServicesToDefaults();
      UserService().setNewProfile(
        name: 'Learnozi Administrator',
        email: defaultAdminEmail,
        educationType: EducationType.university,
        universityName: 'Learnozi Admin Control Center',
        program: 'System Administrator',
        role: 'admin',
      );
      await QuotaService().loadPlanConfig();
      notifyListeners();
      return null;
    }

    try {
      await _auth.signInWithEmailAndPassword(
        email: email.trim(),
        password: trimmedPassword,
      );
      _isDemoActive = false;
      await _hydrateAllUserServices(_auth.currentUser);
      await _markEmailRegistered(email);
      notifyListeners();
      return null; // Success
    } on FirebaseAuthException catch (e) {
      switch (e.code) {
        case 'user-not-found':
          return 'No registered account found with this email.';
        case 'wrong-password':
          return 'Incorrect password entered.';
        case 'invalid-credential':
          return 'Invalid email or password credentials.';
        case 'invalid-email':
          return 'Invalid email address format.';
        case 'user-disabled':
          return 'This student account has been disabled by administrator.';
        case 'network-request-failed':
          return 'Network error: Please check your internet connection.';
        default:
          return e.message ?? 'Login failed. Please try again.';
      }
    } catch (e) {
      return 'An unexpected error occurred during login.';
    }
  }

  // 3. Quick Student Demo Sign-In (Allows single-click student exploration)
  void loginAsDemoStudent({
    String? name,
    String? email,
    String? phoneNumber,
    EducationType? educationType,
    String? schoolGrade,
    String? schoolCourse,
    String? universityName,
    String? semester,
    String? program,
  }) {
    _isDemoActive = true;
    _isCompletingProfile = false;
    _hydratedUid = null;
    StorageService().setDemoMode(true);
    _resetNonUserServicesToDefaults();
    final finalEduType = educationType ?? EducationType.school;
    UserService().setNewProfile(
      name: name ?? 'Muhammad Ahmad',
      email: email ?? 'ahmad@learnozi.pk',
      phoneNumber: phoneNumber ?? '',
      educationType: finalEduType,
      schoolGrade: finalEduType == EducationType.school
          ? (schoolGrade ?? '11th (FSc Part 1)')
          : '',
      schoolCourse: finalEduType == EducationType.school
          ? (schoolCourse ?? 'Pre-Medical')
          : '',
      universityName: finalEduType == EducationType.university
          ? (universityName ?? 'Khwaja Fareed UEIT (KFUEIT), Rahim Yar Khan')
          : '',
      semester: finalEduType == EducationType.university
          ? (semester ?? '')
          : '',
      program: finalEduType == EducationType.university
          ? (program ?? 'BS Computer Science (BSCS)')
          : '',
      role: 'student',
    );
    _hydrateNonUserServices();
    notifyListeners();
  }

  void loginAsDemoAdmin() {
    _isDemoActive = true;
    _isCompletingProfile = false;
    _hydratedUid = null;
    StorageService().setDemoMode(true);
    _resetNonUserServicesToDefaults();
    UserService().setNewProfile(
      name: 'Dr. Mutiullah (Supervisor / Admin)',
      email: 'admin@learnozi.pk',
      phoneNumber: '+92 300 9657618',
      educationType: EducationType.university,
      universityName: 'Learnozi University Admin Panel',
      program: 'Head of Computer Science',
      role: 'admin',
    );
    QuotaService().loadPlanConfig();
    notifyListeners();
  }

  // 4. Password Reset (Method 1: Email Reset Link)
  Future<String?> sendPasswordResetEmail({required String email}) async {
    try {
      await _auth.sendPasswordResetEmail(email: email.trim());
      return null;
    } on FirebaseAuthException catch (e) {
      switch (e.code) {
        case 'user-not-found':
          return 'No user found with this email address.';
        case 'invalid-email':
          return 'Invalid email address format.';
        default:
          return e.message ?? 'Failed to send password reset email.';
      }
    } catch (e) {
      return 'An unexpected error occurred.';
    }
  }

  // 4b. Resend Email Verification (Method 1: Official Verification Link)
  Future<String?> sendVerificationEmail() async {
    try {
      final user = _auth.currentUser;
      if (user != null) {
        await user.sendEmailVerification();
        return null; // Sent successfully
      }
      return 'No active user found to verify.';
    } on FirebaseAuthException catch (e) {
      return e.message ?? 'Failed to send verification email.';
    } catch (e) {
      return 'An unexpected error occurred sending verification link.';
    }
  }

  bool get isEmailVerified {
    try {
      return _auth.currentUser?.emailVerified ?? true;
    } catch (_) {
      return true;
    }
  }

  // 5. Authentic Sign in / Sign up with Google (Multi-platform: Web + Android/iOS)
  Future<String?> signInWithGoogle({bool isSignUp = false}) async {
    StorageService().setDemoMode(false);
    try {
      UserCredential userCredential;
      String? googleDisplayName;
      String? googleEmail;

      // Platform check: Web uses Firebase Auth popup directly (No native plugin needed)
      if (kIsWeb) {
        _isCheckingGoogleAuth = true;
        notifyListeners();
        final GoogleAuthProvider googleProvider = GoogleAuthProvider();
        googleProvider.addScope('email');
        googleProvider.addScope('profile');
        userCredential = await _auth.signInWithPopup(googleProvider);
      } else if (defaultTargetPlatform == TargetPlatform.windows ||
          defaultTargetPlatform == TargetPlatform.linux) {
        // Desktop Platform Check (Windows / Linux): google_sign_in has no native channel implementation
        return 'Google Sign-In via native account picker is supported on Android, iOS, and Web. On Windows Desktop, please use Email Sign-In or Explore App Demo.';
      } else {
        // Mobile (Android / iOS): Uses native Google Play Services Account Picker
        final GoogleSignInAccount? googleUser = await _googleSignIn.signIn();
        if (googleUser == null) {
          // User closed the Google account picker without selecting an account
          return null;
        }
        googleDisplayName = googleUser.displayName;
        googleEmail = googleUser.email;

        // Obtain OAuth authentication details from Google
        final GoogleSignInAuthentication googleAuth =
            await googleUser.authentication;

        if (googleAuth.idToken == null && googleAuth.accessToken == null) {
          return 'Google Sign-In failed: Missing OAuth token. Please check Firebase SHA-1 configuration in google-services.json.';
        }

        _isCheckingGoogleAuth = true;
        notifyListeners();

        // Create Firebase credential
        final OAuthCredential credential = GoogleAuthProvider.credential(
          accessToken: googleAuth.accessToken,
          idToken: googleAuth.idToken,
        );

        // Authenticate in Firebase
        userCredential = await _auth.signInWithCredential(credential);
      }

      final user = userCredential.user;
      if (user == null) {
        return 'Unable to retrieve user credentials from Google.';
      }

      final bool isNewUser =
          userCredential.additionalUserInfo?.isNewUser ?? false;
      final String effectiveEmail =
          (user.email ?? googleEmail ?? '').trim().toLowerCase();
      final bool alreadyRegistered =
          !isNewUser || await _isEmailRegistered(effectiveEmail);

      if (!isSignUp && !alreadyRegistered) {
        // Login page: reject unregistered users and clean up the auto-created Firebase user
        try {
          await user.delete();
        } catch (_) {}
        try {
          await _googleSignIn.signOut();
        } catch (_) {}
        try {
          await _auth.signOut();
        } catch (_) {}
        return 'No registered account found for this Google email. Please sign up first.';
      }

      if (isSignUp && alreadyRegistered) {
        // Sign-up page: reject already-registered users and reset completing state
        _isCompletingProfile = false;
        if (isNewUser) {
          try {
            await user.delete();
          } catch (_) {}
        }
        try {
          await _googleSignIn.signOut();
        } catch (_) {}
        try {
          await _auth.signOut();
        } catch (_) {}
        return 'This Google account is already registered. Please sign in instead.';
      }

      if (isSignUp && !alreadyRegistered) {
        // Keep user on SignupScreen to collect academic/profile details before entering dashboard
        _isDemoActive = false;
        _isCompletingProfile = true;
        return null;
      }

      // Existing user logging in (either originally Google or originally Email/Password)
      _isDemoActive = false;
      _isCompletingProfile = false;
      await _hydrateAllUserServices(user, fallbackName: googleDisplayName);
      final currentName = UserService().profile.name.trim();
      final emailPrefix = effectiveEmail.split('@').first;
      final shouldFillName = currentName.isEmpty ||
          currentName == 'Student' ||
          currentName.toLowerCase() == emailPrefix.toLowerCase();
      UserService().updateProfile(
        name: shouldFillName ? (user.displayName ?? googleDisplayName ?? 'Student') : null,
        email: user.email ?? googleEmail,
      );
      await _markEmailRegistered(effectiveEmail);
      return null;
    } on FirebaseAuthException catch (e) {
      switch (e.code) {
        case 'popup-closed-by-user':
          return null; // Silent cancel when user closes web popup
        case 'operation-not-allowed':
          return 'Google Sign-In is not enabled in Firebase Console. Enable "Google" under Firebase Console > Authentication > Sign-in method (or explore via Student Demo).';
        case 'account-exists-with-different-credential':
          return 'An account already exists with a different sign-in method.';
        case 'invalid-credential':
          return 'Invalid Google credentials provided.';
        case 'network-request-failed':
          return 'Network error: Please check your internet connection.';
        default:
          final msg = e.message ?? '';
          if (msg.toLowerCase().contains('sign-in provider is disabled') ||
              msg.toLowerCase().contains('operation is not allowed')) {
            return 'Google Sign-In is disabled in Firebase Console. Enable "Google" under Authentication > Sign-in method tab, or use Student Demo.';
          }
          return e.message ?? 'Google authentication failed (${e.code}).';
      }
    } catch (e) {
      final err = e.toString();
      if (err.contains('popup_closed_by_user')) {
        return null;
      }
      if (err.contains('MissingPluginException')) {
        return 'Google Sign-In plugin is not supported on this desktop platform, or needs an app restart. Please use Email Sign-In or Explore App Demo.';
      }
      if (err.contains('network_error') ||
          err.contains('ApiException: 7') ||
          err.contains('network-request-failed')) {
        return 'Network error: Please check your mobile internet / Wi-Fi connection and try again.';
      }
      if (err.contains('ApiException: 10') ||
          err.contains('status code: 10') ||
          err.contains('12500') ||
          err.contains('DEVELOPER_ERROR')) {
        return 'Google Sign-In needs Firebase SHA-1 setup (google-services.json oauth_client is empty). Add SHA-1 in Firebase Console or use Email Sign-In / Demo Mode.';
      }
      if (err.contains('sign_in_canceled') ||
          err.contains('canceled') ||
          err.contains('cancelled')) {
        return 'Google Sign-In was cancelled or blocked by missing Firebase SHA-1 config. Try Email Sign-In or Demo Mode.';
      }
      return 'Google Sign-In error: $e';
    } finally {
      if (_isCheckingGoogleAuth) {
        _isCheckingGoogleAuth = false;
        notifyListeners();
      }
    }
  }

  /// Called after the user finishes filling out their academic profile on SignupScreen.
  Future<void> completeSignUpProfile() async {
    _isDemoActive = false;
    _isCompletingProfile = false;
    StorageService().setDemoMode(false);
    _hydratedUid = _auth.currentUser?.uid;
    _resetNonUserServicesToDefaults();
    notifyListeners();
    await _markEmailRegistered(_auth.currentUser?.email);
  }

  Future<void> completeGoogleSignUpProfile() => completeSignUpProfile();

  /// Called if the user cancels/leaves SignupScreen before completing registration.
  Future<void> cancelGoogleSignUp() async {
    _isCompletingProfile = false;
    try {
      await _auth.currentUser?.delete();
    } catch (_) {}
    try {
      await _googleSignIn.signOut();
    } catch (_) {}
    try {
      await _auth.signOut();
    } catch (_) {}
    notifyListeners();
  }

  // 6. Sign Out
  Future<void> signOut() async {
    _isDemoActive = false;
    _isCheckingGoogleAuth = false;
    _isCompletingProfile = false;
    _hydratedUid = null;
    StorageService().setDemoMode(false);
    try {
      await _googleSignIn.signOut();
    } catch (_) {}
    try {
      await _auth.signOut();
    } catch (e) {
      debugPrint('Sign out error: $e');
    }
    UserService().resetToGuest();
    _resetNonUserServicesToDefaults();
    notifyListeners();
  }
}
