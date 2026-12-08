import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import '../config/gemini_config.dart';

/// Shared AI client that unifies Gemini API calls (with model fallback &
/// multi-turn conversation support) and Tier-2 free OpenAI-compatible fallback.
class GeminiClient {
  static String apiKey = GeminiConfig.apiKey.trim().isNotEmpty
      ? GeminiConfig.apiKey.trim()
      : const String.fromEnvironment('GEMINI_API_KEY', defaultValue: '');

  static String groqApiKey = GeminiConfig.groqApiKey.trim().isNotEmpty
      ? GeminiConfig.groqApiKey.trim()
      : const String.fromEnvironment('GROQ_API_KEY', defaultValue: '');

  static const String _defaultLearnoziSystemPrompt =
      'You are Learnozi AI, an expert academic tutor for Pakistani Matric, Intermediate (FSc/ICS/I.Com), and University (BS/MS) students. Provide accurate, structured, syllabus-aligned explanations, examples, and exam-ready answers.';

  static final http.Client _httpClient = http.Client();

  static String activeModel = 'gemini-3.5-flash-lite';
  static String? lastApiError;
  static int? lastStatusCode;
  static DateTime? _geminiCooldownUntil;
  static DateTime? _networkOfflineUntil;

  static bool get _isNetworkInOfflineCooldown =>
      _networkOfflineUntil != null && DateTime.now().isBefore(_networkOfflineUntil!);

  static bool _looksLikeOfflineError(Object e) {
    final msg = e.toString().toLowerCase();
    return msg.contains('socketexception') ||
        msg.contains('failed host lookup') ||
        msg.contains('network is unreachable') ||
        msg.contains('connection refused') ||
        msg.contains('xmlhttprequest error') ||
        msg.contains('clientexception');
  }

  static const List<String> _candidateModels = [
    'gemini-3.5-flash-lite',
  ];

  static String get cleanApiKey =>
      apiKey.trim().replaceAll('"', '').replaceAll("'", "");

  /// Calls Gemini generateContent with multi-turn contents or single prompt.
  static Future<String?> generateContent({
    required List<Map<String, dynamic>> contents,
    String? systemInstruction,
    double temperature = 0.7,
    int maxOutputTokens = 8192,
    bool jsonMode = false,
    Duration timeout = const Duration(seconds: 5),
  }) async {
    if (_isNetworkInOfflineCooldown) {
      return null;
    }

    // 0. Tier 0: Ultra-fast Groq API (when no binary image/PDF inlineData is attached)
    final hasBinaryPart = contents.any((c) {
      final parts = c['parts'] as List?;
      if (parts == null) return false;
      return parts.any((p) => p is Map && (p.containsKey('inlineData') || p.containsKey('inline_data')));
    });

    if (!hasBinaryPart && groqApiKey.isNotEmpty) {
      final groqMessages = _convertContentsToOpenAiMessages(
        contents: contents,
        systemInstruction: systemInstruction,
      );
      final groqResult = await callGroq(
        messages: groqMessages,
        temperature: temperature,
        maxTokens: maxOutputTokens,
        jsonMode: jsonMode,
        timeout: timeout,
      );
      if (groqResult != null && groqResult.trim().isNotEmpty) {
        return groqResult.trim();
      }
    }

    if (_geminiCooldownUntil != null &&
        DateTime.now().isBefore(_geminiCooldownUntil!)) {
      return null;
    }
    final key = cleanApiKey;
    if (key.isEmpty) {
      lastApiError = 'No Gemini API key configured';
      return null;
    }

    final modelsToTry = <String>[
      activeModel,
      ..._candidateModels.where((m) => m != activeModel),
    ];

    final Map<String, dynamic> payload = {
      'contents': contents,
      'generationConfig': {
        'temperature': temperature,
        'maxOutputTokens': maxOutputTokens,
        if (jsonMode) 'response_mime_type': 'application/json',
      },
    };

    if (systemInstruction != null && systemInstruction.trim().isNotEmpty) {
      payload['systemInstruction'] = {
        'parts': [
          {'text': systemInstruction}
        ],
      };
    }

    final encodedBody = jsonEncode(payload);

    for (final modelName in modelsToTry) {
      final url = Uri.parse(
        'https://generativelanguage.googleapis.com/v1beta/models/$modelName:generateContent?key=$key',
      );

      try {
        final response = await _httpClient
            .post(
              url,
              headers: {'Content-Type': 'application/json'},
              body: encodedBody,
            )
            .timeout(timeout);

        lastStatusCode = response.statusCode;

        if (response.statusCode == 200) {
          final data = jsonDecode(response.body);
          final candidates = data['candidates'] as List?;
          if (candidates != null && candidates.isNotEmpty) {
            final parts = candidates[0]['content']?['parts'] as List?;
            if (parts != null && parts.isNotEmpty) {
              final text = parts[0]['text'] as String?;
              if (text != null && text.trim().isNotEmpty) {
                lastApiError = null;
                activeModel = modelName;
                return text.trim();
              }
            }
          }
          } else {
            lastApiError = 'Model $modelName HTTP ${response.statusCode}';
            debugPrint('Gemini API ($modelName): HTTP ${response.statusCode}');
            if (response.statusCode == 503 || response.statusCode == 429) {
              _geminiCooldownUntil = DateTime.now().add(const Duration(minutes: 2));
              break;
            }
            if (response.statusCode == 404 || response.statusCode == 400) {
              continue;
            }
          }
      } catch (e) {
        lastApiError = 'Model $modelName Exception: $e';
        debugPrint('Gemini API Exception ($modelName): $e');
        if (_looksLikeOfflineError(e)) {
          _networkOfflineUntil = DateTime.now().add(const Duration(seconds: 30));
          return null;
        }
        _geminiCooldownUntil = DateTime.now().add(const Duration(minutes: 2));
      }
    }
    return null;
  }

