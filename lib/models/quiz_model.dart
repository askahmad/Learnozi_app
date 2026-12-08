enum QuestionType { mcq, short, long }

class QuizQuestion {
  final String id;
  final QuestionType type;
  final String question;
  final List<String> options; // For MCQ
  final String correctAnswer;
  final String explanation;
  final String topicTag;

  // Student response
  String? studentAnswer;
  double score; // 0.0 to 1.0
  String? aiFeedback;

  QuizQuestion({
    required this.id,
    required this.type,
    required this.question,
    this.options = const [],
    required this.correctAnswer,
    required this.explanation,
    required this.topicTag,
    this.studentAnswer,
    this.score = 0.0,
    this.aiFeedback,
  });

  bool get isCorrect => score >= 0.7;

  Map<String, dynamic> toJson() => {
    'id': id,
    'type': type.name,
    'question': question,
    'options': options,
    'correctAnswer': correctAnswer,
    'explanation': explanation,
    'topicTag': topicTag,
    'studentAnswer': studentAnswer,
    'score': score,
    'aiFeedback': aiFeedback,
  };

  factory QuizQuestion.fromJson(Map<String, dynamic> json) {
    QuestionType parseType(String? val) {
      final normalized = val?.toLowerCase().trim();
      if (normalized == 'short') return QuestionType.short;
      if (normalized == 'long') return QuestionType.long;
      return QuestionType.mcq;
    }

    return QuizQuestion(
      id: (json['id'] ?? DateTime.now().millisecondsSinceEpoch).toString(),
      type: parseType(json['type']?.toString()),
      question: (json['question'] ?? '').toString(),
      options: (json['options'] is List)
          ? (json['options'] as List).map((e) => e.toString()).toList()
          : const [],
      correctAnswer: (json['answer'] ?? json['correctAnswer'] ?? '').toString(),
      explanation: (json['explanation'] ?? '').toString(),
      topicTag: (json['topic_tag'] ?? json['topicTag'] ?? 'General').toString(),
      studentAnswer: json['studentAnswer']?.toString(),
      score: (json['score'] as num?)?.toDouble() ??
          double.tryParse(json['score']?.toString() ?? '') ??
          0.0,
      aiFeedback: (json['aiFeedback'] ?? json['feedback'])?.toString(),
    );
  }
}

class QuizAttempt {
  final String id;
  final String title;
  final String subject;
  final String topic;
  final List<QuizQuestion> questions;
  final DateTime timestamp;
  final bool isTerminated; // If student closed or navigated away mid-quiz
  final double scorePercent;

  QuizAttempt({
    required this.id,
    required this.title,
    required this.subject,
    required this.topic,
    required this.questions,
    required this.timestamp,
    this.isTerminated = false,
    required this.scorePercent,
  });

  int get totalQuestions => questions.length;
  int get correctCount => questions.where((q) => q.isCorrect).length;

  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'subject': subject,
    'topic': topic,
    'questions': questions.map((q) => q.toJson()).toList(),
    'timestamp': timestamp.toIso8601String(),
    'isTerminated': isTerminated,
    'scorePercent': scorePercent,
  };

  factory QuizAttempt.fromJson(Map<String, dynamic> json) => QuizAttempt(
    id: (json['id'] ?? '').toString(),
    title: (json['title'] ?? '').toString(),
    subject: (json['subject'] ?? '').toString(),
    topic: (json['topic'] ?? '').toString(),
    questions: (json['questions'] is List)
        ? (json['questions'] as List)
            .whereType<Map>()
            .map((q) => QuizQuestion.fromJson(Map<String, dynamic>.from(q)))
            .toList()
        : const [],
    timestamp: DateTime.tryParse(json['timestamp']?.toString() ?? '') ?? DateTime.now(),
    isTerminated: json['isTerminated'] == true,
    scorePercent: (json['scorePercent'] as num?)?.toDouble() ?? 0.0,
  );
}

class TopicPerformance {
  final String subject;
  final String topic;
  int attempts;
  int correct;
  double accuracy;
  DateTime lastAttemptDate;

  // ML / Rule-based diagnostic fields
  bool isWeak;
  double avgTimeSeconds;

  TopicPerformance({
    required this.subject,
    required this.topic,
    required this.attempts,
    required this.correct,
    required this.accuracy,
    required this.lastAttemptDate,
    this.isWeak = false,
    this.avgTimeSeconds = 45.0,
  });

  Map<String, dynamic> toJson() => {
    'subject': subject,
    'topic': topic,
    'attempts': attempts,
    'correct': correct,
    'accuracy': accuracy,
    'lastAttemptDate': lastAttemptDate.toIso8601String(),
    'isWeak': isWeak,
    'avgTimeSeconds': avgTimeSeconds,
  };

  factory TopicPerformance.fromJson(Map<String, dynamic> json) =>
      TopicPerformance(
        subject: (json['subject'] ?? '').toString(),
        topic: (json['topic'] ?? '').toString(),
        attempts: (json['attempts'] as num?)?.toInt() ?? 0,
        correct: (json['correct'] as num?)?.toInt() ?? 0,
        accuracy: (json['accuracy'] as num?)?.toDouble() ?? 0.0,
        lastAttemptDate:
            DateTime.tryParse(json['lastAttemptDate']?.toString() ?? '') ?? DateTime.now(),
        isWeak: json['isWeak'] == true,
        avgTimeSeconds: (json['avgTimeSeconds'] as num?)?.toDouble() ?? 45.0,
      );
}
