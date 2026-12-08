class Flashcard {
  final String id;
  String frontQuestion;
  String backAnswer;
  String category; // e.g. "Physics", "Chemistry", "CS"
  
  // SM-2 Spaced Repetition parameters
  double easeFactor; // Starts at 2.5, min 1.3
  int intervalDays; // Interval until next review in days
  int repetitions; // Consecutive successful reviews
  DateTime nextReviewDate;
  DateTime lastReviewed;

  Flashcard({
    required this.id,
    required this.frontQuestion,
    required this.backAnswer,
    required this.category,
    this.easeFactor = 2.5,
    this.intervalDays = 1,
    this.repetitions = 0,
    DateTime? nextReviewDate,
    DateTime? lastReviewed,
  })  : nextReviewDate = nextReviewDate ?? DateTime.now(),
        lastReviewed = lastReviewed ?? DateTime.now();

  bool get isDueToday {
    final now = DateTime.now();
    return nextReviewDate.isBefore(now) ||
        (nextReviewDate.year == now.year &&
            nextReviewDate.month == now.month &&
            nextReviewDate.day == now.day);
  }

  /// Implements SuperMemo SM-2 Algorithm (FR-06)
  /// q: Recall rating from 0 (Blackout) to 5 (Perfect recall)
  void applySm2Review(int q) {
    final quality = q.clamp(0, 5);
    lastReviewed = DateTime.now();

    if (quality < 3) {
      // Failed recall -> reset interval
      repetitions = 0;
      intervalDays = 1;
    } else {
      // Successful recall
      if (repetitions == 0) {
        intervalDays = 1;
      } else if (repetitions == 1) {
        intervalDays = 6;
      } else {
        intervalDays = (intervalDays * easeFactor).round();
      }
      repetitions++;
    }

    // Update Ease Factor (EF)
    // Formula: EF' = EF + (0.1 - (5 - q) * (0.08 + (5 - q) * 0.02))
    final double efChange = 0.1 - (5 - quality) * (0.08 + (5 - quality) * 0.02);
    easeFactor = easeFactor + efChange;
    if (easeFactor < 1.3) {
      easeFactor = 1.3; // Minimum floor value
    }

    nextReviewDate = DateTime.now().add(Duration(days: intervalDays));
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'frontQuestion': frontQuestion,
    'backAnswer': backAnswer,
    'category': category,
    'easeFactor': easeFactor,
    'intervalDays': intervalDays,
    'repetitions': repetitions,
    'nextReviewDate': nextReviewDate.toIso8601String(),
    'lastReviewed': lastReviewed.toIso8601String(),
  };

  factory Flashcard.fromJson(Map<String, dynamic> json) => Flashcard(
    id: (json['id'] ?? '').toString(),
    frontQuestion: (json['frontQuestion'] ?? '').toString(),
    backAnswer: (json['backAnswer'] ?? '').toString(),
    category: (json['category'] ?? 'General').toString(),
    easeFactor: (json['easeFactor'] as num?)?.toDouble() ?? 2.5,
    intervalDays: (json['intervalDays'] as num?)?.toInt() ?? 1,
    repetitions: (json['repetitions'] as num?)?.toInt() ?? 0,
    nextReviewDate:
        DateTime.tryParse(json['nextReviewDate']?.toString() ?? '') ?? DateTime.now(),
    lastReviewed:
        DateTime.tryParse(json['lastReviewed']?.toString() ?? '') ?? DateTime.now(),
  );
}