  static List<Map<String, String>> _convertContentsToOpenAiMessages({
    required List<Map<String, dynamic>> contents,
    String? systemInstruction,
  }) {
    final messages = <Map<String, String>>[];
    final effectiveSystem = (systemInstruction != null && systemInstruction.trim().isNotEmpty)
        ? systemInstruction.trim()
        : _defaultLearnoziSystemPrompt;
    messages.add({'role': 'system', 'content': effectiveSystem});

    for (final item in contents) {
      final rawRole = (item['role'] ?? 'user').toString();
      final role = rawRole == 'model' ? 'assistant' : rawRole;
      final parts = item['parts'] as List?;
      if (parts == null) continue;
      final textBuf = StringBuffer();
      for (final p in parts) {
        if (p is Map && p['text'] != null) {
          if (textBuf.isNotEmpty) textBuf.writeln();
          textBuf.write(p['text'].toString());
        }
      }
      final text = textBuf.toString().trim();
      if (text.isNotEmpty) {
        messages.add({'role': role, 'content': text});
      }
    }
    return messages;
  }

  /// Ultra-fast Groq API inference (~0.5s) with full Learnozi academic system instruction.
  static Future<String?> callGroq({
    required List<Map<String, String>> messages,
    double temperature = 0.7,
    int maxTokens = 2048,
    bool jsonMode = false,
    Duration timeout = const Duration(seconds: 8),
  }) async {
    if (_isNetworkInOfflineCooldown || groqApiKey.isEmpty) {
      return null;
    }

    for (final model in const ['openai/gpt-oss-20b', 'openai/gpt-oss-120b']) {
      try {
        final payload = <String, dynamic>{
          'model': model,
          'messages': messages,
          'temperature': temperature.clamp(0.0, 1.5),
          'max_tokens': maxTokens.clamp(128, 4096),
          if (jsonMode) 'response_format': {'type': 'json_object'},
        };

        final response = await _httpClient
            .post(
              Uri.parse('https://api.groq.com/openai/v1/chat/completions'),
              headers: {
                'Authorization': 'Bearer $groqApiKey',
                'Content-Type': 'application/json',
              },
              body: jsonEncode(payload),
            )
            .timeout(timeout);

        lastStatusCode = response.statusCode;

        if (response.statusCode == 200) {
          final data = jsonDecode(response.body);
          final choices = data['choices'] as List?;
          if (choices != null && choices.isNotEmpty) {
            var text = (choices[0]['message']?['content'] ?? '').toString().trim();
            if (text.isNotEmpty) {
              if (jsonMode) {
                text = stripMarkdownFences(text);
              }
              lastApiError = null;
              return text;
            }
          }
        } else {
          lastApiError = 'Groq ($model) HTTP ${response.statusCode}';
          debugPrint('Groq API ($model): HTTP ${response.statusCode}');
        }
      } catch (e) {
        lastApiError = 'Groq ($model) Exception: $e';
        debugPrint('Groq API Exception ($model): $e');
        if (_looksLikeOfflineError(e)) {
          _networkOfflineUntil = DateTime.now().add(const Duration(seconds: 30));
          return null;
        }
      }
    }
    return null;
  }

  /// Tier-2 free OpenAI-compatible fallback with multi-turn message support.
  static Future<String?> callFreeOpenAi({
    required List<Map<String, String>> messages,
    bool jsonMode = false,
    Duration timeout = const Duration(seconds: 6),
  }) async {
    if (_isNetworkInOfflineCooldown) {
      return null;
    }
    for (final model in const ['openai-fast']) {
      try {
        final response = await _httpClient
            .post(
              Uri.parse('https://text.pollinations.ai/'),
              headers: {
                'Content-Type': 'application/json',
                'Accept': jsonMode
                    ? 'application/json, text/plain, */*'
                    : 'text/plain, */*',
              },
              body: jsonEncode({
                'messages': messages,
                'model': model,
                'jsonMode': jsonMode,
                if (model == 'openai') 'seed': 42,
              }),
            )
            .timeout(timeout);

        if (response.statusCode == 200) {
          var text = response.body.trim();
          if (_isValidFreeResponse(text)) {
            if (jsonMode) {
              text = stripMarkdownFences(text);
            }
            return text;
          }
        }
      } catch (e) {
        debugPrint('Free AI ($model) failed: $e');
        if (_looksLikeOfflineError(e)) {
          _networkOfflineUntil = DateTime.now().add(const Duration(seconds: 30));
        }
      }
    }
    return null;
  }

  static bool _isValidFreeResponse(String text) {
    return text.isNotEmpty &&
        !text.contains('<!DOCTYPE html>') &&
        !text.startsWith('Error:') &&
        !text.contains('FREE_LIMIT') &&
        !text.startsWith('{"status":400') &&
        !text.startsWith('{"status":402') &&
        !text.startsWith('{"status":404');
  }

  static String stripMarkdownFences(String raw) {
    var clean = raw.trim();
    if (clean.startsWith('```json')) clean = clean.substring(7);
    if (clean.startsWith('```')) clean = clean.substring(3);
    if (clean.endsWith('```')) clean = clean.substring(0, clean.length - 3);
    return clean.trim();
  }
}
