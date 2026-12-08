import 'package:flutter/foundation.dart';
import '../models/study_plan_model.dart';
import 'storage_service.dart';
import 'user_service.dart';

class StudyPlannerService extends ChangeNotifier {
  static final StudyPlannerService _instance = StudyPlannerService._internal();
  factory StudyPlannerService() => _instance;
  StudyPlannerService._internal() {
    _initSamplePlan();
  }

  static const String _storageKey = 'study_planner_data';
  final List<StudyPlan> _plans = [];
  List<StudyPlan> get plans => List.unmodifiable(_plans);

  List<StudyTask> get activeMilestones =>
      _plans.expand((p) => p.tasks).where((t) => !t.isCompleted).toList();

  final List<FocusSession> _focusSessions = [];
  List<FocusSession> get focusSessions => List.unmodifiable(_focusSessions);

  Future<void> loadFromStorage() async {
    try {
      final raw = await StorageService().loadJson(_storageKey);
      if (raw is Map) {
        final plansRaw = raw['plans'];
        final sessionsRaw = raw['focusSessions'];
        if (plansRaw is List) {
          _plans
            ..clear()
            ..addAll(plansRaw
                .whereType<Map>()
                .map((p) => StudyPlan.fromJson(Map<String, dynamic>.from(p))));
        }
        if (sessionsRaw is List) {
          _focusSessions
            ..clear()
            ..addAll(sessionsRaw
                .whereType<Map>()
                .map((s) => FocusSession.fromJson(Map<String, dynamic>.from(s))));
        }
      } else {
        _plans.clear();
        _focusSessions.clear();
        _initSamplePlan();
      }
    } catch (e) {
      debugPrint('Failed to load study planner: $e');
      _plans.clear();
      _focusSessions.clear();
      _initSamplePlan();
    }
    notifyListeners();
  }

  void resetToDefaults() {
    _plans.clear();
    _focusSessions.clear();
    _initSamplePlan();
    notifyListeners();
  }

  void _persist() {
    StorageService().saveJson(_storageKey, {
      'plans': _plans.map((p) => p.toJson()).toList(),
      'focusSessions': _focusSessions.map((s) => s.toJson()).toList(),
    });
  }

  int get totalFocusMinutesLogged =>
      _focusSessions.fold(0, (sum, item) => sum + item.durationMinutes);

  void _initSamplePlan() {
    final now = DateTime.now();
    _plans.add(
      StudyPlan(
        id: 'plan_1',
        subject: 'Physics (Board / Entry Test)',
        examDate: now.add(const Duration(days: 28)),
        dailyMinutes: 60,
        tasks: [
          StudyTask(
            id: 't1',
            title: 'Revise Angular Momentum & Torque derivations',
            subject: 'Physics',
            dueDate: now,
            minutesEstimated: 30,
            isCompleted: true,
          ),
          StudyTask(
            id: 't2',
            title: 'Attempt 10 MCQs on Work & Energy',
            subject: 'Physics',
            dueDate: now,
            minutesEstimated: 25,
            isCompleted: false,
          ),
          StudyTask(
            id: 't3',
            title: 'Review Chapter 6 Fluid Dynamics past papers',
            subject: 'Physics',
            dueDate: now.add(const Duration(days: 2)),
            minutesEstimated: 45,
            isCompleted: false,
          ),
          StudyTask(
            id: 't4',
            title: 'Milestone Mock Exam: Mechanics & Thermodynamics',
            subject: 'Physics',
            dueDate: now.add(const Duration(days: 7)),
            minutesEstimated: 60,
            isCompleted: false,
          ),
        ],
      ),
    );

    _plans.add(
      StudyPlan(
        id: 'plan_2',
        subject: 'Computer Science (Data Structures)',
        examDate: now.add(const Duration(days: 14)),
        dailyMinutes: 45,
        tasks: [
          StudyTask(
            id: 't5',
            title: 'Implement Binary Search & Bubble Sort in code',
            subject: 'Computer Science',
            dueDate: now,
            minutesEstimated: 40,
            isCompleted: true,
          ),
          StudyTask(
            id: 't6',
            title: 'Solve recursion stack trace problems',
            subject: 'Computer Science',
            dueDate: now.add(const Duration(days: 1)),
            minutesEstimated: 35,
            isCompleted: false,
          ),
        ],
      ),
    );

    // Initial focus sessions
    _focusSessions.addAll([
      FocusSession(
        id: 'fs_1',
        subject: 'Physics',
        durationMinutes: 25,
        timestamp: now.subtract(const Duration(hours: 3)),
      ),
      FocusSession(
        id: 'fs_2',
        subject: 'Computer Science',
        durationMinutes: 25,
        timestamp: now.subtract(const Duration(days: 1)),
      ),
      FocusSession(
        id: 'fs_3',
        subject: 'Physics',
        durationMinutes: 25,
        timestamp: now.subtract(const Duration(days: 2)),
      ),
    ]);
  }

