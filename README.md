# Learnozi – Intelligent Academic Assistant & Study Companion

Final Year Project (BS Computer Science, KFUEIT, Session 2023–2027)
Group 20 · Muhammad Ahmad (COSC231103071) & Qurban Khan (COSC231103084)
Supervisor: Dr. Mutiullah

Learnozi is a Flutter mobile app that helps school and university students study with AI support, practice quizzes, track weak topics and plan their revision.

## Features
- **Authentication:** Email/password and Google Sign-In (Firebase Auth), email verification, password reset
- **AI Tutor:** Gemini-powered tutor with multi-tier fallback (Gemini → open AI model → offline engine)
- **Document Chat:** Upload PDF/TXT/MD (max 5 MB) and chat with each document separately
- **AI Quiz:** MCQ, Short, Long and Mixed quizzes with quiz-lock and AI grading
- **Adaptive Learning:** Weak-topic detection from quiz accuracy and response time
- **Flashcards, Study Planner and Pomodoro Timer**
- **Analytics, Badges & Streaks** (gamification)
- **History & PDF Export** for quiz reports and notes
- **Admin Panel** (restricted to admin accounts): usage stats and community moderation
- **Daily usage limits** for AI requests and uploads
- **English / Urdu** interface with Light and Dark themes
- **Cloud sync** with Cloud Firestore plus local offline cache

## Tech Stack
Flutter (Dart) · Firebase Auth · Cloud Firestore · Google Gemini API · Syncfusion PDF · SharedPreferences

## Setup
1. Install Flutter (Dart SDK ^3.13).
2. Copy `lib/config/gemini_config.dart.example` to `lib/config/gemini_config.dart` and add your Gemini API key.
3. Add your Firebase config (`lib/firebase_options.dart` and `android/app/google-services.json`).
4. Run:
   ```bash
   flutter pub get
   flutter run
   ```

## Build APK
```bash
flutter build apk --release
```

## Tests
```bash
flutter test
```
