import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';

import 'firebase_options.dart';
import 'screens/admin_panel_screen.dart';
import 'screens/home_screen.dart';
import 'screens/login_screen.dart';
import 'screens/splash_screen.dart';
import 'services/adaptive_service.dart';
import 'services/auth_service.dart';
import 'services/community_service.dart';
import 'services/document_service.dart';
import 'services/flashcard_service.dart';
import 'services/quiz_service.dart';
import 'services/quota_service.dart';
import 'services/storage_service.dart';
import 'services/study_planner_service.dart';
import 'services/theme_service.dart';
import 'services/user_service.dart';
import 'utils/app_theme.dart';

/// Hydrates all stateful services from local cache / Firestore for the active scope.
Future<void> hydrateAppServices({String? fallbackName, String? fallbackEmail}) async {
  await StorageService().init();
  await Future.wait([
    ThemeService().loadFromStorage(),
    UserService().loadFromStorage(
      fallbackName: fallbackName,
      fallbackEmail: fallbackEmail,
    ),
    QuotaService().loadFromStorage(),
    AdaptiveService().loadFromStorage(),
    FlashcardService().loadFromStorage(),
    StudyPlannerService().loadFromStorage(),
    QuizService().loadFromStorage(),
    DocumentService().loadFromStorage(),
    CommunityService().loadFromStorage(),
  ]);
}

void main() async {
  // Ensure Flutter engine bindings are initialized before async Firebase call
  WidgetsFlutterBinding.ensureInitialized();

  // Initialize Firebase with options for multi-platform support (Android + Web)
  try {
    await Firebase.initializeApp(
      options: DefaultFirebaseOptions.currentPlatform,
    );
  } catch (e) {
    debugPrint('Firebase initialization error: $e');
  }

  final currentUser = AuthService().currentUser;
  await hydrateAppServices(
    fallbackName: currentUser?.displayName,
    fallbackEmail: currentUser?.email,
  );

  runApp(const LearnoziApp());
}

class LearnoziApp extends StatelessWidget {
  const LearnoziApp({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([ThemeService(), UserService()]),
      builder: (context, _) {
        final isUrdu = UserService().profile.language == 'Urdu';
        return MaterialApp(
          title: isUrdu ? 'لرنوزی' : 'Learnozi',
          debugShowCheckedModeBanner: false,
          theme: AppTheme.lightTheme,
          darkTheme: AppTheme.darkTheme,
          themeMode: ThemeService().themeMode,
          themeAnimationDuration: const Duration(milliseconds: 550),
          themeAnimationCurve: Curves.easeInOutCubic,
          locale: isUrdu ? const Locale('ur', 'PK') : const Locale('en', 'US'),
          home: const SplashScreen(),
        );
      },
    );
  }
}

class AuthWrapper extends StatelessWidget {
  const AuthWrapper({super.key});

  @override
  Widget build(BuildContext context) {
    final authService = AuthService();

    return ListenableBuilder(
      listenable: authService,
      builder: (context, _) {
        if (authService.isDemoActive) {
          if (UserService().isAdminAccount) {
            return const AdminPanelScreen(isStandaloneDashboard: true);
          }
          return const HomeScreen();
        }

        return StreamBuilder<User?>(
          stream: authService.authStateChanges,
          builder: (context, snapshot) {
            // Keep LoginScreen mounted in the same slot during Google OAuth or profile completion
            // so error SnackBars and form state are never disposed mid-flight.
            if (authService.isCheckingGoogleAuth || authService.isCompletingProfile) {
              return const LoginScreen();
            }

            // If checking authentication state, show loading spinner
            if (snapshot.connectionState == ConnectionState.waiting) {
              return const Scaffold(
                body: Center(
                  child: CircularProgressIndicator(),
                ),
              );
            }

            // If user is logged in, route Admin to AdminPanelScreen and Student to HomeScreen
            if (snapshot.hasData && snapshot.data != null) {
              authService.ensureUserHydrated(snapshot.data!);
              if (UserService().isAdminAccount) {
                return const AdminPanelScreen(isStandaloneDashboard: true);
              }
              return const HomeScreen();
            }

            // Otherwise show LoginScreen
            return const LoginScreen();
          },
        );
      },
    );
  }
}