  void toggleTaskCompletion(String planId, String taskId) {
    for (final plan in _plans) {
      if (plan.id == planId) {
        for (final task in plan.tasks) {
          if (task.id == taskId) {
            task.isCompleted = !task.isCompleted;
            if (task.isCompleted) {
              UserService().incrementStreak();
            }
            _persist();
            notifyListeners();
            return;
          }
        }
      }
    }
  }

  void createStudyPlan({
    required String subject,
    required DateTime examDate,
    required int dailyMinutes,
  }) {
    final now = DateTime.now();
    final totalDays = examDate.difference(now).inDays.clamp(1, 365);
    final firstDayOffset = totalDays <= 1 ? 0 : 1;
    final midDayOffset = totalDays <= 2 ? firstDayOffset : (totalDays / 2).round().clamp(1, totalDays - 1);
    final finalDueDate = examDate.isAfter(now.add(const Duration(days: 1)))
        ? examDate.subtract(const Duration(days: 1))
        : examDate;
    final tasks = <StudyTask>[];

    tasks.add(
      StudyTask(
        id: 't_${now.millisecondsSinceEpoch}_1',
        title: 'Core syllabus review & chapter breakdown',
        subject: subject,
        dueDate: now.add(Duration(days: firstDayOffset)),
        minutesEstimated: dailyMinutes,
      ),
    );
    tasks.add(
      StudyTask(
        id: 't_${now.millisecondsSinceEpoch}_2',
        title: 'High-frequency exam questions practice',
        subject: subject,
        dueDate: now.add(Duration(days: midDayOffset)),
        minutesEstimated: dailyMinutes,
      ),
    );
    tasks.add(
      StudyTask(
        id: 't_${now.millisecondsSinceEpoch}_3',
        title: 'Final comprehensive mock exam & revision',
        subject: subject,
        dueDate: finalDueDate,
        minutesEstimated: dailyMinutes * 2,
      ),
    );

    _plans.add(
      StudyPlan(
        id: 'plan_${DateTime.now().millisecondsSinceEpoch}',
        subject: subject,
        examDate: examDate,
        dailyMinutes: dailyMinutes,
        tasks: tasks,
      ),
    );
    _persist();
    notifyListeners();
  }

  void logFocusSession({
    required String subject,
    required int durationMinutes,
  }) {
    _focusSessions.insert(
      0,
      FocusSession(
        id: 'fs_${DateTime.now().millisecondsSinceEpoch}',
        subject: subject,
        durationMinutes: durationMinutes,
        timestamp: DateTime.now(),
      ),
    );

    // Productivity streak & badge unlock (FR-08, FR-15)
    UserService().incrementStreak();
    if (_focusSessions.length >= 5) {
      UserService().unlockBadge('focus_scholar');
    }

    _persist();
    notifyListeners();
  }
}
