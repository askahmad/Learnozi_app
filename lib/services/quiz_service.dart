import 'dart:convert';
import 'package:flutter/foundation.dart';
import '../models/quiz_model.dart';
import 'adaptive_service.dart';
import 'gemini_client.dart';
import 'quota_service.dart';
import 'storage_service.dart';
import 'user_service.dart';

class QuizService extends ChangeNotifier {
  static final QuizService _instance = QuizService._internal();
  factory QuizService() => _instance;
  QuizService._internal() {
    _initHistory();
  }

  static const String _storageKey = 'quiz_attempts';
  final List<QuizAttempt> _pastAttempts = [];
  List<QuizAttempt> get pastAttempts => List.unmodifiable(_pastAttempts);

  Future<void> loadFromStorage() async {
    final raw = await StorageService().loadJson(_storageKey);
    if (raw is List && raw.isNotEmpty) {
      _pastAttempts
        ..clear()
        ..addAll(raw.map((a) => QuizAttempt.fromJson(Map<String, dynamic>.from(a))));
      notifyListeners();
    }
  }

  void _persist() {
    StorageService().saveJson(
      _storageKey,
      _pastAttempts.map((a) => a.toJson()).toList(),
    );
  }

  void _initHistory() {
    _pastAttempts.add(
      QuizAttempt(
        id: 'attempt_demo_1',
        title: 'Physics Mechanics Practice',
        subject: 'Physics',
        topic: 'Rotational Motion',
        questions: [
          QuizQuestion(
            id: 'q1',
            type: QuestionType.mcq,
            question: 'What is the rotational analogue of mass in linear mechanics?',
            options: ['A) Angular velocity', 'B) Moment of Inertia', 'C) Torque', 'D) Centripetal force'],
            correctAnswer: 'B) Moment of Inertia',
            explanation: 'Moment of inertia (I = m*r^2) resists angular acceleration, just like mass resists linear acceleration.',
            topicTag: 'Rotational Motion',
            studentAnswer: 'B) Moment of Inertia',
            score: 1.0,
            aiFeedback: 'Perfect!',
          ),
          QuizQuestion(
            id: 'q2',
            type: QuestionType.short,
            question: 'State the law of conservation of angular momentum.',
            correctAnswer: 'If no net external torque acts on a system, total angular momentum remains constant (I1*w1 = I2*w2).',
            explanation: 'Requires absence of external torque.',
            topicTag: 'Rotational Motion',
            studentAnswer: 'Total angular momentum is constant when torque is zero.',
            score: 0.9,
            aiFeedback: 'Accurate and concise explanation.',
          ),
        ],
        timestamp: DateTime.now().subtract(const Duration(days: 1)),
        isTerminated: false,
        scorePercent: 95.0,
      ),
    );
  }

