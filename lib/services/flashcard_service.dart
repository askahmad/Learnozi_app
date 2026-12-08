import 'package:flutter/foundation.dart';
import '../models/flashcard_model.dart';
import 'storage_service.dart';
import 'user_service.dart';

class FlashcardService extends ChangeNotifier {
  static final FlashcardService _instance = FlashcardService._internal();
  factory FlashcardService() => _instance;
  FlashcardService._internal() {
    _initSampleCards();
  }

  static const String _storageKey = 'flashcards_data';
  final List<Flashcard> _cards = [];
  List<Flashcard> get cards => List.unmodifiable(_cards);

  List<Flashcard> get dueTodayCards =>
      _cards.where((c) => c.isDueToday).toList();

  int _totalReviewsCompleted = 8;
  int get totalReviewsCompleted => _totalReviewsCompleted;

  Future<void> loadFromStorage() async {
    try {
      final raw = await StorageService().loadJson(_storageKey);
      if (raw is Map) {
        final list = raw['cards'];
        if (list is List) {
          _cards
            ..clear()
            ..addAll(list
                .whereType<Map>()
                .map((c) => Flashcard.fromJson(Map<String, dynamic>.from(c))));
        } else {
          _cards.clear();
          _initSampleCards();
        }
        _totalReviewsCompleted = (raw['totalReviews'] as num?)?.toInt() ?? 8;
      } else {
        _cards.clear();
        _initSampleCards();
        _totalReviewsCompleted = 8;
      }
    } catch (e) {
      debugPrint('Failed to load flashcards: $e');
      _cards.clear();
      _initSampleCards();
      _totalReviewsCompleted = 8;
    }
    notifyListeners();
  }

  void resetToDefaults() {
    _cards.clear();
    _initSampleCards();
    _totalReviewsCompleted = 8;
    notifyListeners();
  }

  void _persist() {
    StorageService().saveJson(_storageKey, {
      'cards': _cards.map((c) => c.toJson()).toList(),
      'totalReviews': _totalReviewsCompleted,
    });
  }

  void _initSampleCards() {
    _cards.addAll([
      Flashcard(
        id: 'fc_1',
        category: 'Physics',
        frontQuestion: 'What is the formula for Centripetal Acceleration (ac)?',
        backAnswer: 'ac = v² / r  (or ac = r * ω² in terms of angular velocity)',
        easeFactor: 2.5,
        intervalDays: 1,
        repetitions: 1,
        nextReviewDate: DateTime.now(), // Due today
      ),
      Flashcard(
        id: 'fc_2',
        category: 'Computer Science',
        frontQuestion: 'What is the worst-case time complexity of QuickSort?',
        backAnswer: 'O(n²) occurs when the chosen pivot is the smallest or largest element repeatedly (unbalanced partitions).',
        easeFactor: 2.6,
        intervalDays: 3,
        repetitions: 2,
        nextReviewDate: DateTime.now().add(const Duration(days: 2)),
      ),
      Flashcard(
        id: 'fc_3',
        category: 'Chemistry',
        frontQuestion: 'State Le Chatelier\'s Principle in one sentence.',
        backAnswer: 'If a chemical system at dynamic equilibrium experiences a change in pressure, temperature, or concentration, the equilibrium shifts in a direction that counteracts that change.',
        easeFactor: 2.4,
        intervalDays: 1,
        repetitions: 0,
        nextReviewDate: DateTime.now(), // Due today
      ),
      Flashcard(
        id: 'fc_4',
        category: 'Biology',
        frontQuestion: 'What is the difference between Mitosis and Meiosis chromosome count?',
        backAnswer: 'Mitosis produces 2 diploid (2n) identical daughter cells. Meiosis produces 4 haploid (1n) genetically distinct gametes.',
        easeFactor: 2.5,
        intervalDays: 1,
        repetitions: 0,
        nextReviewDate: DateTime.now(), // Due today
      ),
    ]);
  }

  int _idCounter = 0;

  void addFlashcard({
    required String front,
    required String back,
    required String category,
  }) {
    _idCounter++;
    _cards.insert(
      0,
      Flashcard(
        id: 'fc_${DateTime.now().microsecondsSinceEpoch}_$_idCounter',
        frontQuestion: front,
        backAnswer: back,
        category: category,
      ),
    );
    _persist();
    notifyListeners();
  }

  void addCard({
    required String front,
    required String back,
    required String category,
  }) => addFlashcard(front: front, back: back, category: category);

  void reviewCard(Flashcard card, int rating) {
    card.applySm2Review(rating);
    _totalReviewsCompleted++;

    if (_totalReviewsCompleted >= 20) {
      UserService().unlockBadge('flashcard_champ');
    }

    _persist();
    notifyListeners();
  }

  void deleteFlashcard(String id) {
    _cards.removeWhere((c) => c.id == id);
    _persist();
    notifyListeners();
  }
}
