import 'package:flutter/material.dart';
import '../services/community_service.dart';
import '../services/user_service.dart';
import '../services/document_service.dart';
import '../services/quiz_service.dart';
import '../services/quota_service.dart';

class AdminPanelScreen extends StatefulWidget {
  const AdminPanelScreen({super.key});

  @override
  State<AdminPanelScreen> createState() => _AdminPanelScreenState();
}

class _AdminPanelScreenState extends State<AdminPanelScreen> {
  final _communityService = CommunityService();
  final _userService = UserService();
  final _docService = DocumentService();

  @override
  Widget build(BuildContext context) {
    final isAdmin = _userService.isAdminAccount;
    final flaggedPosts = _communityService.flaggedPosts;
    final docs = _docService.documents;
    final totalBytes = docs.fold<int>(0, (sum, d) => sum + d.byteSize);
    final storageMb = (totalBytes / (1024 * 1024)).toStringAsFixed(2);
    final quizAttempts = QuizService().pastAttempts.length;
    final aiUsedToday =
        QuotaService.maxDailyAiRequests - QuotaService().remainingAiRequests;

    return Scaffold(
      backgroundColor: const Color(0xFFF4F5F2),
      appBar: AppBar(
        backgroundColor: const Color(0xFFF4F5F2),
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        title: const Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Administrator Panel',
              style: TextStyle(fontFamily: 'SpaceGrotesk', fontSize: 20, fontWeight: FontWeight.w500, color: Color(0xFF0F1A16)),
            ),
            Text(
              'System stats, compliance & community moderation',
              style: TextStyle(fontSize: 11, color: Color(0xFF5B6762)),
            ),
          ],
        ),
        actions: [
          // Read-only role badge (role comes from the admin email allowlist)
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: Row(
              children: [
                Icon(
                  isAdmin ? Icons.verified_user_rounded : Icons.person_rounded,
                  size: 16,
                  color: isAdmin ? const Color(0xFF10B981) : const Color(0xFFEF4444),
                ),
                const SizedBox(width: 4),
                Text(
                  isAdmin ? 'Role: ADMIN' : 'Role: STUDENT',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.bold,
                    color: isAdmin ? const Color(0xFF10B981) : const Color(0xFFEF4444),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
      body: !isAdmin
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const Icon(Icons.gpp_bad_rounded, size: 64, color: Color(0xFFEF4444)),
                    const SizedBox(height: 16),
                    const Text(
                      'Access Restricted: Admin Only',
                      style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: Color(0xFF0F1A16)),
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      'This panel is protected by Admin role policy. Only authorised admin accounts can open it.',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 13, color: Color(0xFF5B6762)),
                    ),
                  ],
                ),
              ),
            )
          : SingleChildScrollView(
              padding: const EdgeInsets.all(18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // KPI Stat Cards (Section H SQL query emulation)
                  Row(
                    children: [
                      Expanded(
                        child: _buildAdminKpi(
                          'Quiz Attempts',
                          '$quizAttempts',
                          'Saved quiz history',
                          const Color(0xFF0B6B4F),
                          Icons.people_alt_rounded,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: _buildAdminKpi(
                          'Uploaded Docs',
                          '${docs.length}',
                          'Storage: $storageMb MB',
                          const Color(0xFF059669),
                          Icons.folder_shared_rounded,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: _buildAdminKpi(
                          'AI Requests Today',
                          '$aiUsedToday / ${QuotaService.maxDailyAiRequests}',
                          'Daily free-tier limit',
                          const Color(0xFF0B6B4F),
                          Icons.auto_awesome_rounded,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: _buildAdminKpi(
                          'Flagged Reports',
                          '${flaggedPosts.length}',
                          flaggedPosts.isEmpty ? 'All clear' : 'Action required',
                          flaggedPosts.isEmpty ? const Color(0xFF10B981) : const Color(0xFFEF4444),
                          Icons.report_problem_rounded,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 26),

                  // Section Title: Moderation Queue
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text(
                        'Flagged Community Posts Queue',
                        style: TextStyle(fontFamily: 'SpaceGrotesk', fontWeight: FontWeight.w500, fontSize: 17, color: Color(0xFF0F1A16)),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color: const Color(0xFFFEF2F2),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(
                          '${flaggedPosts.length} Pending',
                          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 11, color: Color(0xFFEF4444)),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),

                  if (flaggedPosts.isEmpty)
                    Container(
                      padding: const EdgeInsets.all(20),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: const Color(0xFFE3E6E1)),
                      ),
                      child: const Row(
                        children: [
                          Icon(Icons.check_circle_rounded, color: Color(0xFF10B981)),
                          SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              'No inappropriate content reported. Community discussions are clean.',
                              style: TextStyle(fontSize: 13, color: Color(0xFF33403B)),
                            ),
                          ),
                        ],
                      ),
                    )
                  else
                    ...flaggedPosts.map((post) => _buildFlaggedPostCard(post)),
                ],
              ),
            ),
    );
  }

  Widget _buildAdminKpi(String title, String val, String sub, Color color, IconData icon) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0xFFE3E6E1)),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF0F1A16).withValues(alpha: 0.0),
            blurRadius: 8,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(title, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Color(0xFF5B6762))),
              Icon(icon, size: 18, color: color),
            ],
          ),
          const SizedBox(height: 8),
          Text(val, style: TextStyle(fontWeight: FontWeight.w900, fontSize: 20, color: color)),
          const SizedBox(height: 2),
          Text(sub, style: const TextStyle(fontSize: 10.5, color: Color(0xFF8A9590))),
        ],
      ),
    );
  }

  Widget _buildFlaggedPostCard(dynamic post) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFFECACA)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Author: ${post.authorName}',
                style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12.5, color: Color(0xFF0F1A16)),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: const Color(0xFFFEF2F2),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  '${post.flagsCount} Flags',
                  style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Color(0xFFEF4444)),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            post.title,
            style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14, color: Color(0xFF0F1A16)),
          ),
          const SizedBox(height: 4),
          Text(
            post.content,
            style: const TextStyle(fontSize: 12.5, color: Color(0xFF4A5752)),
          ),
          const SizedBox(height: 12),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              OutlinedButton(
                onPressed: () {
                  setState(() {
                    _communityService.adminDismissFlags(post.id);
                  });
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Flags dismissed. Post kept visible.')),
                  );
                },
                style: OutlinedButton.styleFrom(
                  foregroundColor: const Color(0xFF5B6762),
                  side: const BorderSide(color: Color(0xFFC9CEC7)),
                ),
                child: const Text('Dismiss Flags', style: TextStyle(fontSize: 12)),
              ),
              const SizedBox(width: 8),
              ElevatedButton(
                onPressed: () {
                  setState(() {
                    _communityService.adminHidePost(post.id);
                  });
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Post hidden and removed from community feed.')),
                  );
                },
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFFEF4444),
                  foregroundColor: Colors.white,
                ),
                child: const Text('Hide Post', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