  /// Generates questions using Gemini API or Free AI Engine (FR-04)
  Future<List<QuizQuestion>> generateQuiz({
    required String topic,
    required String subject,
    required String studentLevel,
    required String quizType, // 'mcq', 'short', 'long', 'mixed'
    int count = 5,
    List<String> weakTopics = const [],
    String? documentContext,
  }) async {
    if (!QuotaService().canMakeAiRequest()) {
      throw Exception('Daily AI request limit reached. Resets at midnight.');
    }

    final normalizedType = quizType.trim().toLowerCase();
    final weakTopicClause = weakTopics.isNotEmpty
        ? 'Give extra focus and attention to these identified weak topics: ${weakTopics.join(', ')}.'
        : '';

    final docClause = (documentContext != null && documentContext.trim().isNotEmpty)
        ? '\nBase every question strictly on this attached study document:\n"""\n${documentContext.length > 3500 ? documentContext.substring(0, 3500) : documentContext}\n"""\n'
        : '';

    String strictFormatRule;
    String schemaExample;
    if (normalizedType == 'mcq') {
      strictFormatRule =
          'STRICT FORMAT RULE: Generate ONLY Multiple-Choice Questions (MCQs). Every single question MUST have "type": "mcq" and exactly 4 options ["A) ...", "B) ...", "C) ...", "D) ..."]. Do NOT include any short or long written questions.';
      schemaExample = '''
    {
      "type": "mcq",
      "question": "Question text here?",
      "options": ["A) ...", "B) ...", "C) ...", "D) ..."],
      "answer": "A) ...",
      "explanation": "Why this option is correct.",
      "topic_tag": "Specific sub-topic"
    }''';
    } else if (normalizedType == 'short') {
      strictFormatRule =
          'STRICT FORMAT RULE: Generate ONLY Short-Answer Questions (concise 2-3 sentence exam answers). Every single question MUST have "type": "short" and "options": []. Do NOT include any MCQs or long questions.';
      schemaExample = '''
    {
      "type": "short",
      "question": "Define and briefly explain ...?",
      "options": [],
      "answer": "Concise 2-3 sentence ideal exam answer.",
      "explanation": "Key grading rubric points.",
      "topic_tag": "Specific sub-topic"
    }''';
    } else if (normalizedType == 'long') {
      strictFormatRule =
          'STRICT FORMAT RULE: Generate ONLY Long-Answer / Descriptive Exam Questions (detailed structured analytical answers). Every single question MUST have "type": "long" and "options": []. Do NOT include any MCQs or short questions.';
      schemaExample = '''
    {
      "type": "long",
      "question": "Explain in detail the working, derivation/principles, and applications of ...?",
      "options": [],
      "answer": "Comprehensive multi-point model answer covering definition, mechanism, example, and conclusion.",
      "explanation": "Full marks rubric breakdown.",
      "topic_tag": "Specific sub-topic"
    }''';
    } else {
      strictFormatRule =
          'STRICT FORMAT RULE: Generate a Mixed Exam containing a combination of Multiple-Choice ("mcq" with 4 options), Short-Answer ("short" with "options": []), and Long-Answer ("long" with "options": []) questions.';
      schemaExample = '''
    {
      "type": "mcq",
      "question": "MCQ text?",
      "options": ["A) ...", "B) ...", "C) ...", "D) ..."],
      "answer": "A) ...",
      "explanation": "Explanation.",
      "topic_tag": "Sub-topic"
    },
    {
      "type": "short",
      "question": "Short question text?",
      "options": [],
      "answer": "Concise 2-3 sentence model answer.",
      "explanation": "Key rubric.",
      "topic_tag": "Sub-topic"
    },
    {
      "type": "long",
      "question": "Detailed long question text?",
      "options": [],
      "answer": "Comprehensive model answer.",
      "explanation": "Full rubric.",
      "topic_tag": "Sub-topic"
    }''';
    }

    final prompt = '''
Create $count exam preparation questions on "$topic" (Subject: $subject) for $studentLevel students in Pakistan.
$strictFormatRule
$weakTopicClause
$docClause
Return ONLY valid JSON matching this exact structure:
{
  "questions": [
$schemaExample
  ]
}
''';

    // 1. Tier 1: Google Gemini (via shared GeminiClient)
    try {
      final rawText = await GeminiClient.generateContent(
        contents: [
          {
            'role': 'user',
            'parts': [
              {'text': prompt}
            ],
          }
        ],
        temperature: 0.3,
        jsonMode: true,
        timeout: const Duration(seconds: 5),
      );

      if (rawText != null && rawText.isNotEmpty) {
        final parsed = jsonDecode(GeminiClient.stripMarkdownFences(rawText));
        final questionsJson = parsed['questions'] as List?;
        if (questionsJson != null && questionsJson.isNotEmpty) {
          final enforced = _enforceQuizType(
            questionsJson.map((q) => QuizQuestion.fromJson(q)).toList(),
            normalizedType,
          );
          if (enforced.isNotEmpty) {
            QuotaService().consumeAiRequest();
            return enforced;
          }
        }
      }
    } catch (e) {
      debugPrint('Gemini quiz generation error: $e');
    }

    // 2. Tier 2: Free Open AI Engine (Allows real quiz generation for ANY course without API key)
    try {
      final freeQuestions = await _generateFreeAiQuizQuestions(
        topic: topic,
        subject: subject,
        studentLevel: studentLevel,
        quizType: normalizedType,
        count: count,
        prompt: prompt,
      );
      if (freeQuestions != null && freeQuestions.isNotEmpty) {
        final enforced = _enforceQuizType(freeQuestions, normalizedType);
        if (enforced.isNotEmpty) {
          QuotaService().consumeAiRequest();
          return enforced;
        }
      }
    } catch (e) {
      debugPrint('Free AI quiz generation error: $e');
    }

    // 3. Tier 3: Fallback offline mock quiz so students can test even when offline
    return _generateOfflineFallbackQuestions(topic, subject, normalizedType, count);
  }

