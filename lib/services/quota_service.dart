import 'package:flutter/foundation.dart';
import 'storage_service.dart';

class QuotaService extends ChangeNotifier {
  static final QuotaService _instance = QuotaService._internal();
  factory QuotaService() => _instance;
  QuotaService._internal();

  static const String _storageKey = 'daily_quota';
  static const String _planConfigKey = 'admin_free_plan_config';

  int _dailyAiLimit = 15;
  int _dailyDocLimit = 3;
  int _maxFileSizeLimitMb = 5;

  static int get maxDailyAiRequests => _instance._dailyAiLimit;
  static int get maxDailyDocUploads => _instance._dailyDocLimit;
  static int get maxFileSizeMb => _instance._maxFileSizeLimitMb;

  int _usedAiRequestsToday = 0;
  int _usedDocUploadsToday = 0;
  DateTime _lastDate = DateTime.now();

  Future<void> loadFromStorage() async {
    await loadPlanConfig();
    final raw = await StorageService().loadJson(_storageKey, preferCloud: false);
    if (raw is Map) {
      _usedAiRequestsToday = (raw['aiRequests'] as num?)?.toInt() ?? 0;
      _usedDocUploadsToday = (raw['docUploads'] as num?)?.toInt() ?? 0;
      _lastDate = DateTime.tryParse(raw['lastDate'] ?? '') ?? DateTime.now();
      _checkDailyReset();
      notifyListeners();
    }
  }

  Future<void> loadPlanConfig() async {
    final cfg = await StorageService().loadJson(_planConfigKey, global: true);
    if (cfg is Map) {
      _dailyAiLimit = (cfg['dailyAiLimit'] as num?)?.toInt() ?? 15;
      _dailyDocLimit = (cfg['dailyDocLimit'] as num?)?.toInt() ?? 3;
      _maxFileSizeLimitMb = (cfg['maxFileSizeMb'] as num?)?.toInt() ?? 5;
      notifyListeners();
    }
  }

  Future<void> updatePlanLimits({
    required int dailyAiLimit,
    required int dailyDocLimit,
    required int maxFileSizeMb,
  }) async {
    _dailyAiLimit = dailyAiLimit.clamp(1, 500);
    _dailyDocLimit = dailyDocLimit.clamp(1, 100);
    _maxFileSizeLimitMb = maxFileSizeMb.clamp(1, 50);
    await StorageService().saveJson(
      _planConfigKey,
      {
        'dailyAiLimit': _dailyAiLimit,
        'dailyDocLimit': _dailyDocLimit,
        'maxFileSizeMb': _maxFileSizeLimitMb,
        'updatedAt': DateTime.now().toIso8601String(),
      },
      global: true,
    );
    notifyListeners();
  }

  void resetTodayUsage() {
    _usedAiRequestsToday = 0;
    _usedDocUploadsToday = 0;
    _lastDate = DateTime.now();
    _persist();
    notifyListeners();
  }

  void _persist() {
    StorageService().saveJson(
      _storageKey,
      {
        'aiRequests': _usedAiRequestsToday,
        'docUploads': _usedDocUploadsToday,
        'lastDate': _lastDate.toIso8601String(),
      },
      syncToCloud: false,
    );
  }

  int get remainingAiRequests {
    _checkDailyReset();
    return (maxDailyAiRequests - _usedAiRequestsToday).clamp(0, maxDailyAiRequests);
  }

  int get remainingDocUploads {
    _checkDailyReset();
    return (maxDailyDocUploads - _usedDocUploadsToday).clamp(0, maxDailyDocUploads);
  }

  bool canMakeAiRequest() {
    _checkDailyReset();
    return _usedAiRequestsToday < maxDailyAiRequests;
  }

  bool canUploadDocument() {
    _checkDailyReset();
    return _usedDocUploadsToday < maxDailyDocUploads;
  }

  void consumeAiRequest() {
    _checkDailyReset();
    if (_usedAiRequestsToday < maxDailyAiRequests) {
      _usedAiRequestsToday++;
      _persist();
      notifyListeners();
    }
  }

  void consumeDocUpload() {
    _checkDailyReset();
    if (_usedDocUploadsToday < maxDailyDocUploads) {
      _usedDocUploadsToday++;
      _persist();
      notifyListeners();
    }
  }

  void _checkDailyReset() {
    final now = DateTime.now();
    if (now.day != _lastDate.day || now.month != _lastDate.month || now.year != _lastDate.year) {
      _usedAiRequestsToday = 0;
      _usedDocUploadsToday = 0;
      _lastDate = now;
      _persist();
      notifyListeners();
    }
  }

  String getResetCountdownText() {
    final now = DateTime.now();
    final tomorrow = DateTime(now.year, now.month, now.day + 1);
    final diff = tomorrow.difference(now);
    final hours = diff.inHours;
    final minutes = diff.inMinutes % 60;
    return 'Resets in ${hours}h ${minutes}m (Midnight)';
  }
}
