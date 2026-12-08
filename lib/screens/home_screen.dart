import 'package:flutter/material.dart';

import '../models/user_profile.dart';
import '../services/auth_service.dart';
import '../services/user_service.dart';
import '../services/quota_service.dart';
import '../services/adaptive_service.dart';
import '../services/flashcard_service.dart';
import '../services/study_planner_service.dart';
import '../services/document_service.dart';
import '../services/quiz_service.dart';
import '../services/theme_service.dart';
import '../utils/app_colors.dart';
import 'ai_tutor_screen.dart';
import 'document_chat_screen.dart';
import 'quiz_screen.dart';
import 'flashcards_screen.dart';
import 'study_planner_screen.dart';
import 'pomodoro_timer_screen.dart';
import 'analytics_screen.dart';
import 'history_screen.dart';
import 'badges_screen.dart';
import 'admin_panel_screen.dart';
import 'adaptive_learning_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  int _currentIndex = 0;
  final _authService = AuthService();
  final _userService = UserService();
  final _quotaService = QuotaService();
  final _adaptiveService = AdaptiveService();
  final _plannerService = StudyPlannerService();
  final _flashcardService = FlashcardService();
  final _docService = DocumentService();
  final _themeService = ThemeService();
  final _quizService = QuizService();

  @override
  void initState() {
    super.initState();
    _userService.addListener(_onStateChanged);
    _quotaService.addListener(_onStateChanged);
    _adaptiveService.addListener(_onStateChanged);
    _plannerService.addListener(_onStateChanged);
    _flashcardService.addListener(_onStateChanged);
    _docService.addListener(_onStateChanged);
    _themeService.addListener(_onStateChanged);
    _quizService.addListener(_onStateChanged);
  }

  @override
  void dispose() {
    _userService.removeListener(_onStateChanged);
    _quotaService.removeListener(_onStateChanged);
    _adaptiveService.removeListener(_onStateChanged);
    _plannerService.removeListener(_onStateChanged);
    _flashcardService.removeListener(_onStateChanged);
    _docService.removeListener(_onStateChanged);
    _themeService.removeListener(_onStateChanged);
    _quizService.removeListener(_onStateChanged);
    super.dispose();
  }

  void _onStateChanged() {
    if (mounted) setState(() {});
  }

  bool get _isDark => _themeService.isDarkMode;
  Color get _bg => _isDark ? AppColors.darkBackground : AppColors.background;
  Color get _cardBg => _isDark ? AppColors.darkSurface : Colors.white;
  Color get _cardBorder => _isDark ? AppColors.darkBorder : AppColors.border;
  Color get _textPrimary => _isDark ? AppColors.darkTextPrimary : AppColors.textPrimary;
  Color get _textSecondary => _isDark ? AppColors.darkTextSecondary : AppColors.textSecondary;

  void _confirmLogout() {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Row(
          children: [
            Icon(Icons.logout_rounded, color: Color(0xFFEF4444)),
            SizedBox(width: 10),
            Text(
              'Sign Out',
              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18),
            ),
          ],
        ),
        content: const Text(
          'Are you sure you want to sign out from your Learnozi account?',
          style: TextStyle(color: Color(0xFF4A5752), fontSize: 14),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel', style: TextStyle(color: Color(0xFF5B6762))),
          ),
          ElevatedButton(
            onPressed: () async {
              Navigator.of(ctx).pop();
              await _authService.signOut();
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFEF4444),
              foregroundColor: Colors.white,
              elevation: 0,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            ),
            child: const Text('Sign Out', style: TextStyle(fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );
  }

  void _showEditProfileDialog() {
    final user = _userService.profile;
    final nameController = TextEditingController(text: user.name);
    final phoneController = TextEditingController(text: user.phoneNumber);
    EducationType eduType = user.educationType;

    // University state
    String selectedUni = UserProfile.pakistaniUniversities.contains(user.universityName)
        ? user.universityName
        : (user.universityName.isNotEmpty ? 'Other (Type your own University)' : UserProfile.pakistaniUniversities.first);
    final customUniController = TextEditingController(
      text: UserProfile.pakistaniUniversities.contains(user.universityName) ? '' : user.universityName,
    );

    String selectedProg = UserProfile.universityPrograms.contains(user.program)
        ? user.program
        : (user.program.isNotEmpty ? 'Other (Type your own Degree / Program)' : UserProfile.universityPrograms.first);
    final customProgController = TextEditingController(
      text: UserProfile.universityPrograms.contains(user.program) ? '' : user.program,
    );

    String selectedSem = UserProfile.universitySemesters.contains(user.semester)
        ? user.semester
        : (user.semester.isNotEmpty ? 'Other (Type Semester)' : (user.semester.isEmpty ? 'None / Not Applicable' : '1st Semester'));
    final customSemController = TextEditingController(
      text: UserProfile.universitySemesters.contains(user.semester) ? '' : user.semester,
    );

    // School state
    String selectedSchoolGrade = UserProfile.schoolGrades.contains(user.schoolGrade)
        ? user.schoolGrade
        : (user.schoolGrade.isNotEmpty ? 'Other (Type Grade)' : UserProfile.schoolGrades.first);
    final customSchoolGradeController = TextEditingController(
      text: UserProfile.schoolGrades.contains(user.schoolGrade) ? '' : user.schoolGrade,
    );

    String selectedSchoolTrack = UserProfile.schoolTracks.contains(user.schoolCourse)
        ? user.schoolCourse
        : (user.schoolCourse.isNotEmpty ? 'Other (Type Track)' : UserProfile.schoolTracks.first);
    final customSchoolTrackController = TextEditingController(
      text: UserProfile.schoolTracks.contains(user.schoolCourse) ? '' : user.schoolCourse,
    );

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setModalState) {
          return Container(
            padding: EdgeInsets.only(
              left: 20,
              right: 20,
              top: 20,
              bottom: MediaQuery.of(context).viewInsets.bottom + 20,
            ),
            decoration: const BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
            ),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text('Academic Profile Setup', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 4),
                  const Text('Personalize your syllabus, AI explanations, and mock test curriculum', style: TextStyle(fontSize: 12, color: Color(0xFF5B6762))),
                  const SizedBox(height: 14),
                  TextField(
                    controller: nameController,
                    decoration: InputDecoration(
                      labelText: 'Full Name',
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: phoneController,
                    keyboardType: TextInputType.phone,
                    decoration: InputDecoration(
                      labelText: 'Phone Number (Optional)',
                      hintText: 'e.g. 0300 1234567',
                      prefixIcon: const Icon(Icons.phone_rounded, size: 20),
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                  ),
                  const SizedBox(height: 14),
                  // Education Level Segmented Toggle (School vs University)
                  SegmentedButton<EducationType>(
                    segments: const [
                      ButtonSegment(
                        value: EducationType.university,
                        label: Text('University'),
                        icon: Icon(Icons.account_balance_rounded),
                      ),
                      ButtonSegment(
                        value: EducationType.school,
                        label: Text('School / College'),
                        icon: Icon(Icons.school_rounded),
                      ),
                    ],
                    selected: {eduType},
                    onSelectionChanged: (val) {
                      setModalState(() => eduType = val.first);
                    },
                  ),
                  const SizedBox(height: 14),
                  if (eduType == EducationType.school) ...[
                    DropdownButtonFormField<String>(
                      initialValue: selectedSchoolGrade,
                      isExpanded: true,
                      decoration: InputDecoration(
                        labelText: 'Grade / Class',
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                      items: UserProfile.schoolGrades.map((g) {
                        return DropdownMenuItem<String>(
                          value: g,
                          child: Text(g, style: const TextStyle(fontSize: 13.5), overflow: TextOverflow.ellipsis),
                        );
                      }).toList(),
                      onChanged: (val) {
                        if (val != null) setModalState(() => selectedSchoolGrade = val);
                      },
                    ),
                    if (selectedSchoolGrade == 'Other (Type Grade)') ...[
                      const SizedBox(height: 8),
                      TextField(
                        controller: customSchoolGradeController,
                        decoration: InputDecoration(
                          labelText: 'Type your grade / class',
                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                        ),
                      ),
                    ],
                    const SizedBox(height: 12),
                    DropdownButtonFormField<String>(
                      initialValue: selectedSchoolTrack,
                      isExpanded: true,
                      decoration: InputDecoration(
                        labelText: 'Course / Track',
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                      items: UserProfile.schoolTracks.map((c) {
                        return DropdownMenuItem<String>(
                          value: c,
                          child: Text(c, style: const TextStyle(fontSize: 13.5), overflow: TextOverflow.ellipsis),
                        );
                      }).toList(),
                      onChanged: (val) {
                        if (val != null) setModalState(() => selectedSchoolTrack = val);
                      },
                    ),
                    if (selectedSchoolTrack == 'Other (Type Track)') ...[
                      const SizedBox(height: 8),
                      TextField(
                        controller: customSchoolTrackController,
                        decoration: InputDecoration(
                          labelText: 'Type your course / track',
                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                        ),
                      ),
                    ],
                  ] else ...[
                    // Pakistani Universities
                    DropdownButtonFormField<String>(
                      initialValue: selectedUni,
                      isExpanded: true,
                      decoration: InputDecoration(
                        labelText: 'University',
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                      items: UserProfile.pakistaniUniversities.map((u) {
                        return DropdownMenuItem<String>(
                          value: u,
                          child: Text(u, style: const TextStyle(fontSize: 13.5), overflow: TextOverflow.ellipsis),
                        );
                      }).toList(),
                      onChanged: (val) {
                        if (val != null) setModalState(() => selectedUni = val);
                      },
                    ),
                    if (selectedUni == 'Other (Type your own University)') ...[
                      const SizedBox(height: 8),
                      TextField(
                        controller: customUniController,
                        decoration: InputDecoration(
                          labelText: 'Type your university name',
                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                        ),
                      ),
                    ],
                    const SizedBox(height: 12),

                    // Programs / Degrees
                    DropdownButtonFormField<String>(
                      initialValue: selectedProg,
                      isExpanded: true,
                      decoration: InputDecoration(
                        labelText: 'Degree / Program',
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                      items: UserProfile.universityPrograms.map((p) {
                        return DropdownMenuItem<String>(
                          value: p,
                          child: Text(p, style: const TextStyle(fontSize: 13.5), overflow: TextOverflow.ellipsis),
                        );
                      }).toList(),
                      onChanged: (val) {
                        if (val != null) setModalState(() => selectedProg = val);
                      },
                    ),
                    if (selectedProg == 'Other (Type your own Degree / Program)') ...[
                      const SizedBox(height: 8),
                      TextField(
                        controller: customProgController,
                        decoration: InputDecoration(
                          labelText: 'Type your program / degree',
                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                        ),
                      ),
                    ],
                    const SizedBox(height: 12),

                    // Semester
                    DropdownButtonFormField<String>(
                      initialValue: selectedSem,
                      isExpanded: true,
                      decoration: InputDecoration(
                        labelText: 'Semester',
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                      items: UserProfile.universitySemesters.map((s) {
                        return DropdownMenuItem<String>(
                          value: s,
                          child: Text(s, style: const TextStyle(fontSize: 13.5), overflow: TextOverflow.ellipsis),
                        );
                      }).toList(),
                      onChanged: (val) {
                        if (val != null) setModalState(() => selectedSem = val);
                      },
                    ),
                    if (selectedSem == 'Other (Type Semester)') ...[
                      const SizedBox(height: 8),
                      TextField(
                        controller: customSemController,
                        decoration: InputDecoration(
                          labelText: 'Type your semester (e.g. 9th Semester)',
                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                        ),
                      ),
                    ],
                  ],
                  const SizedBox(height: 18),
                  ElevatedButton(
                    onPressed: () {
                      final finalUniversity = eduType == EducationType.university
                          ? (selectedUni == 'Other (Type your own University)'
                              ? customUniController.text.trim()
                              : selectedUni)
                          : '';
                      final finalProgram = eduType == EducationType.university
                          ? (selectedProg == 'Other (Type your own Degree / Program)'
                              ? customProgController.text.trim()
                              : selectedProg)
                          : '';
                      final finalSemester = eduType == EducationType.university
                          ? (selectedSem == 'Other (Type Semester)'
                              ? customSemController.text.trim()
                              : (selectedSem == 'None / Not Applicable' ? '' : selectedSem))
                          : '';
                      final finalSchoolGrade = eduType == EducationType.school
                          ? (selectedSchoolGrade == 'Other (Type Grade)'
                              ? customSchoolGradeController.text.trim()
                              : selectedSchoolGrade)
                          : '';
                      final finalSchoolTrack = eduType == EducationType.school
                          ? (selectedSchoolTrack == 'Other (Type Track)'
                              ? customSchoolTrackController.text.trim()
                              : selectedSchoolTrack)
                          : '';

                      _userService.updateProfile(
                        name: nameController.text.trim(),
                        phoneNumber: phoneController.text.trim(),
                        educationType: eduType,
                        schoolGrade: finalSchoolGrade,
                        schoolCourse: finalSchoolTrack,
                        universityName: finalUniversity,
                        semester: finalSemester,
                        program: finalProgram,
                      );
                      Navigator.pop(ctx);
                      setState(() {});
                    },
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF0B6B4F),
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                    child: const Text('Save Academic Profile', style: TextStyle(fontWeight: FontWeight.bold)),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    ).whenComplete(() {
      nameController.dispose();
      phoneController.dispose();
      customUniController.dispose();
      customProgController.dispose();
      customSemController.dispose();
      customSchoolGradeController.dispose();
      customSchoolTrackController.dispose();
    });
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _themeService,
      builder: (context, _) {
        final user = _authService.currentUser;
        final profile = _userService.profile;
        final displayName = profile.name.isNotEmpty
            ? profile.name
            : (user?.displayName ?? 'Student');
        final email = user?.email ?? profile.email;

        final List<Widget> pages = [
          _buildDashboardView(displayName),
          const AiTutorScreen(),
          const QuizScreen(),
          _buildStudyToolsHub(),
          _buildProfileTab(displayName, email),
        ];

        return Scaffold(
          backgroundColor: _bg,
          extendBody: false,
          body: SafeArea(
            child: IndexedStack(
              index: _currentIndex,
              children: pages,
            ),
          ),
          bottomNavigationBar: _buildModernBottomNav(),
        );
      },
    );
  }

  // ===========================================================================
  // "Deep Ink & Lime" design helpers
  // ===========================================================================
  TextStyle _display(double size, {Color? color, FontWeight weight = FontWeight.w500}) => TextStyle(
        fontFamily: 'SpaceGrotesk',
        fontSize: size,
        fontWeight: weight,
        letterSpacing: size >= 22 ? -0.5 : -0.3,
        height: 1.15,
        color: color ?? _textPrimary,
      );

  TextStyle _caption(Color color) => TextStyle(
        fontSize: 12,
        fontWeight: FontWeight.w700,
        letterSpacing: 1.0,
        color: color,
      );

  Color _tint(Color light, Color accent) => _isDark ? accent.withValues(alpha: 0.18) : light;

  void _open(Widget screen) {
    Navigator.push(context, MaterialPageRoute(builder: (_) => screen));
  }

  Widget _iconBadge(IconData icon, Color bg, Color fg, {double size = 40, double iconSize = 20}) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(size * 0.3)),
      child: Icon(icon, color: fg, size: iconSize),
    );
  }

  Widget _surfaceCard({
    required Widget child,
    EdgeInsetsGeometry padding = const EdgeInsets.all(16),
    Color? color,
    Color? borderColor,
    double radius = 20,
    VoidCallback? onTap,
  }) {
    final card = Container(
      padding: padding,
      decoration: BoxDecoration(
        color: color ?? _cardBg,
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(color: borderColor ?? _cardBorder),
      ),
      child: child,
    );
    if (onTap == null) return card;
    return Material(
      color: Colors.transparent,
      borderRadius: BorderRadius.circular(radius),
      child: InkWell(
        borderRadius: BorderRadius.circular(radius),
        onTap: onTap,
        child: card,
      ),
    );
  }

  Widget _sectionHeader(String title, {String? action, VoidCallback? onAction}) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Expanded(child: Text(title, style: _display(18))),
        if (action != null)
          TextButton(
            onPressed: onAction,
            style: TextButton.styleFrom(
              foregroundColor: _isDark ? AppColors.lime : AppColors.primary,
              minimumSize: const Size(44, 44),
            ),
            child: Text(action, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
          ),
      ],
    );
  }

  Widget _squareButton({required IconData icon, required String tooltip, required VoidCallback onTap, Widget? child}) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: _cardBg,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: onTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 450),
            curve: Curves.easeInOutCubic,
            height: 44,
            constraints: const BoxConstraints(minWidth: 44),
            padding: EdgeInsets.symmetric(horizontal: child == null ? 0 : 14),
            decoration: BoxDecoration(
              color: _cardBg,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: _isDark ? AppColors.darkBorder : AppColors.line),
            ),
            alignment: Alignment.center,
            child: child ?? Icon(icon, size: 20, color: _textPrimary),
          ),
        ),
      ),
    );
  }

  Widget _pill(String text, {required Color bg, required Color fg, IconData? icon, Color? border}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(999),
        border: border != null ? Border.all(color: border) : null,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[Icon(icon, size: 14, color: fg), const SizedBox(width: 5)],
          Flexible(
            child: Text(
              text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: fg),
            ),
          ),
        ],
      ),
    );
  }

  String _initials(String name) {
    final parts = name.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
    if (parts.isEmpty) return 'L';
    if (parts.length == 1) return parts.first.substring(0, 1).toUpperCase();
    return '${parts.first.substring(0, 1)}${parts.last.substring(0, 1)}'.toUpperCase();
  }

  Widget _avatar(String name, {double size = 44}) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: _isDark ? AppColors.inkSoft : AppColors.ink,
        borderRadius: BorderRadius.circular(size * 0.32),
      ),
      alignment: Alignment.center,
      child: Text(_initials(name), style: _display(size * 0.34, color: AppColors.lime)),
    );
  }

  // ===========================================================================
  // 1. DASHBOARD
  // ===========================================================================
  Widget _buildDashboardView(String displayName) {
    final profile = _userService.profile;
    final lang = profile.language;
    final isUrdu = lang == 'Urdu';
    final remainingQuota = _quotaService.remainingAiRequests;
    final weakTopics = _adaptiveService.weakTopics;
    final primaryWeak = weakTopics.isNotEmpty ? weakTopics.first : null;
    const goalMinutes = 45;
    final focusMinutes = _plannerService.totalFocusMinutesLogged;
    final goalProgress = (focusMinutes / goalMinutes).clamp(0.0, 1.0);
    final dueCards = _flashcardService.dueTodayCards.length;
    final milestones = _plannerService.activeMilestones.length;
    final docs = _docService.documents;

    return SingleChildScrollView(
      physics: const BouncingScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Header
          Row(
            children: [
              _avatar(displayName),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      isUrdu ? 'السلام علیکم' : 'Assalam-o-Alaikum',
                      style: TextStyle(fontSize: 12, color: _textSecondary),
                    ),
                    Text(
                      displayName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: _display(20),
                    ),
                  ],
                ),
              ),
              _squareButton(
                icon: Icons.translate_rounded,
                tooltip: isUrdu ? 'Switch to English' : 'اردو میں دیکھیں',
                onTap: () => _userService.toggleLanguage(),
                child: Text(
                  isUrdu ? 'EN' : 'اردو',
                  style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13, color: _textPrimary),
                ),
              ),
              const SizedBox(width: 8),
              _squareButton(
                icon: _isDark ? Icons.light_mode_outlined : Icons.dark_mode_outlined,
                tooltip: _isDark ? 'Light theme' : 'Dark theme',
                onTap: () => _themeService.toggleTheme(),
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 450),
                  switchInCurve: Curves.easeOutBack,
                  switchOutCurve: Curves.easeIn,
                  transitionBuilder: (child, anim) => RotationTransition(
                    turns: Tween<double>(begin: 0.75, end: 1.0).animate(anim),
                    child: ScaleTransition(
                      scale: anim,
                      child: FadeTransition(opacity: anim, child: child),
                    ),
                  ),
                  child: Icon(
                    _isDark ? Icons.light_mode_rounded : Icons.dark_mode_rounded,
                    key: ValueKey(_isDark),
                    size: 20,
                    color: _isDark ? AppColors.lime : _textPrimary,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),

          // Status chips
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _pill(
                profile.academicLevelString,
                bg: _cardBg,
                fg: _textPrimary,
                border: _isDark ? AppColors.darkBorder : AppColors.line,
              ),
              GestureDetector(
                onTap: () => _open(const BadgesScreen()),
                child: _pill(
                  isUrdu ? '${profile.currentStreak} دن کی سٹریک' : '${profile.currentStreak}-day streak',
                  bg: _tint(AppColors.emberSoft, AppColors.streakOrange),
                  fg: _isDark ? const Color(0xFFFFB48A) : AppColors.ember,
                  icon: Icons.local_fire_department_rounded,
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),

          // AI Tutor hero
          Container(
            padding: const EdgeInsets.all(22),
            decoration: BoxDecoration(
              color: _isDark ? AppColors.darkSurface : AppColors.ink,
              borderRadius: BorderRadius.circular(28),
              border: _isDark ? Border.all(color: AppColors.darkBorder) : null,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Text(isUrdu ? 'اے آئی ٹیوٹر' : 'AI TUTOR', style: _caption(AppColors.lime)),
                    const Spacer(),
                    Text(
                      isUrdu
                          ? '$remainingQuota / ${QuotaService.maxDailyAiRequests} باقی'
                          : '$remainingQuota of ${QuotaService.maxDailyAiRequests} requests left',
                      style: const TextStyle(fontSize: 12, color: Color(0xFFB7C2BD)),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Text(
                  isUrdu ? 'آج ہم کیا سیکھیں گے؟' : 'What are we learning today?',
                  style: _display(26, color: Colors.white),
                ),
                const SizedBox(height: 16),
                Material(
                  color: AppColors.inkSoft,
                  borderRadius: BorderRadius.circular(16),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(16),
                    onTap: () => setState(() => _currentIndex = 1),
                    child: Container(
                      height: 52,
                      padding: const EdgeInsets.only(left: 16, right: 6),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              isUrdu ? 'کسی بھی موضوع کے بارے میں پوچھیں…' : 'Ask about any topic…',
                              style: const TextStyle(fontSize: 14, color: Color(0xFFB7C2BD)),
                            ),
                          ),
                          Container(
                            width: 40,
                            height: 40,
                            decoration: BoxDecoration(
                              color: AppColors.lime,
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: const Icon(Icons.arrow_forward_rounded, color: AppColors.ink, size: 20),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final s in const ['Explain recursion', 'What is 3NF?'])
                      InkWell(
                        borderRadius: BorderRadius.circular(999),
                        onTap: () => setState(() => _currentIndex = 1),
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(999),
                            border: Border.all(color: AppColors.inkLine),
                          ),
                          child: Text(s, style: const TextStyle(fontSize: 12, color: Color(0xFFE4EAE7))),
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 18),

          // Today's study goal
          _surfaceCard(
            padding: const EdgeInsets.all(18),
            radius: 22,
            child: Row(
              children: [
                SizedBox(
                  width: 64,
                  height: 64,
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      SizedBox(
                        width: 64,
                        height: 64,
                        child: CircularProgressIndicator(
                          value: goalProgress,
                          strokeWidth: 8,
                          strokeCap: StrokeCap.round,
                          backgroundColor: _tint(AppColors.primarySoft, AppColors.primary),
                          color: _isDark ? AppColors.lime : AppColors.primary,
                        ),
                      ),
                      Text('${(goalProgress * 100).round()}%', style: _display(14, weight: FontWeight.w700)),
                    ],
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(isUrdu ? 'آج کا ہدف' : "TODAY'S STUDY GOAL", style: _caption(_textSecondary)),
                      const SizedBox(height: 2),
                      Text('$focusMinutes of $goalMinutes min', style: _display(18)),
                      const SizedBox(height: 2),
                      Text(
                        focusMinutes >= goalMinutes
                            ? (isUrdu ? 'ہدف مکمل!' : 'Goal complete, great work!')
                            : (isUrdu ? 'ایک فوکس سیشن شروع کریں' : 'Start a focus session to continue'),
                        style: TextStyle(fontSize: 13, color: _textSecondary),
                      ),
                    ],
                  ),
                ),
                Tooltip(
                  message: 'Start focus session',
                  child: Material(
                    color: _tint(AppColors.primarySoft, AppColors.primary),
                    borderRadius: BorderRadius.circular(14),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(14),
                      onTap: () => _open(const PomodoroTimerScreen()),
                      child: SizedBox(
                        width: 44,
                        height: 44,
                        child: Icon(Icons.play_arrow_rounded, color: _isDark ? AppColors.lime : AppColors.primary),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 22),

          // Study modules
          _sectionHeader(
            isUrdu ? 'مطالعہ کے ماڈیولز' : 'Study modules',
            action: isUrdu ? 'سب دیکھیں' : 'See all',
            onAction: () => setState(() => _currentIndex = 3),
          ),
          const SizedBox(height: 8),
          GridView.count(
            crossAxisCount: 2,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            mainAxisSpacing: 12,
            crossAxisSpacing: 12,
            childAspectRatio: 1.08,
            children: [
              _moduleCard(
                icon: Icons.description_outlined,
                bg: _tint(AppColors.primarySoft, AppColors.primary),
                fg: _isDark ? AppColors.lime : AppColors.primary,
                title: isUrdu ? 'ڈاکومنٹ چیٹ' : 'Document Chat',
                subtitle: isUrdu ? 'اپنی PDF سے سوال پوچھیں' : 'Ask questions from your PDFs',
                onTap: () => _open(const DocumentChatScreen()),
              ),
              _moduleCard(
                icon: Icons.checklist_rounded,
                bg: _tint(AppColors.limeSoft, AppColors.lime),
                fg: _isDark ? AppColors.lime : AppColors.limeDeep,
                title: isUrdu ? 'اے آئی کوئز' : 'AI Quiz',
                subtitle: isUrdu ? 'MCQs، مختصر اور تفصیلی سوالات' : 'MCQs, short & long answers',
                onTap: () => setState(() => _currentIndex = 2),
              ),
              _moduleCard(
                icon: Icons.style_outlined,
                bg: _tint(AppColors.emberSoft, AppColors.streakOrange),
                fg: _isDark ? const Color(0xFFFFB48A) : AppColors.ember,
                title: isUrdu ? 'فلیش کارڈز' : 'Flashcards',
                subtitle: dueCards > 0
                    ? (isUrdu ? '$dueCards کارڈز آج دہرانے ہیں' : '$dueCards cards due for review')
                    : (isUrdu ? 'آج کوئی کارڈ باقی نہیں' : 'All caught up today'),
                onTap: () => _open(const FlashcardsScreen()),
              ),
              _moduleCard(
                icon: Icons.calendar_month_outlined,
                bg: _tint(AppColors.navySoft, AppColors.navy),
                fg: _isDark ? const Color(0xFFA9C1EE) : AppColors.navy,
                title: isUrdu ? 'سٹڈی پلانر' : 'Study Planner',
                subtitle: isUrdu ? '$milestones فعال اہداف' : '$milestones active milestones',
                onTap: () => _open(const StudyPlannerScreen()),
              ),
            ],
          ),
          const SizedBox(height: 18),

          // Weak topic alert
          if (primaryWeak != null)
            Container(
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                color: _tint(AppColors.emberSoft, AppColors.streakOrange),
                borderRadius: BorderRadius.circular(22),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(Icons.track_changes_rounded, size: 16, color: _isDark ? const Color(0xFFFFB48A) : AppColors.ember),
                      const SizedBox(width: 6),
                      Text(
                        isUrdu ? 'توجہ درکار ہے' : 'NEEDS ATTENTION',
                        style: _caption(_isDark ? const Color(0xFFFFB48A) : AppColors.ember),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Text(primaryWeak.topic, style: _display(17)),
                  const SizedBox(height: 4),
                  Text(
                    isUrdu
                        ? '${primaryWeak.subject} میں ${(primaryWeak.accuracy * 100).toStringAsFixed(0)}% درستگی'
                        : '${(primaryWeak.accuracy * 100).toStringAsFixed(0)}% accuracy in ${primaryWeak.subject}. A short practice round will help.',
                    style: TextStyle(fontSize: 13, height: 1.45, color: _isDark ? _textSecondary : const Color(0xFF5E3A26)),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      ElevatedButton(
                        onPressed: () => _open(QuizScreen(initialTopic: primaryWeak.topic)),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: _isDark ? AppColors.lime : AppColors.ink,
                          foregroundColor: _isDark ? AppColors.ink : Colors.white,
                          minimumSize: const Size(44, 44),
                        ),
                        child: Text(isUrdu ? '5 سوالات کی مشق' : 'Practice 5 questions'),
                      ),
                      const SizedBox(width: 6),
                      TextButton(
                        onPressed: () => _open(const AdaptiveLearningScreen()),
                        style: TextButton.styleFrom(
                          foregroundColor: _isDark ? const Color(0xFFFFB48A) : AppColors.ember,
                          minimumSize: const Size(44, 44),
                        ),
                        child: Text(isUrdu ? 'سب دیکھیں' : 'All weak topics'),
                      ),
                    ],
                  ),
                ],
              ),
            )
          else
            _surfaceCard(
              radius: 22,
              color: _tint(AppColors.primarySoft, AppColors.primary),
              borderColor: Colors.transparent,
              onTap: () => setState(() => _currentIndex = 2),
              child: Row(
                children: [
                  Icon(Icons.track_changes_rounded, color: _isDark ? AppColors.lime : AppColors.primary),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      isUrdu
                          ? 'ابھی کوئی کمزور موضوع نہیں۔ ایک کوئز دیں تاکہ لرنوزی آپ کی کمزوریاں پہچان سکے۔'
                          : 'No weak topics yet. Take a quiz so Learnozi can spot what needs revision.',
                      style: TextStyle(fontSize: 13, height: 1.45, color: _textPrimary),
                    ),
                  ),
                ],
              ),
            ),
          const SizedBox(height: 22),

          // Recent notes
          _sectionHeader(
            isUrdu ? 'حالیہ نوٹس' : 'Recent notes',
            action: isUrdu ? 'ہسٹری' : 'History',
            onAction: () => _open(const HistoryScreen()),
          ),
          const SizedBox(height: 8),
          if (docs.isEmpty)
            _surfaceCard(
              onTap: () => _open(const DocumentChatScreen()),
              child: Row(
                children: [
                  _iconBadge(Icons.upload_file_rounded, _tint(AppColors.primarySoft, AppColors.primary),
                      _isDark ? AppColors.lime : AppColors.primary),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(isUrdu ? 'نوٹس اپ لوڈ کریں' : 'Upload your first notes',
                            style: TextStyle(fontWeight: FontWeight.w600, fontSize: 15, color: _textPrimary)),
                        Text(isUrdu ? 'PDF، TXT یا MD (زیادہ سے زیادہ 5MB)' : 'PDF, TXT or MD up to 5 MB',
                            style: TextStyle(fontSize: 12, color: _textSecondary)),
                      ],
                    ),
                  ),
                  Icon(Icons.chevron_right_rounded, color: _textSecondary),
                ],
              ),
            )
          else
            _surfaceCard(
              padding: EdgeInsets.zero,
              child: Column(
                children: [
                  for (int i = 0; i < docs.take(3).length; i++)
                    _listRow(
                      leading: Container(
                        width: 40,
                        height: 40,
                        decoration: BoxDecoration(
                          color: _isDark ? AppColors.darkSurfaceElevated : AppColors.paper,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        alignment: Alignment.center,
                        child: Text(
                          docs[i].isPdf ? 'PDF' : 'TXT',
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w800,
                            color: docs[i].isPdf ? AppColors.ember : AppColors.navy,
                          ),
                        ),
                      ),
                      title: docs[i].name,
                      subtitle: '${(docs[i].byteSize / 1024).toStringAsFixed(1)} KB · ${docs[i].chatHistory.length} messages',
                      showDivider: i < docs.take(3).length - 1,
                      onTap: () => _open(DocumentChatScreen(initialDocId: docs[i].id)),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _moduleCard({
    required IconData icon,
    required Color bg,
    required Color fg,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
  }) {
    return _surfaceCard(
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _iconBadge(icon, bg, fg),
          const Spacer(),
          Text(title, maxLines: 1, overflow: TextOverflow.ellipsis,
              style: TextStyle(fontWeight: FontWeight.w600, fontSize: 15, color: _textPrimary)),
          const SizedBox(height: 4),
          Text(subtitle, maxLines: 2, overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 12, height: 1.35, color: _textSecondary)),
        ],
      ),
    );
  }

  Widget _listRow({
    required Widget leading,
    required String title,
    String? subtitle,
    Widget? trailing,
    bool showDivider = true,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      child: Container(
        constraints: const BoxConstraints(minHeight: 64),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          border: showDivider
              ? Border(bottom: BorderSide(color: _isDark ? AppColors.darkBorder : AppColors.borderLight))
              : null,
        ),
        child: Row(
          children: [
            leading,
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, maxLines: 1, overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontWeight: FontWeight.w600, fontSize: 15, color: _textPrimary)),
                  if (subtitle != null)
                    Text(subtitle, maxLines: 1, overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 12, color: _textSecondary)),
                ],
              ),
            ),
            trailing ?? Icon(Icons.chevron_right_rounded, color: _textSecondary),
          ],
        ),
      ),
    );
  }

  // ===========================================================================
  // 2. STUDY TOOLS TAB
  // ===========================================================================
  Widget _buildStudyToolsHub() {
    final isUrdu = _userService.profile.language == 'Urdu';
    final dueCards = _flashcardService.dueTodayCards.length;
    final totalCards = _flashcardService.cards.length;
    final weakCount = _adaptiveService.weakTopics.length;
    final badges = _userService.profile.earnedBadges.length;

    return SingleChildScrollView(
      physics: const BouncingScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(isUrdu ? 'مطالعہ کے اوزار' : 'STUDY TOOLS', style: _caption(_isDark ? AppColors.lime : AppColors.primary)),
          const SizedBox(height: 4),
          Text(isUrdu ? 'ٹریک پر رہیں' : 'Stay on track', style: _display(28)),
          const SizedBox(height: 18),

          // Flashcards feature card (lime)
          Material(
            color: AppColors.lime,
            borderRadius: BorderRadius.circular(26),
            child: InkWell(
              borderRadius: BorderRadius.circular(26),
              onTap: () => _open(const FlashcardsScreen()),
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        _iconBadge(Icons.style_outlined, AppColors.ink, AppColors.lime, size: 44, iconSize: 22),
                        const Spacer(),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                          decoration: BoxDecoration(color: AppColors.ink, borderRadius: BorderRadius.circular(999)),
                          child: Text(
                            isUrdu ? '$dueCards آج باقی' : '$dueCards due today',
                            style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w700),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    Text(isUrdu ? 'فلیش کارڈز' : 'Flashcards', style: _display(22, color: AppColors.ink)),
                    const SizedBox(height: 4),
                    Text(
                      isUrdu ? 'وقفے سے دہرائی · $totalCards کارڈز' : 'Spaced repetition · $totalCards cards',
                      style: const TextStyle(fontSize: 13, color: AppColors.limeDeep),
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: 12),

          Row(
            children: [
              Expanded(
                child: _surfaceCard(
                  radius: 22,
                  onTap: () => _open(const StudyPlannerScreen()),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _iconBadge(Icons.calendar_month_outlined, _tint(AppColors.navySoft, AppColors.navy),
                          _isDark ? const Color(0xFFA9C1EE) : AppColors.navy),
                      const SizedBox(height: 12),
                      Text(isUrdu ? 'پلانر' : 'Planner', style: _display(17)),
                      const SizedBox(height: 2),
                      Text(
                        isUrdu
                            ? '${_plannerService.activeMilestones.length} فعال اہداف'
                            : '${_plannerService.activeMilestones.length} active milestones',
                        style: TextStyle(fontSize: 12, color: _textSecondary),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _surfaceCard(
                  radius: 22,
                  color: _isDark ? AppColors.darkSurface : AppColors.ink,
                  borderColor: _isDark ? AppColors.darkBorder : AppColors.ink,
                  onTap: () => _open(const PomodoroTimerScreen()),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _iconBadge(Icons.timer_outlined, AppColors.inkSoft, AppColors.lime),
                      const SizedBox(height: 12),
                      Text(isUrdu ? 'فوکس ٹائمر' : 'Focus timer', style: _display(17, color: Colors.white)),
                      const SizedBox(height: 2),
                      Text(
                        isUrdu
                            ? 'آج ${_plannerService.totalFocusMinutesLogged} منٹ'
                            : '${_plannerService.totalFocusMinutesLogged} min today',
                        style: const TextStyle(fontSize: 12, color: Color(0xFFB7C2BD)),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 22),

          Text(isUrdu ? 'اے آئی اور ڈاکومنٹ ٹولز' : 'AI & Document Tools', style: _display(17)),
          const SizedBox(height: 10),
          _surfaceCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                _listRow(
                  leading: _iconBadge(Icons.auto_awesome_rounded, _tint(AppColors.primarySoft, AppColors.primary),
                      _isDark ? AppColors.lime : AppColors.primary),
                  title: isUrdu ? 'اے آئی ٹیوٹر' : 'AI Tutor',
                  subtitle: isUrdu ? 'کسی بھی موضوع کی مرحلہ وار وضاحت' : 'Step-by-step academic explainer & math solver',
                  onTap: () => setState(() => _currentIndex = 1),
                ),
                _listRow(
                  leading: _iconBadge(Icons.quiz_outlined, _tint(AppColors.limeSoft, AppColors.lime),
                      _isDark ? AppColors.lime : AppColors.limeDeep),
                  title: isUrdu ? 'اے آئی کوئز' : 'AI Quiz & Exam Generator',
                  subtitle: isUrdu ? 'MCQs، شارٹ اور لانگ سوالات کی تیاری' : 'MCQs, Short, Long & Mixed practice tests',
                  onTap: () => setState(() => _currentIndex = 2),
                ),
                _listRow(
                  leading: _iconBadge(Icons.description_outlined, _tint(AppColors.navySoft, AppColors.navy),
                      _isDark ? const Color(0xFFA9C1EE) : AppColors.navy),
                  title: isUrdu ? 'ڈاکومنٹ چیٹ (PDF)' : 'Document Chat (PDF & Notes)',
                  subtitle: isUrdu
                      ? '${_docService.documents.length} نوٹس/پی ڈی ایف موجود ہیں'
                      : '${_docService.documents.length} docs · Ask questions, MCQs & flashcards',
                  showDivider: false,
                  onTap: () => _open(const DocumentChatScreen()),
                ),
              ],
            ),
          ),
          const SizedBox(height: 22),

          Text(isUrdu ? 'پیش رفت' : 'Progress', style: _display(17)),
          const SizedBox(height: 10),
          _surfaceCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                _listRow(
                  leading: _iconBadge(Icons.bar_chart_rounded, _tint(AppColors.primarySoft, AppColors.primary),
                      _isDark ? AppColors.lime : AppColors.primary),
                  title: isUrdu ? 'اینالیٹکس' : 'Analytics',
                  subtitle: isUrdu ? 'مطالعہ کا وقت اور کوئز کی درستگی' : 'Study time and quiz accuracy',
                  onTap: () => _open(const AnalyticsScreen()),
                ),
                _listRow(
                  leading: _iconBadge(Icons.track_changes_rounded, _tint(AppColors.emberSoft, AppColors.streakOrange),
                      _isDark ? const Color(0xFFFFB48A) : AppColors.ember),
                  title: isUrdu ? 'کمزور موضوعات' : 'Weak topics',
                  subtitle: weakCount == 0
                      ? (isUrdu ? 'ابھی کوئی کمزور موضوع نہیں' : 'No weak topics right now')
                      : (isUrdu ? '$weakCount موضوعات دہرائی چاہتے ہیں' : '$weakCount topics need revision'),
                  onTap: () => _open(const AdaptiveLearningScreen()),
                ),
                _listRow(
                  leading: _iconBadge(Icons.military_tech_outlined, _tint(AppColors.limeSoft, AppColors.lime),
                      _isDark ? AppColors.lime : AppColors.limeDeep),
                  title: isUrdu ? 'بیجز اور سٹریکس' : 'Badges & streaks',
                  subtitle: isUrdu ? '$badges بیجز حاصل کیے' : '$badges badges unlocked',
                  onTap: () => _open(const BadgesScreen()),
                ),
                _listRow(
                  leading: _iconBadge(Icons.history_rounded, _tint(AppColors.navySoft, AppColors.navy),
                      _isDark ? const Color(0xFFA9C1EE) : AppColors.navy),
                  title: isUrdu ? 'ہسٹری اور پی ڈی ایف' : 'History & PDF export',
                  subtitle: isUrdu ? 'پرانے کوئز اور نوٹس' : 'Past quizzes and notes',
                  showDivider: false,
                  onTap: () => _open(const HistoryScreen()),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ===========================================================================
  // 3. PROFILE TAB
  // ===========================================================================
  Widget _buildProfileTab(String displayName, String email) {
    final profile = _userService.profile;
    final isUrdu = profile.language == 'Urdu';

    Widget stat(String value, String label) => Expanded(
          child: Column(
            children: [
              Text(value, style: _display(20)),
              const SizedBox(height: 2),
              Text(label, style: TextStyle(fontSize: 12, color: _textSecondary)),
            ],
          ),
        );

    Widget groupLabel(String text) => Padding(
          padding: const EdgeInsets.only(left: 4, bottom: 8),
          child: Text(text, style: _caption(_textSecondary)),
        );

    return SingleChildScrollView(
      physics: const BouncingScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              _avatar(displayName, size: 64),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(displayName, maxLines: 1, overflow: TextOverflow.ellipsis, style: _display(22)),
                    const SizedBox(height: 2),
                    Text(profile.academicLevelString, maxLines: 2, overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 13, color: _textSecondary)),
                    if (email.isNotEmpty)
                      Text(email, maxLines: 1, overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 12, color: _textSecondary)),
                  ],
                ),
              ),
              _squareButton(
                icon: Icons.edit_outlined,
                tooltip: isUrdu ? 'پروفائل میں ترمیم' : 'Edit profile',
                onTap: _showEditProfileDialog,
              ),
            ],
          ),
          const SizedBox(height: 18),

          _surfaceCard(
            padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 6),
            child: Row(
              children: [
                stat('${profile.currentStreak}d', isUrdu ? 'سٹریک' : 'Streak'),
                stat('${_quizService.pastAttempts.length}', isUrdu ? 'کوئزز' : 'Quizzes'),
                stat('${_flashcardService.cards.length}', isUrdu ? 'کارڈز' : 'Cards'),
                stat('${_quotaService.remainingAiRequests}/${QuotaService.maxDailyAiRequests}',
                    isUrdu ? 'اے آئی آج' : 'AI left'),
              ],
            ),
          ),
          const SizedBox(height: 20),

          groupLabel(isUrdu ? 'ترجیحات' : 'PREFERENCES'),
          _surfaceCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                _listRow(
                  leading: _iconBadge(Icons.language_rounded, _tint(AppColors.navySoft, AppColors.navy),
                      _isDark ? const Color(0xFFA9C1EE) : AppColors.navy, size: 38, iconSize: 19),
                  title: isUrdu ? 'زبان' : 'Language',
                  trailing: Text(isUrdu ? 'اردو' : 'English',
                      style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: _textSecondary)),
                  onTap: () => _userService.toggleLanguage(),
                ),
                _listRow(
                  leading: _iconBadge(Icons.dark_mode_outlined, _isDark ? AppColors.darkSurfaceElevated : AppColors.borderLight,
                      _textPrimary, size: 38, iconSize: 19),
                  title: isUrdu ? 'ڈارک تھیم' : 'Dark theme',
                  showDivider: false,
                  trailing: Switch(
                    value: _isDark,
                    onChanged: (_) => _themeService.toggleTheme(),
                  ),
                  onTap: () => _themeService.toggleTheme(),
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),

          groupLabel(isUrdu ? 'اکاؤنٹ' : 'ACCOUNT'),
          _surfaceCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                _listRow(
                  leading: _iconBadge(Icons.history_rounded, _tint(AppColors.primarySoft, AppColors.primary),
                      _isDark ? AppColors.lime : AppColors.primary, size: 38, iconSize: 19),
                  title: isUrdu ? 'ہسٹری اور پی ڈی ایف ایکسپورٹ' : 'History & PDF export',
                  onTap: () => _open(const HistoryScreen()),
                ),
                _listRow(
                  leading: _iconBadge(Icons.military_tech_outlined, _tint(AppColors.limeSoft, AppColors.lime),
                      _isDark ? AppColors.lime : AppColors.limeDeep, size: 38, iconSize: 19),
                  title: isUrdu ? 'بیجز اور سٹریکس' : 'Badges & streaks',
                  subtitle: isUrdu
                      ? '${profile.earnedBadges.length} بیجز حاصل کیے'
                      : '${profile.earnedBadges.length} badges unlocked',
                  showDivider: _userService.isAdminAccount,
                  onTap: () => _open(const BadgesScreen()),
                ),
                // Admin Panel entry: visible only to allowlisted admin accounts
                if (_userService.isAdminAccount)
                  _listRow(
                    leading: _iconBadge(Icons.admin_panel_settings_outlined,
                        _isDark ? AppColors.inkSoft : AppColors.ink, AppColors.lime, size: 38, iconSize: 19),
                    title: isUrdu ? 'ایڈمن پینل' : 'Admin panel',
                    showDivider: false,
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(
                            color: _tint(AppColors.limeSoft, AppColors.lime),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text('ADMIN',
                              style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                  color: _isDark ? AppColors.lime : AppColors.limeDeep)),
                        ),
                        Icon(Icons.chevron_right_rounded, color: _textSecondary),
                      ],
                    ),
                    onTap: () => _open(const AdminPanelScreen()),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 20),

          SizedBox(
            height: 52,
            child: TextButton.icon(
              onPressed: _confirmLogout,
              style: TextButton.styleFrom(
                backgroundColor: _tint(AppColors.emberSoft, AppColors.streakOrange),
                foregroundColor: _isDark ? const Color(0xFFFFB48A) : AppColors.ember,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
              ),
              icon: const Icon(Icons.logout_rounded, size: 20),
              label: Text(isUrdu ? 'سائن آؤٹ' : 'Sign out',
                  style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 15)),
            ),
          ),
        ],
      ),
    );
  }

  // ===========================================================================
  // FLOATING INK BOTTOM NAVIGATION
  // ===========================================================================
  Widget _buildModernBottomNav() {
    final bool isKeyboardOpen = MediaQuery.of(context).viewInsets.bottom > 0;
    if (isKeyboardOpen && _currentIndex == 1) {
      return const SizedBox.shrink();
    }
    final isUrdu = _userService.profile.language == 'Urdu';
    final navItems = [
      (Icons.home_outlined, Icons.home_rounded, isUrdu ? 'ہوم' : 'Home'),
      (Icons.chat_bubble_outline_rounded, Icons.chat_bubble_rounded, isUrdu ? 'ٹیوٹر' : 'Tutor'),
      (Icons.checklist_rounded, Icons.checklist_rounded, isUrdu ? 'کوئز' : 'Quiz'),
      (Icons.grid_view_outlined, Icons.grid_view_rounded, isUrdu ? 'اوزار' : 'Tools'),
      (Icons.person_outline_rounded, Icons.person_rounded, isUrdu ? 'پروفائل' : 'Profile'),
    ];

    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
        child: Container(
          height: 68,
          padding: const EdgeInsets.symmetric(horizontal: 10),
          decoration: BoxDecoration(
            color: _isDark ? AppColors.darkSurface : AppColors.ink,
            borderRadius: BorderRadius.circular(24),
            border: _isDark ? Border.all(color: AppColors.darkBorder) : null,
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: List.generate(navItems.length, (index) {
              final item = navItems[index];
              final isSelected = _currentIndex == index;
              return Flexible(
                flex: isSelected ? 2 : 1,
                child: Semantics(
                  button: true,
                  selected: isSelected,
                  label: item.$3,
                  child: InkWell(
                    borderRadius: BorderRadius.circular(16),
                    onTap: () => setState(() => _currentIndex = index),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 220),
                      curve: Curves.easeOutCubic,
                      height: 48,
                      constraints: const BoxConstraints(minWidth: 42),
                      padding: EdgeInsets.symmetric(horizontal: isSelected ? 10 : 4),
                      decoration: BoxDecoration(
                        color: isSelected ? AppColors.lime : Colors.transparent,
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(
                              isSelected ? item.$2 : item.$1,
                              size: isSelected ? 20 : 22,
                              color: isSelected ? AppColors.ink : const Color(0xFFB7C2BD),
                            ),
                            if (isSelected) ...[
                              const SizedBox(width: 5),
                              Text(
                                item.$3,
                                style: const TextStyle(
                                  color: AppColors.ink,
                                  fontWeight: FontWeight.w700,
                                  fontSize: 13,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              );
            }),
          ),
        ),
      ),
    );
  }
}