  List<QuizQuestion> _enforceQuizType(List<QuizQuestion> list, String normalizedType) {
    if (normalizedType == 'mcq') {
      return list.where((q) => q.type == QuestionType.mcq && q.options.isNotEmpty).toList();
    } else if (normalizedType == 'short') {
      return list
          .where((q) => q.type != QuestionType.mcq || q.options.isEmpty)
          .map((q) => QuizQuestion(
                id: q.id,
                type: QuestionType.short,
                question: q.question,
                options: const [],
                correctAnswer: q.correctAnswer,
                explanation: q.explanation,
                topicTag: q.topicTag,
              ))
          .toList();
    } else if (normalizedType == 'long') {
      return list
          .where((q) => q.type != QuestionType.mcq || q.options.isEmpty)
          .map((q) => QuizQuestion(
                id: q.id,
                type: QuestionType.long,
                question: q.question,
                options: const [],
                correctAnswer: q.correctAnswer,
                explanation: q.explanation,
                topicTag: q.topicTag,
              ))
          .toList();
    }
    return list;
  }

  /// Free AI Quiz generator for zero-cost operation across any department
  Future<List<QuizQuestion>?> _generateFreeAiQuizQuestions({
    required String topic,
    required String subject,
    required String studentLevel,
    required String quizType,
    required int count,
    required String prompt,
  }) async {
    final cleanText = await GeminiClient.callFreeOpenAi(
      messages: [
        {
          'role': 'system',
          'content':
              'You are an academic exam generator. Return ONLY raw valid JSON with no markdown formatting or backticks.'
        },
        {'role': 'user', 'content': prompt},
      ],
      jsonMode: true,
    );

    if (cleanText != null && cleanText.isNotEmpty) {
      final parsed = jsonDecode(cleanText);
      final questionsJson = parsed['questions'] as List?;
      if (questionsJson != null && questionsJson.isNotEmpty) {
        return questionsJson.map((q) => QuizQuestion.fromJson(q)).toList();
      }
    }
    return null;
  }

