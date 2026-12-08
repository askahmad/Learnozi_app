import 'dart:convert';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../services/auth_service.dart';
import '../services/community_service.dart';
import '../services/document_service.dart';
import '../services/quiz_service.dart';
import '../services/quota_service.dart';
import '../services/user_service.dart';
import '../utils/app_colors.dart';

class _StudentRecord {
  final String email;
  final String name;
  final String details;
  final String registeredAt;
  bool isPro;

  _StudentRecord({
    required this.email,
    required this.name,
    required this.details,
    required this.registeredAt,
    this.isPro = false,
  });
}

class AdminPanelScreen extends StatefulWidget {
  final bool isStandaloneDashboard;

  const AdminPanelScreen({
    super.key,
    this.isStandaloneDashboard = false,
  });

  @override
  State<AdminPanelScreen> createState() => _AdminPanelScreenState();
}

class _AdminPanelScreenState extends State<AdminPanelScreen>
    with SingleTickerProviderStateMixin {
  final _communityService = CommunityService();
  final _userService = UserService();
  final _docService = DocumentService();
  final _quotaService = QuotaService();
  final _searchController = TextEditingController();

  late TabController _tabController;
  late int _aiLimit;
  late int _docLimit;
  late int _fileSizeMb;

  bool _isLoadingStudents = true;
  bool _isSavingPlan = false;
  String _searchQuery = '';
  List<_StudentRecord> _students = [];

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 3, vsync: this);
    _aiLimit = QuotaService.maxDailyAiRequests;
    _docLimit = QuotaService.maxDailyDocUploads;
    _fileSizeMb = QuotaService.maxFileSizeMb;
    _loadStudentsData();
  }

  @override
  void dispose() {
    _tabController.dispose();
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _loadStudentsData() async {
    setState(() => _isLoadingStudents = true);
    final Map<String, _StudentRecord> byEmail = {};

    // 1. Load saved plan overrides
    final Map<String, bool> planOverrides = {};
    try {
      final prefs = await SharedPreferences.getInstance();
      final rawPlans = prefs.getString('admin_student_plans');
      if (rawPlans != null) {
        final decoded = jsonDecode(rawPlans) as Map<String, dynamic>;
        decoded.forEach((k, v) => planOverrides[k.toLowerCase()] = v == true);
      }

      // 2. Load locally registered emails
      final localEmails = prefs.getStringList('registered_emails') ?? <String>[];
      for (final email in localEmails) {
        final norm = email.trim().toLowerCase();
        if (norm.isEmpty || UserService.adminEmails.contains(norm)) continue;
        byEmail[norm] = _StudentRecord(
          email: norm,
          name: norm.split('@').first,
          details: 'Registered Student (Local)',
          registeredAt: 'Active',
          isPro: planOverrides[norm] ?? false,
        );
      }
    } catch (_) {}

    // 3. Load from Firestore registered_emails & student_plans
    try {
      final firestore = FirebaseFirestore.instance;
      final plansSnap = await firestore
          .collection('student_plans')
          .get()
          .timeout(const Duration(seconds: 4));
      for (final doc in plansSnap.docs) {
        final emailKey = doc.id.toLowerCase();
        final isPro = doc.data()['isPro'] == true;
        planOverrides[emailKey] = isPro;
        if (byEmail.containsKey(emailKey)) {
          byEmail[emailKey]!.isPro = isPro;
        }
      }

      final regSnap = await firestore
          .collection('registered_emails')
          .get()
          .timeout(const Duration(seconds: 4));
      for (final doc in regSnap.docs) {
        final data = doc.data();
        final norm = (data['email'] ?? doc.id).toString().trim().toLowerCase();
        if (norm.isEmpty || UserService.adminEmails.contains(norm)) continue;
        byEmail[norm] = _StudentRecord(
          email: norm,
          name: (data['name'] as String?)?.isNotEmpty == true
              ? data['name'] as String
              : norm.split('@').first,
          details: (data['education'] as String?) ?? 'Verified Student Account',
          registeredAt: (data['registeredAt'] as String?)?.split('T').first ?? 'Active',
          isPro: planOverrides[norm] ?? false,
        );
      }
    } catch (_) {}

    // 4. Include current student profile if not an admin email
    final current = _userService.profile;
    final currEmail = current.email.trim().toLowerCase();
    if (currEmail.isNotEmpty && !UserService.adminEmails.contains(currEmail)) {
      byEmail[currEmail] = _StudentRecord(
        email: currEmail,
        name: current.name.isNotEmpty ? current.name : currEmail.split('@').first,
        details: current.academicLevelString,
        registeredAt: 'Active Session',
        isPro: planOverrides[currEmail] ?? false,
      );
    }

    if (!mounted) return;
    setState(() {
      _students = byEmail.values.toList()
        ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
      _isLoadingStudents = false;
    });
  }

  Future<void> _toggleStudentPlan(_StudentRecord student) async {
    final nextPro = !student.isPro;
    setState(() => student.isPro = nextPro);

    try {
      final prefs = await SharedPreferences.getInstance();
      final Map<String, bool> map = {};
      for (final s in _students) {
        map[s.email] = s.isPro;
      }
      await prefs.setString('admin_student_plans', jsonEncode(map));
    } catch (_) {}

    bool cloudSynced = true;
    try {
      await FirebaseFirestore.instance
          .collection('student_plans')
          .doc(student.email)
          .set({
        'email': student.email,
        'isPro': nextPro,
        'updatedAt': DateTime.now().toIso8601String(),
      }).timeout(const Duration(seconds: 4));
    } catch (e) {
      cloudSynced = false;
      debugPrint('Failed to sync student plan to Firestore: $e');
    }

    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          cloudSynced
              ? '${student.name} switched to ${nextPro ? "Pro / Extended Quota" : "Free Plan"}.'
              : '${student.name} updated locally (offline: cloud sync pending).',
        ),
        backgroundColor: nextPro ? const Color(0xFF0B6B4F) : const Color(0xFF33403B),
      ),
    );
  }

  Future<void> _saveFreePlanLimits() async {
    setState(() => _isSavingPlan = true);
    await _quotaService.updatePlanLimits(
      dailyAiLimit: _aiLimit,
      dailyDocLimit: _docLimit,
      maxFileSizeMb: _fileSizeMb,
    );
    if (!mounted) return;
    setState(() => _isSavingPlan = false);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          'Free Plan updated: $_aiLimit AI/day, $_docLimit Docs/day, ${_fileSizeMb}MB max.',
        ),
        backgroundColor: const Color(0xFF0B6B4F),
      ),
    );
  }

  void _confirmLogout() {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Text('Sign Out Admin?'),
        content: const Text('You will be returned to the Learnozi login screen.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () async {
              Navigator.of(ctx).pop();
              await AuthService().signOut();
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFEF4444),
              foregroundColor: Colors.white,
            ),
            child: const Text('Sign Out'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isAdmin = _userService.isAdminAccount;

    return Scaffold(
      backgroundColor: const Color(0xFFF4F5F2),
      appBar: AppBar(
        backgroundColor: AppColors.ink,
        foregroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        automaticallyImplyLeading: !widget.isStandaloneDashboard,
        title: const Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Admin Control Center',
              style: TextStyle(
                fontFamily: 'SpaceGrotesk',
                fontSize: 18,
                fontWeight: FontWeight.w600,
                color: Colors.white,
              ),
            ),
            Text(
              'Manage Free Plan, Students & System',
              style: TextStyle(fontSize: 11, color: Color(0xFFB7C2BD)),
            ),
          ],
        ),
        actions: [
          Container(
            margin: const EdgeInsets.symmetric(vertical: 12),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(
              color: isAdmin ? AppColors.lime : const Color(0xFFEF4444),
              borderRadius: BorderRadius.circular(20),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  isAdmin ? Icons.verified_user_rounded : Icons.lock_rounded,
                  size: 14,
                  color: isAdmin ? AppColors.ink : Colors.white,
                ),
                const SizedBox(width: 4),
                Text(
                  isAdmin ? 'ADMIN' : 'RESTRICTED',
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w800,
                    color: isAdmin ? AppColors.ink : Colors.white,
                  ),
                ),
              ],
            ),
          ),
          if (widget.isStandaloneDashboard)
            IconButton(
              tooltip: 'Sign Out',
              onPressed: _confirmLogout,
              icon: const Icon(Icons.logout_rounded, color: Colors.white),
            )
          else
            const SizedBox(width: 8),
        ],
        bottom: isAdmin
            ? TabBar(
                controller: _tabController,
                indicatorColor: AppColors.lime,
                indicatorWeight: 3,
                labelColor: AppColors.lime,
                unselectedLabelColor: const Color(0xFFB7C2BD),
                labelStyle: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
                tabs: const [
                  Tab(text: 'Overview & Plan'),
                  Tab(text: 'Students & Data'),
                  Tab(text: 'Moderation'),
                ],
              )
            : null,
      ),
      body: !isAdmin
          ? _buildRestrictedView()
          : TabBarView(
              controller: _tabController,
              children: [
                _buildOverviewAndPlanTab(),
                _buildStudentsTab(),
                _buildModerationTab(),
              ],
            ),
    );
  }

  Widget _buildRestrictedView() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(Icons.gpp_bad_rounded, size: 64, color: Color(0xFFEF4444)),
            const SizedBox(height: 16),
            const Text(
              'Access Restricted: Admin Only',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w800,
                color: Color(0xFF0F1A16),
              ),
            ),
            const SizedBox(height: 8),
            const Text(
              'Only authorised administrator accounts can access the Admin Control Center.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 13, color: Color(0xFF5B6762)),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildOverviewAndPlanTab() {
    final docs = _docService.documents;
    final totalBytes = docs.fold<int>(0, (acc, d) => acc + d.byteSize);
    final storageMb = (totalBytes / (1024 * 1024)).toStringAsFixed(2);
    final quizAttempts = QuizService().pastAttempts.length;
    final aiUsedToday =
        QuotaService.maxDailyAiRequests - _quotaService.remainingAiRequests;

    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: _buildAdminKpi(
                  'Students',
                  '${_students.length}',
                  'Registered accounts',
                  const Color(0xFF0B6B4F),
                  Icons.people_alt_rounded,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _buildAdminKpi(
                  'Quiz Attempts',
                  '$quizAttempts',
                  'Saved evaluations',
                  const Color(0xFF2563EB),
                  Icons.quiz_rounded,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: _buildAdminKpi(
                  'Uploaded Docs',
                  '${docs.length}',
                  'Storage: $storageMb MB',
                  const Color(0xFF0B6B4F),
                  Icons.folder_copy_rounded,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _buildAdminKpi(
                  'AI Usage Today',
                  '$aiUsedToday / ${QuotaService.maxDailyAiRequests}',
                  'Current daily cap',
                  const Color(0xFFD97706),
                  Icons.bolt_rounded,
                ),
              ),
            ],
          ),
          const SizedBox(height: 20),

          // Free Plan Quota Control Card
          Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: const Color(0xFFE3E6E1)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: AppColors.lime.withValues(alpha: 0.35),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: const Icon(Icons.tune_rounded, color: AppColors.ink, size: 20),
                    ),
                    const SizedBox(width: 10),
                    const Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Free Plan Quota Limits',
                            style: TextStyle(
                              fontSize: 15.5,
                              fontWeight: FontWeight.w800,
                              color: Color(0xFF0F1A16),
                            ),
                          ),
                          Text(
                            'Control what every Free-tier student can use daily',
                            style: TextStyle(fontSize: 11.5, color: Color(0xFF5B6762)),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                _buildLimitSlider(
                  label: 'Daily AI Tutor Requests',
                  valueText: '$_aiLimit requests/day',
                  value: _aiLimit.toDouble(),
                  min: 5,
                  max: 100,
                  divisions: 19,
                  onChanged: (v) => setState(() => _aiLimit = v.round()),
                ),
                const SizedBox(height: 10),
                _buildLimitSlider(
                  label: 'Daily PDF / Document Uploads',
                  valueText: '$_docLimit docs/day',
                  value: _docLimit.toDouble(),
                  min: 1,
                  max: 25,
                  divisions: 24,
                  onChanged: (v) => setState(() => _docLimit = v.round()),
                ),
                const SizedBox(height: 10),
                _buildLimitSlider(
                  label: 'Max File Upload Size',
                  valueText: '$_fileSizeMb MB',
                  value: _fileSizeMb.toDouble(),
                  min: 2,
                  max: 25,
                  divisions: 23,
                  onChanged: (v) => setState(() => _fileSizeMb = v.round()),
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    Expanded(
                      child: ElevatedButton.icon(
                        onPressed: _isSavingPlan ? null : _saveFreePlanLimits,
                        icon: const Icon(Icons.save_rounded, size: 18),
                        label: Text(
                          _isSavingPlan ? 'Saving...' : 'Apply Free Plan',
                          overflow: TextOverflow.ellipsis,
                        ),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppColors.ink,
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(vertical: 13),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    OutlinedButton(
                      onPressed: () {
                        _quotaService.resetTodayUsage();
                        setState(() {});
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text('Today\'s quota counters reset.')),
                        );
                      },
                      style: OutlinedButton.styleFrom(
                        foregroundColor: const Color(0xFF0B6B4F),
                        side: const BorderSide(color: Color(0xFF0B6B4F)),
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                      child: const Text('Reset Usage'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildLimitSlider({
    required String label,
    required String valueText,
    required double value,
    required double min,
    required double max,
    required int divisions,
    required ValueChanged<double> onChanged,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Flexible(
              child: Text(
                label,
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: Color(0xFF15211C),
                ),
              ),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: const Color(0xFFE8F5E9),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(
                valueText,
                style: const TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                  color: Color(0xFF0B6B4F),
                ),
              ),
            ),
          ],
        ),
        Slider(
          value: value.clamp(min, max),
          min: min,
          max: max,
          divisions: divisions,
          activeColor: const Color(0xFF0B6B4F),
          onChanged: onChanged,
        ),
      ],
    );
  }

  Widget _buildStudentsTab() {
    final filtered = _students.where((s) {
      if (_searchQuery.isEmpty) return true;
      final q = _searchQuery.toLowerCase();
      return s.name.toLowerCase().contains(q) ||
          s.email.toLowerCase().contains(q) ||
          s.details.toLowerCase().contains(q);
    }).toList();

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _searchController,
                  onChanged: (v) => setState(() => _searchQuery = v),
                  decoration: InputDecoration(
                    hintText: 'Search student name or email...',
                    prefixIcon: const Icon(Icons.search_rounded, size: 20),
                    filled: true,
                    fillColor: Colors.white,
                    contentPadding: const EdgeInsets.symmetric(vertical: 0, horizontal: 14),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: const BorderSide(color: Color(0xFFE3E6E1)),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: const BorderSide(color: Color(0xFFE3E6E1)),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              IconButton.filled(
                onPressed: _loadStudentsData,
                style: IconButton.styleFrom(backgroundColor: AppColors.ink),
                icon: const Icon(Icons.refresh_rounded, color: Colors.white),
                tooltip: 'Refresh Students',
              ),
            ],
          ),
        ),
        Expanded(
          child: _isLoadingStudents
              ? const Center(child: CircularProgressIndicator())
              : filtered.isEmpty
                  ? const Center(
                      child: Padding(
                        padding: EdgeInsets.all(24),
                        child: Text(
                          'No registered students found yet.',
                          style: TextStyle(color: Color(0xFF5B6762)),
                        ),
                      ),
                    )
                  : ListView.builder(
                      padding: const EdgeInsets.fromLTRB(16, 6, 16, 20),
                      itemCount: filtered.length,
                      itemBuilder: (context, index) {
                        final student = filtered[index];
                        return Container(
                          margin: const EdgeInsets.only(bottom: 10),
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(color: const Color(0xFFE3E6E1)),
                          ),
                          child: Row(
                            children: [
                              CircleAvatar(
                                backgroundColor: student.isPro
                                    ? const Color(0xFF0B6B4F)
                                    : const Color(0xFFEEF0EC),
                                child: Text(
                                  student.name.isNotEmpty
                                      ? student.name[0].toUpperCase()
                                      : 'S',
                                  style: TextStyle(
                                    fontWeight: FontWeight.bold,
                                    color: student.isPro ? Colors.white : AppColors.ink,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      student.name,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w700,
                                        fontSize: 14,
                                        color: Color(0xFF0F1A16),
                                      ),
                                    ),
                                    Text(
                                      student.email,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontSize: 12,
                                        color: Color(0xFF5B6762),
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      student.details,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontSize: 11,
                                        color: Color(0xFF0B6B4F),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 8),
                              InkWell(
                                borderRadius: BorderRadius.circular(10),
                                onTap: () => _toggleStudentPlan(student),
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 6,
                                  ),
                                  decoration: BoxDecoration(
                                    color: student.isPro
                                        ? AppColors.lime
                                        : const Color(0xFFEEF0EC),
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                  child: Text(
                                    student.isPro ? 'PRO PLAN' : 'FREE PLAN',
                                    style: const TextStyle(
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.w800,
                                      color: AppColors.ink,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
        ),
      ],
    );
  }

  Widget _buildModerationTab() {
    final flaggedPosts = _communityService.flaggedPosts;
    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Icon(Icons.flag_rounded, color: Color(0xFFEF4444), size: 20),
              const SizedBox(width: 8),
              Text(
                'Flagged Posts (${flaggedPosts.length})',
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                  color: Color(0xFF0F1A16),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (flaggedPosts.isEmpty)
            Container(
              padding: const EdgeInsets.all(24),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: const Color(0xFFE3E6E1)),
              ),
              child: const Column(
                children: [
                  Icon(Icons.verified_rounded, color: Color(0xFF10B981), size: 36),
                  SizedBox(height: 8),
                  Text(
                    'All Clear! No flagged content pending review.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: Color(0xFF5B6762), fontSize: 13),
                  ),
                ],
              ),
            )
          else
            ...flaggedPosts.map(
              (post) => Container(
                margin: const EdgeInsets.only(bottom: 12),
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: const Color(0xFFEF4444).withValues(alpha: 0.3),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      post.title,
                      style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      post.content,
                      style: const TextStyle(fontSize: 12.5, color: Color(0xFF33403B)),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton(
                            onPressed: () {
                              _communityService.adminDismissFlags(post.id);
                              setState(() {});
                            },
                            child: const Text('Dismiss'),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: ElevatedButton(
                            onPressed: () {
                              _communityService.adminHidePost(post.id);
                              setState(() {});
                            },
                            style: ElevatedButton.styleFrom(
                              backgroundColor: const Color(0xFFEF4444),
                              foregroundColor: Colors.white,
                            ),
                            child: const Text('Hide Post'),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildAdminKpi(
    String label,
    String val,
    String sub,
    Color color,
    IconData icon,
  ) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0xFFE3E6E1)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: color, size: 22),
          const SizedBox(height: 10),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              val,
              style: TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.w800,
                color: color,
              ),
            ),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontWeight: FontWeight.bold,
              fontSize: 12.5,
              color: Color(0xFF0F1A16),
            ),
          ),
          Text(
            sub,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 10.5, color: Color(0xFF5B6762)),
          ),
        ],
      ),
    );
  }
}
