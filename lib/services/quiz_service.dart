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
    try {
      final raw = await StorageService().loadJson(_storageKey);
      if (raw is List && raw.isNotEmpty) {
        _pastAttempts
          ..clear()
          ..addAll(raw
              .whereType<Map>()
              .map((a) => QuizAttempt.fromJson(Map<String, dynamic>.from(a))));
      } else {
        _pastAttempts.clear();
        _initHistory();
      }
    } catch (e) {
      debugPrint('Failed to load quiz attempts: $e');
      _pastAttempts.clear();
      _initHistory();
    }
    notifyListeners();
  }

  void resetToDefaults() {
    _pastAttempts.clear();
    _initHistory();
    notifyListeners();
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
        timeout: const Duration(seconds: 20),
      );

      if (rawText != null && rawText.isNotEmpty) {
        final parsed = jsonDecode(GeminiClient.stripMarkdownFences(rawText));
        final questionsJson = parsed is Map ? parsed['questions'] : (parsed is List ? parsed : null);
        if (questionsJson is List && questionsJson.isNotEmpty) {
          final enforced = _enforceQuizType(
            questionsJson
                .whereType<Map>()
                .map((q) => QuizQuestion.fromJson(Map<String, dynamic>.from(q)))
                .toList(),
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
    return _generateOfflineFallbackQuestions(
      topic,
      subject,
      normalizedType,
      count,
      documentContext: documentContext,
    );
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
    return list
        .where((q) => !(q.type == QuestionType.mcq && q.options.isEmpty))
        .toList();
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
      final parsed = jsonDecode(GeminiClient.stripMarkdownFences(cleanText));
      final questionsJson = parsed is Map ? parsed['questions'] : (parsed is List ? parsed : null);
      if (questionsJson is List && questionsJson.isNotEmpty) {
        return questionsJson
            .whereType<Map>()
            .map((q) => QuizQuestion.fromJson(Map<String, dynamic>.from(q)))
            .toList();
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
        timeout: const Duration(seconds: 15),
      );
      if (rawText != null && rawText.isNotEmpty) {
        final parsed = jsonDecode(GeminiClient.stripMarkdownFences(rawText));
        if (parsed is Map) {
          final rawScore = parsed['score'];
          final parsedScore = rawScore is num
              ? rawScore.toDouble()
              : double.tryParse(rawScore?.toString() ?? '');
          final feedbackStr = parsed['feedback']?.toString().trim();
          return {
            'score': (parsedScore ?? 0.75).clamp(0.0, 1.0),
            'feedback': (feedbackStr != null && feedbackStr.isNotEmpty)
                ? feedbackStr
                : 'Answer reviewed.',
          };
        }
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
        final parsed = jsonDecode(GeminiClient.stripMarkdownFences(freeText));
        if (parsed is Map) {
          final rawScore = parsed['score'];
          final parsedScore = rawScore is num
              ? rawScore.toDouble()
              : double.tryParse(rawScore?.toString() ?? '');
          final feedbackStr = parsed['feedback']?.toString().trim();
          return {
            'score': (parsedScore ?? 0.75).clamp(0.0, 1.0),
            'feedback': (feedbackStr != null && feedbackStr.isNotEmpty)
                ? feedbackStr
                : 'Answer reviewed.',
          };
        }
      }
    } catch (e) {
      debugPrint('Free AI grading error: $e');
    }

    // Tier 3: Stemmed keyword & completeness semantic heuristic fallback (offline)
    const stop = {
      'the', 'and', 'for', 'that', 'this', 'with', 'from', 'are', 'was', 'were',
      'into', 'when', 'where', 'which', 'while', 'have', 'has', 'had', 'its',
    };
    final modelKeywords = modelAnswer
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9\u0600-\u06FF\s]'), ' ')
        .split(RegExp(r'\s+'))
        .where((w) => w.length >= 2 && !stop.contains(w))
        .toSet();
    final studentClean = studentAnswer.toLowerCase();
    int hits = 0;
    final missingSamples = <String>[];
    for (final k in modelKeywords) {
      final stem = k.length >= 5 ? k.substring(0, k.length - 1) : k;
      if (studentClean.contains(k) || studentClean.contains(stem)) {
        hits++;
      } else if (missingSamples.length < 3 && k.length >= 4) {
        missingSamples.add(k);
      }
    }
    final overlap = modelKeywords.isEmpty ? 0.65 : (hits / modelKeywords.length);
    final lengthBonus = studentAnswer.trim().split(RegExp(r'\s+')).length >= 8 ? 0.12 : 0.0;
    final score = (overlap * 1.25 + lengthBonus).clamp(0.15, 0.98);
    final String feedback;
    if (score >= 0.78) {
      feedback = 'Excellent response — covers the essential syllabus concepts and terminology accurately.';
    } else if (score >= 0.50) {
      feedback = missingSamples.isNotEmpty
          ? 'Partially correct. To score full marks, also address: ${missingSamples.join(", ")}.'
          : 'Good attempt, though adding a clearer formal definition or formula will earn full credit.';
    } else {
      feedback = missingSamples.isNotEmpty
          ? 'Needs improvement. Key concepts missing from your answer: ${missingSamples.join(", ")}.'
          : 'Answer is too brief or off-topic compared to the expected model solution.';
    }
    return {
      'score': score,
      'feedback': feedback,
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
    int count, {
    String? documentContext,
  }) {
    // 0. If documentContext is attached, build grounded questions directly from the document!
    if (documentContext != null && documentContext.trim().length > 40) {
      final facts = documentContext
          .split(RegExp(r'\r?\n|(?<=[.!?])\s+'))
          .map((l) => l.replaceAll(RegExp(r'^[•\-\d.)\s]+'), '').trim())
          .where((l) => l.length > 22 && l.length < 260)
          .toList();
      if (facts.isNotEmpty) {
        final docMcqs = <QuizQuestion>[];
        final docShorts = <QuizQuestion>[];
        final docLongs = <QuizQuestion>[];
        const letters = ['A', 'B', 'C', 'D'];

        for (var i = 0; i < facts.take(6).length; i++) {
          final f = facts[i];
          final colonIdx = f.indexOf(':');
          final head = (colonIdx > 2 && colonIdx < 55)
              ? f.substring(0, colonIdx).trim()
              : 'Concept ${i + 1} in $topic';
          final body = (colonIdx > 2 && colonIdx < f.length - 4)
              ? f.substring(colonIdx + 1).trim()
              : f;
          final slot = i % 4;
          final alt = facts[(i + 1) % facts.length];
          final distractors = [
            'The inverse of this statement holds under all standard conditions',
            alt != f
                ? (alt.length > 85 ? '${alt.substring(0, 82)}...' : alt)
                : 'It remains zero regardless of input parameters',
            'None of these principles apply to $topic',
          ];
          final opts = <String>[];
          int d = 0;
          String correctOpt = '';
          for (var s = 0; s < 4; s++) {
            final text = s == slot ? body : distractors[d++];
            final formatted = '${letters[s]}) $text';
            opts.add(formatted);
            if (s == slot) correctOpt = formatted;
          }
          docMcqs.add(QuizQuestion(
            id: 'fb_doc_mcq_$i',
            type: QuestionType.mcq,
            question: 'According to "$topic", which statement accurately describes $head?',
            options: opts,
            correctAnswer: correctOpt,
            explanation: 'Directly verified from your attached document: $f',
            topicTag: topic,
          ));
          docShorts.add(QuizQuestion(
            id: 'fb_doc_short_$i',
            type: QuestionType.short,
            question: 'Based on "$topic", briefly define or explain "$head".',
            correctAnswer: f,
            explanation: 'Grounded in your attached study notes.',
            topicTag: topic,
          ));
        }

        docLongs.addAll([
          QuizQuestion(
            id: 'fb_doc_long_1',
            type: QuestionType.long,
            question: 'Provide a comprehensive explanation of the core concepts and takeaways covered in "$topic".',
            correctAnswer: facts.take(4).join(' '),
            explanation: 'Synthesizes the primary concepts from the attached document.',
            topicTag: topic,
          ),
          QuizQuestion(
            id: 'fb_doc_long_2',
            type: QuestionType.long,
            question: 'Analyze the governing rules, definitions, and relationships presented in "$topic" with structured points.',
            correctAnswer: facts.take(5).map((e) => '• $e').join('\n'),
            explanation: 'Evaluates structured mastery of the uploaded notes.',
            topicTag: topic,
          ),
        ]);

        if (type == 'mcq') return docMcqs.take(count).toList();
        if (type == 'short') return docShorts.take(count).toList();
        if (type == 'long') return docLongs.take(count).toList();
        final mixed = <QuizQuestion>[
          ...docMcqs.take(2),
          ...docShorts.take(1),
          ...docLongs.take(1),
          ...docMcqs.skip(2),
        ];
        return mixed.take(count).toList();
      }
    }

    final list = <QuizQuestion>[];
    final lowerTopic = topic.toLowerCase();
    final lowerSubject = subject.toLowerCase();

    // 0b. Dedicated CS / Software / AI Offline Question Banks
    if (lowerTopic.contains('oop') || lowerTopic.contains('object') || lowerTopic.contains('polymorphism') || lowerTopic.contains('inheritance')) {
      list.addAll([
        QuizQuestion(
          id: 'fb_oop_1',
          type: QuestionType.mcq,
          question: 'Which OOP pillar allows subclasses to provide a specific implementation of a method already defined in a parent class?',
          options: [
            'A) Encapsulation',
            'B) Runtime Polymorphism (Method Overriding)',
            'C) Static Binding',
            'D) Constructor Chaining'
          ],
          correctAnswer: 'B) Runtime Polymorphism (Method Overriding)',
          explanation: 'Method overriding resolves dynamically at runtime based on the actual object instance.',
          topicTag: topic,
        ),
        QuizQuestion(
          id: 'fb_oop_2',
          type: QuestionType.mcq,
          question: 'Bundling private data fields with controlled public getter/setter methods is known as:',
          options: ['A) Encapsulation', 'B) Multiple Inheritance', 'C) Recursion', 'D) Serialization'],
          correctAnswer: 'A) Encapsulation',
          explanation: 'Encapsulation hides internal state and enforces invariants through controlled accessors.',
          topicTag: topic,
        ),
        QuizQuestion(
          id: 'fb_oop_3',
          type: QuestionType.short,
          question: 'Differentiate between an Abstract Class and an Interface in OOP.',
          correctAnswer: 'An abstract class can hold state (fields), constructors, and both concrete and abstract methods for single inheritance, whereas an interface defines a behavioral contract that a class can implement alongside multiple other interfaces.',
          explanation: 'Classic OOP design distinction.',
          topicTag: topic,
        ),
        QuizQuestion(
          id: 'fb_oop_4',
          type: QuestionType.long,
          question: 'Explain the four core pillars of Object-Oriented Programming with practical software examples.',
          correctAnswer: '1. Encapsulation: Hiding private fields behind public methods.\n2. Abstraction: Exposing essential interfaces while hiding implementation complexity.\n3. Inheritance: Reusing and extending base class behavior via IS-A hierarchies.\n4. Polymorphism: Treating derived objects uniformly through a shared base reference via overriding/overloading.',
          explanation: 'Comprehensive OOP exam question.',
          topicTag: topic,
        ),
      ]);
    } else if (lowerTopic.contains('sql') || lowerTopic.contains('dbms') || lowerTopic.contains('database') || lowerTopic.contains('normal')) {
      list.addAll([
        QuizQuestion(
          id: 'fb_db_1',
          type: QuestionType.mcq,
          question: 'Which normal form eliminates transitive dependencies of non-prime attributes on the primary key?',
          options: ['A) 1NF', 'B) 2NF', 'C) 3NF (Third Normal Form)', 'D) Unnormalized Form'],
          correctAnswer: 'C) 3NF (Third Normal Form)',
          explanation: '2NF removes partial dependencies; 3NF removes transitive dependencies (A -> B -> C).',
          topicTag: topic,
        ),
        QuizQuestion(
          id: 'fb_db_2',
          type: QuestionType.mcq,
          question: 'In ACID database transactions, which property guarantees that a committed transaction persists even after a power failure?',
          options: ['A) Atomicity', 'B) Consistency', 'C) Isolation', 'D) Durability'],
          correctAnswer: 'D) Durability',
          explanation: 'Durability ensures committed changes survive crashes via write-ahead logs (WAL).',
          topicTag: topic,
        ),
        QuizQuestion(
          id: 'fb_db_3',
          type: QuestionType.short,
          question: 'Differentiate between INNER JOIN and LEFT OUTER JOIN in SQL.',
          correctAnswer: 'INNER JOIN returns only rows with matching keys in both tables, whereas LEFT OUTER JOIN returns all rows from the left table and fills NULL for unmatched columns from the right table.',
          explanation: 'Tests relational query fundamentals.',
          topicTag: topic,
        ),
        QuizQuestion(
          id: 'fb_db_4',
          type: QuestionType.long,
          question: 'Explain ACID properties in DBMS and discuss how normalization (1NF, 2NF, 3NF) prevents data anomalies.',
          correctAnswer: 'ACID stands for Atomicity (all-or-nothing), Consistency (valid schema constraints), Isolation (concurrent transactions do not interfere), and Durability (committed data persists). Normalization decomposes tables across 1NF (atomic values), 2NF (no partial dependency), and 3NF (no transitive dependency) to eliminate insertion, update, and deletion anomalies.',
          explanation: 'Core DBMS university exam question.',
          topicTag: topic,
        ),
      ]);
    } else if (lowerTopic.contains('rotation') || lowerTopic.contains('circular') || lowerSubject.contains('physic')) {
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

    // Mixed exam: keep balanced mix of MCQ, Short, and Long up to requested count
    final mixed = list.toList();
    int idx = 1;
    while (mixed.length < count) {
      final mod = idx % 3;
      if (mod == 1) {
        mixed.add(QuizQuestion(
          id: 'fb_mix_mcq_$idx',
          type: QuestionType.mcq,
          question: 'Practice Question $idx: Which approach is recommended when solving "$topic" problems in $subject?',
          options: const [
            'A) Apply definitions systematically and verify boundary constraints',
            'B) Skip intermediate assumptions',
            'C) Guess values without formulas',
            'D) Ignore units and domain rules',
          ],
          correctAnswer: 'A) Apply definitions systematically and verify boundary constraints',
          explanation: 'Systematic derivation and constraint checking ensures full marks.',
          topicTag: topic,
        ));
      } else if (mod == 2) {
        mixed.add(QuizQuestion(
          id: 'fb_mix_short_$idx',
          type: QuestionType.short,
          question: 'Briefly explain key concept #$idx of "$topic" in $subject.',
          correctAnswer: '$topic relies on structured theoretical rules and clear analytical steps to solve domain problems accurately.',
          explanation: 'Checks concise conceptual mastery.',
          topicTag: topic,
        ));
      } else {
        mixed.add(QuizQuestion(
          id: 'fb_mix_long_$idx',
          type: QuestionType.long,
          question: 'Discuss in detail how "$topic" is applied in $subject (Problem Set #$idx).',
          correctAnswer: 'A comprehensive answer defines $topic, presents the governing principles or formulas, walks through a worked example, and states practical limitations.',
          explanation: 'Checks structured descriptive mastery.',
          topicTag: topic,
        ));
      }
      idx++;
    }
    return mixed.take(count).toList();
  }
}