  /// AI answer grader for short and long responses (FR-04)
  Future<Map<String, dynamic>> gradeWrittenAnswer({
    required String question,
    required String modelAnswer,
    required String studentAnswer,
  }) async {
    if (studentAnswer.trim().isEmpty) {
      return {'score': 0.0, 'feedback': 'No answer was provided.'};
    }

    final prompt = '''
Grade the student's answer based on the question and model answer.
Question: $question
Model answer: $modelAnswer
Student answer: $studentAnswer

Return ONLY valid JSON:
{
  "score": 0.85,
  "feedback": "One short sentence of constructive feedback."
}
Score must be a number between 0.0 and 1.0.
''';

    // Tier 1: Gemini
    try {
      final rawText = await GeminiClient.generateContent(
        contents: [
          {
            'role': 'user',
            'parts': [
              {'text': prompt}
            ],
          }
        ],
        temperature: 0.2,
        jsonMode: true,
        timeout: const Duration(seconds: 12),
      );
      if (rawText != null && rawText.isNotEmpty) {
        final parsed = jsonDecode(GeminiClient.stripMarkdownFences(rawText));
        return {
          'score': (parsed['score'] as num?)?.toDouble().clamp(0.0, 1.0) ?? 0.75,
          'feedback': parsed['feedback'] ?? 'Answer reviewed.',
        };
      }
    } catch (e) {
      debugPrint('Gemini grading error: $e');
    }

    // Tier 2: Free OpenAI-compatible grading
    try {
      final freeText = await GeminiClient.callFreeOpenAi(
        messages: [
          {
            'role': 'system',
            'content': 'You are a strict academic grader. Return ONLY valid JSON with score (0.0-1.0) and feedback.'
          },
          {'role': 'user', 'content': prompt},
        ],
        jsonMode: true,
      );
      if (freeText != null && freeText.isNotEmpty) {
        final parsed = jsonDecode(freeText);
        return {
          'score': (parsed['score'] as num?)?.toDouble().clamp(0.0, 1.0) ?? 0.75,
          'feedback': parsed['feedback'] ?? 'Answer reviewed.',
        };
      }
    } catch (e) {
      debugPrint('Free AI grading error: $e');
    }

    // Tier 3: Keyword overlap heuristic fallback (offline)
    final modelKeywords = modelAnswer
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9\s]'), '')
        .split(RegExp(r'\s+'))
        .where((w) => w.length > 3)
        .toSet();
    final studentLower = studentAnswer.toLowerCase();
    final matches = modelKeywords.where((k) => studentLower.contains(k)).length;
    final overlap = modelKeywords.isEmpty ? 0.5 : (matches / modelKeywords.length);
    final score = overlap.clamp(0.2, 0.95);
    return {
      'score': score,
      'feedback': score >= 0.7
          ? 'Good conceptual match with key syllabus terms.'
          : 'Missing several key terms from the model answer; review the core definition.',
    };
  }

  /// Record submitted attempt and update adaptive engine
  void saveQuizAttempt(QuizAttempt attempt) {
    _pastAttempts.insert(0, attempt);

    // Update Adaptive Learning Engine with results (FR-05)
    for (final q in attempt.questions) {
      AdaptiveService().recordQuestionResult(
        subject: attempt.subject,
        topic: q.topicTag.isNotEmpty ? q.topicTag : attempt.topic,
        isCorrect: q.isCorrect,
      );
    }

    // Unlock quiz achievement badges (FR-15)
    UserService().unlockBadge('quiz_apprentice');
    if (attempt.scorePercent >= 60.0) {
      UserService().unlockBadge('quiz_master');
    }

    _persist();
    notifyListeners();
  }

  List<QuizQuestion> _generateOfflineFallbackQuestions(
    String topic,
    String subject,
    String type,
    int count,
  ) {
    final list = <QuizQuestion>[];
    final lowerTopic = topic.toLowerCase();
    final lowerSubject = subject.toLowerCase();

    // 1. Subject/Topic Specific Question Banks
    if (lowerTopic.contains('rotation') || lowerTopic.contains('circular') || lowerSubject.contains('physic')) {
      list.addAll([
        QuizQuestion(
          id: 'fb_phys_1',
          type: QuestionType.mcq,
          question: 'What is the rotational analogue of mass in linear mechanics?',
          options: ['A) Angular Velocity', 'B) Moment of Inertia', 'C) Torque', 'D) Centripetal Force'],
          correctAnswer: 'B) Moment of Inertia',
          explanation: 'Moment of inertia (I = m*r^2) measures rotational inertia, analogous to mass in linear kinematics.',
          topicTag: topic,
        ),
        QuizQuestion(
          id: 'fb_phys_2',
          type: QuestionType.mcq,
          question: 'Which formula correctly relates linear velocity (v) to angular velocity (w)?',
          options: ['A) v = r * w', 'B) v = w / r', 'C) v = r^2 * w', 'D) v = w / r^2'],
          correctAnswer: 'A) v = r * w',
          explanation: 'Linear speed along the circular arc is the radius multiplied by angular velocity in radians/sec.',
          topicTag: topic,
        ),
        QuizQuestion(
          id: 'fb_phys_3',
          type: QuestionType.short,
          question: 'State the law of conservation of angular momentum.',
          correctAnswer: 'If no net external torque acts on a rotating system, its total angular momentum remains constant (I1*w1 = I2*w2).',
          explanation: 'Valid whenever net external torque is zero.',
          topicTag: topic,
        ),
        QuizQuestion(
          id: 'fb_phys_4',
          type: QuestionType.mcq,
          question: 'What is the SI unit of torque in standard rotational dynamics?',
          options: ['A) Joule (J)', 'B) Newton-meter (N m)', 'C) Watt (W)', 'D) Pascal (Pa)'],
          correctAnswer: 'B) Newton-meter (N m)',
          explanation: 'Torque tau = r x F, having the SI unit of Newton-meter (N m).',
          topicTag: topic,
        ),
        QuizQuestion(
          id: 'fb_phys_5',
          type: QuestionType.long,
          question: 'Derive the relationship between torque and angular acceleration (tau = I * alpha).',
          correctAnswer: 'For a point mass m at radius r, tangential force is F = m*a_t = m*(r*alpha). Multiplying by radius gives tau = r*F = m*r^2*alpha. Since I = m*r^2, tau = I*alpha.',
          explanation: 'Newton second law for rotational motion.',
          topicTag: topic,
        ),
      ]);
    } else if (lowerTopic.contains('tree') || lowerTopic.contains('data') || lowerSubject.contains('computer')) {
      list.addAll([
        QuizQuestion(
          id: 'fb_cs_1',
          type: QuestionType.mcq,
          question: 'What is the average-case time complexity of searching in a balanced Binary Search Tree?',
          options: ['A) O(1)', 'B) O(log n)', 'C) O(n)', 'D) O(n log n)'],
          correctAnswer: 'B) O(log n)',
          explanation: 'In balanced BSTs (like AVL or Red-Black), height is log2(n), yielding O(log n) search time.',
          topicTag: topic,
        ),
        QuizQuestion(
          id: 'fb_cs_2',
          type: QuestionType.mcq,
          question: 'Which tree traversal visits nodes in non-decreasing (sorted) order for a BST?',
          options: ['A) Preorder (Root, Left, Right)', 'B) Inorder (Left, Root, Right)', 'C) Postorder (Left, Right, Root)', 'D) Level-order'],
          correctAnswer: 'B) Inorder (Left, Root, Right)',
          explanation: 'Inorder traversal visits left subtree (< root), then root, then right subtree (> root).',
          topicTag: topic,
        ),
        QuizQuestion(
          id: 'fb_cs_3',
          type: QuestionType.short,
          question: 'What is the worst-case scenario for an unbalanced Binary Search Tree?',
          correctAnswer: 'When elements are inserted in already sorted or reverse-sorted order, the BST degenerates into a singly linked list with O(n) height and time complexity.',
          explanation: 'Causes linear degradation.',
          topicTag: topic,
        ),
        QuizQuestion(
          id: 'fb_cs_4',
          type: QuestionType.mcq,
          question: 'What is the maximum number of nodes at depth d (where root is at depth 0)?',
          options: ['A) 2^d', 'B) 2^(d+1)', 'C) 2^d - 1', 'D) d^2'],
          correctAnswer: 'A) 2^d',
          explanation: 'Each level doubles the capacity of the previous level, giving 2^d maximum nodes.',
          topicTag: topic,
        ),
        QuizQuestion(
          id: 'fb_cs_5',
          type: QuestionType.long,
          question: 'Explain the difference between a Complete Binary Tree and a Full Binary Tree.',
          correctAnswer: 'A Full Binary Tree is a tree where every node has either 0 or 2 children. A Complete Binary Tree has all levels completely filled except possibly the last level, which is filled from left to right.',
          explanation: 'Core structural taxonomy.',
          topicTag: topic,
        ),
      ]);
    } else if (lowerTopic.contains('software') ||
        lowerSubject.contains('software') ||
        lowerTopic.contains('sdlc') ||
        lowerTopic.contains('agile')) {
      list.addAll([
        QuizQuestion(
          id: 'fb_se_1',
          type: QuestionType.mcq,
          question: 'Which SDLC model delivers working software in short, iterative sprints with continuous stakeholder feedback?',
          options: ['A) Waterfall Model', 'B) Agile / Scrum Model', 'C) Big Bang Model', 'D) V-Model'],
          correctAnswer: 'B) Agile / Scrum Model',
          explanation: 'Agile methodologies break development into time-boxed iterations (sprints) for rapid feedback and adaptability.',
          topicTag: topic,
        ),
        QuizQuestion(
          id: 'fb_se_2',
          type: QuestionType.short,
          question: 'Differentiate between Functional and Non-Functional Requirements in Software Engineering.',
          correctAnswer: 'Functional requirements specify what the system should do (features, use cases, behaviors), whereas non-functional requirements define how well the system performs (security, scalability, reliability, latency).',
          explanation: 'Core requirement engineering distinction in SRS documents.',
          topicTag: topic,
        ),
        QuizQuestion(
          id: 'fb_se_3',
          type: QuestionType.mcq,
          question: 'What is the primary goal of Black-Box Testing?',
          options: [
            'A) Verifying internal source code branches',
            'B) Validating system behavior against specifications without inspecting internal code',
            'C) Measuring CPU cache misses',
            'D) Refactoring class hierarchies'
          ],
          correctAnswer: 'B) Validating system behavior against specifications without inspecting internal code',
          explanation: 'Black-box testing focuses on inputs, expected outputs, and functional behavior.',
          topicTag: topic,
        ),
        QuizQuestion(
          id: 'fb_se_4',
          type: QuestionType.long,
          question: 'Explain the key phases of the Software Development Life Cycle (SDLC) and why requirement validation is critical.',
          correctAnswer: 'SDLC comprises Requirement Gathering & Analysis, System Design, Implementation, Testing, Deployment, and Maintenance. Validating requirements early prevents costly defects in later stages.',
          explanation: 'Tests architectural lifecycle knowledge.',
          topicTag: topic,
        ),
      ]);
    } else {
      // Clean Subject-Agnostic Fallback Question Bank
      list.addAll([
        QuizQuestion(
          id: 'fb_gen_1',
          type: QuestionType.mcq,
          question: 'Which approach best demonstrates mastery of "$topic" in $subject?',
          options: [
            'A) Understanding core definitions, principles, and real-world applications',
            'B) Memorizing isolated terms without context',
            'C) Skipping edge cases and constraints',
            'D) Ignoring prerequisite concepts'
          ],
          correctAnswer: 'A) Understanding core definitions, principles, and real-world applications',
          explanation: 'Conceptual clarity combined with practical problem-solving is essential in $subject.',
          topicTag: topic,
        ),
        QuizQuestion(
          id: 'fb_gen_2',
          type: QuestionType.short,
          question: 'Briefly explain the core concept of "$topic" in $subject and give one practical use case.',
          correctAnswer: '$topic is a foundational concept in $subject that defines structured rules, relationships, and problem-solving techniques applied in real-world scenarios.',
          explanation: 'Evaluates clear definition and applied understanding.',
          topicTag: topic,
        ),
        QuizQuestion(
          id: 'fb_gen_3',
          type: QuestionType.mcq,
          question: 'When analyzing problems in "$topic", what should be verified first?',
          options: [
            'A) Arbitrary assumptions',
            'B) Given constraints, inputs, and governing rules',
            'C) Unrelated chapters',
            'D) Only final formatting'
          ],
          correctAnswer: 'B) Given constraints, inputs, and governing rules',
          explanation: 'Identifying constraints and inputs first prevents logical errors.',
          topicTag: topic,
        ),
        QuizQuestion(
          id: 'fb_gen_4',
          type: QuestionType.long,
          question: 'Discuss the key principles, advantages, and common pitfalls associated with "$topic" in $subject.',
          correctAnswer: 'A complete answer defines $topic, explains its primary mechanisms step-by-step, highlights practical benefits, and notes edge cases or common mistakes.',
          explanation: 'Assesses comprehensive exam-style explanation.',
          topicTag: topic,
        ),
      ]);
    }

    // Filter strictly by requested question type — NEVER backfill wrong question types!
    if (type == 'mcq') {
      final filtered = list.where((q) => q.type == QuestionType.mcq).toList();
      final extras = <QuizQuestion>[
        QuizQuestion(
          id: 'fb_mcq_extra_1',
          type: QuestionType.mcq,
          question: 'Which statement accurately describes a primary rule of "$topic" in $subject?',
          options: [
            'A) It follows systematic axioms, definitions, and boundary conditions',
            'B) It operates randomly without governing equations or rules',
            'C) It contradicts foundational $subject principles',
            'D) It has no practical or theoretical significance'
          ],
          correctAnswer: 'A) It follows systematic axioms, definitions, and boundary conditions',
          explanation: 'Every academic principle in $subject relies on defined conditions and logical consistency.',
          topicTag: topic,
        ),
        QuizQuestion(
          id: 'fb_mcq_extra_2',
          type: QuestionType.mcq,
          question: 'What is the most common exam mistake students make when solving "$topic" problems?',
          options: [
            'A) Writing units and steps clearly',
            'B) Misapplying assumptions or ignoring boundary conditions',
            'C) Checking the final result',
            'D) Stating the core formula first'
          ],
          correctAnswer: 'B) Misapplying assumptions or ignoring boundary conditions',
          explanation: 'Ignoring constraints or units is the leading cause of lost marks in exams.',
          topicTag: topic,
        ),
      ];
      for (final ex in extras) {
        if (filtered.length >= count) break;
        filtered.add(ex);
      }
      return filtered.take(count).toList();
    } else if (type == 'short') {
      final filtered = list.where((q) => q.type == QuestionType.short).toList();
      final extras = <QuizQuestion>[
        QuizQuestion(
          id: 'fb_short_extra_1',
          type: QuestionType.short,
          question: 'Define "$topic" in the context of $subject in 2–3 concise sentences.',
          correctAnswer: '$topic refers to the core principles, structural relationships, and analytical methods used in $subject to model and solve domain problems accurately.',
          explanation: 'Tests concise conceptual definition.',
          topicTag: topic,
        ),
        QuizQuestion(
          id: 'fb_short_extra_2',
          type: QuestionType.short,
          question: 'State two key properties or conditions required when applying "$topic".',
          correctAnswer: '1) Identify all given parameters and constraints accurately. 2) Apply the governing principles of $topic consistently while verifying edge cases.',
          explanation: 'Tests practical recall of conditions and properties.',
          topicTag: topic,
        ),
        QuizQuestion(
          id: 'fb_short_extra_3',
          type: QuestionType.short,
          question: 'Give one real-world application of "$topic" in $subject and explain why it matters.',
          correctAnswer: '$topic is widely applied in analytical modeling and system design within $subject to optimize accuracy, efficiency, and predictability.',
          explanation: 'Evaluates applied understanding.',
          topicTag: topic,
        ),
      ];
      for (final ex in extras) {
        if (filtered.length >= count) break;
        filtered.add(ex);
      }
      return filtered.take(count).toList();
    } else if (type == 'long') {
      final filtered = list.where((q) => q.type == QuestionType.long).toList();
      final extras = <QuizQuestion>[
        QuizQuestion(
          id: 'fb_long_extra_1',
          type: QuestionType.long,
          question: 'Explain "$topic" in detail. Discuss its theoretical foundation, step-by-step working mechanism, and key applications in $subject.',
          correctAnswer: '1. Introduction & Definition: Define $topic clearly within $subject.\n2. Core Mechanism / Derivation: Present the step-by-step logical or mathematical framework.\n3. Applications & Limitations: Highlight real-world applications along with key assumptions and boundary conditions.',
          explanation: 'Evaluates structured, board/university-level descriptive writing.',
          topicTag: topic,
        ),
        QuizQuestion(
          id: 'fb_long_extra_2',
          type: QuestionType.long,
          question: 'Compare the theoretical assumptions and practical implementation challenges of "$topic" in $subject with suitable examples.',
          correctAnswer: 'A strong descriptive answer outlines the ideal theoretical model of $topic, contrasts it with real-world constraints, provides a worked example, and summarizes best practices to avoid common errors.',
          explanation: 'Tests critical analysis and comprehensive synthesis.',
          topicTag: topic,
        ),
        QuizQuestion(
          id: 'fb_long_extra_3',
          type: QuestionType.long,
          question: 'Critically analyze a standard exam problem involving "$topic", detailing every stage from problem formulation to verification.',
          correctAnswer: '1. Problem Formulation: List knowns, unknowns, and governing laws of $topic.\n2. Step-by-Step Solution: Execute each analytical step systematically.\n3. Verification: Validate consistency, units/complexity, and edge cases.',
          explanation: 'Assesses end-to-end exam mastery.',
          topicTag: topic,
        ),
      ];
      for (final ex in extras) {
        if (filtered.length >= count) break;
        filtered.add(ex);
      }
      return filtered.take(count).toList();
    }

    // Mixed exam: keep balanced mix of MCQ, Short, and Long
    return list.take(count).toList();
  }
}
