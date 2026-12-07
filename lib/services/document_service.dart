import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart';
import 'gemini_client.dart';
import 'quota_service.dart';
import 'storage_service.dart';

class UploadedDoc {
  final String id;
  final String name;
  final String content;
  final int byteSize;
  final String summary;
  final List<String> keyPoints;
  final List<DocChatMessage> chatHistory;
  final DateTime uploadedAt;
  final String? base64Pdf;
  final bool isPdf;

  UploadedDoc({
    required this.id,
    required this.name,
    required this.content,
    required this.byteSize,
    required this.summary,
    required this.keyPoints,
    required this.chatHistory,
    required this.uploadedAt,
    this.base64Pdf,
    this.isPdf = false,
  });

  int get totalCharacters => content.isNotEmpty ? content.length : byteSize;

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'content': content,
    'byteSize': byteSize,
    'summary': summary,
    'keyPoints': keyPoints,
    'chatHistory': chatHistory.map((m) => m.toJson()).toList(),
    'uploadedAt': uploadedAt.toIso8601String(),
    'isPdf': isPdf,
  };

  factory UploadedDoc.fromJson(Map<String, dynamic> json) => UploadedDoc(
    id: json['id'] ?? '',
    name: json['name'] ?? '',
    content: json['content'] ?? '',
    byteSize: (json['byteSize'] as num?)?.toInt() ?? 0,
    summary: json['summary'] ?? '',
    keyPoints: (json['keyPoints'] as List?)?.map((e) => e.toString()).toList() ?? [],
    chatHistory: (json['chatHistory'] as List?)
            ?.map((m) => DocChatMessage.fromJson(Map<String, dynamic>.from(m)))
            .toList() ??
        [],
    uploadedAt: DateTime.tryParse(json['uploadedAt'] ?? '') ?? DateTime.now(),
    isPdf: json['isPdf'] ?? false,
  );
}

class DocChatMessage {
  final String id;
  final String text;
  final bool isUser;
  final DateTime timestamp;
  final int charactersUsed; // Usage metric (FR-03)

  DocChatMessage({
    required this.id,
    required this.text,
    required this.isUser,
    required this.timestamp,
    this.charactersUsed = 0,
  });

  Map<String, dynamic> toJson() => {
    'id': id,
    'text': text,
    'isUser': isUser,
    'timestamp': timestamp.toIso8601String(),
    'charactersUsed': charactersUsed,
  };

  factory DocChatMessage.fromJson(Map<String, dynamic> json) => DocChatMessage(
    id: json['id'] ?? '',
    text: json['text'] ?? '',
    isUser: json['isUser'] ?? false,
    timestamp: DateTime.tryParse(json['timestamp'] ?? '') ?? DateTime.now(),
    charactersUsed: (json['charactersUsed'] as num?)?.toInt() ?? 0,
  );
}

class DocumentService extends ChangeNotifier {
  static final DocumentService _instance = DocumentService._internal();
  factory DocumentService() => _instance;
  DocumentService._internal() {
    _initializeSampleDocuments();
  }

  static const String _storageKey = 'uploaded_documents';
  final List<UploadedDoc> _documents = [];
  List<UploadedDoc> get documents => List.unmodifiable(_documents);

  Future<void> loadFromStorage() async {
    final raw = await StorageService().loadJson(_storageKey);
    if (raw is List && raw.isNotEmpty) {
      _documents
        ..clear()
        ..addAll(raw.map((d) => UploadedDoc.fromJson(Map<String, dynamic>.from(d))));
      notifyListeners();
    }
  }

  void _persist() {
    StorageService().saveJson(
      _storageKey,
      _documents.map((d) => d.toJson()).toList(),
    );
  }

  /// Extracts text locally from PDF bytes using Syncfusion PDF.
  String extractTextFromPdfBytes(Uint8List pdfBytes) {
    try {
      final document = PdfDocument(inputBytes: pdfBytes);
      final extractor = PdfTextExtractor(document);
      final extracted = extractor.extractText().trim();
      document.dispose();
      return extracted;
    } catch (e) {
      debugPrint('PDF text extraction error: $e');
      return '';
    }
  }

  void _initializeSampleDocuments() {
    _documents.add(
      UploadedDoc(
        id: 'doc_sample_1',
        name: 'Physics Ch 5: Rotational & Circular Motion.txt',
        content: '''
Physics Class 11 - Chapter 5: Rotational and Circular Motion.
1. Angular Displacement: When a body moves along a circular path, the angle swept out by the radius vector in a given time is called angular displacement (theta = s / r). Measured in radians.
2. Angular Velocity: The rate of change of angular displacement (omega = delta theta / delta t). Related to linear velocity by v = r * omega.
3. Centripetal Force: The inward force required to keep a body moving in a circular path (Fc = m * v^2 / r = m * r * omega^2).
4. Moment of Inertia (I): The rotational analogue of mass. For a point mass, I = m * r^2. For a solid cylinder, I = (1/2) * m * r^2.
5. Angular Momentum (L): L = r x p = I * omega. Law of conservation of angular momentum states that if net external torque is zero, total angular momentum remains constant (I1 * omega1 = I2 * omega2).
''',
        byteSize: 1024 * 3, // ~3 KB
        summary: 'Overview of rotational dynamics covering angular displacement, centripetal force equations, moment of inertia formulas, and conservation of angular momentum.',
        keyPoints: [
          'Angular displacement formula: theta = s / r (measured in radians).',
          'Linear vs Angular velocity link: v = r * omega.',
          'Centripetal Force equation: Fc = m * v^2 / r.',
          'Moment of inertia (I) is rotational mass: I = m * r^2.',
          'Conservation of Angular Momentum holds when net external torque = 0.',
        ],
        chatHistory: [
          DocChatMessage(
            id: 'm1',
            text: 'What is the relation between linear velocity and angular velocity?',
            isUser: true,
            timestamp: DateTime.now().subtract(const Duration(minutes: 15)),
          ),
          DocChatMessage(
            id: 'm2',
            text: 'According to Section 2 of your notes, linear velocity (v) is related to angular velocity (omega) by: v = r * omega, where r is the radius of the circular path.',
            isUser: false,
            timestamp: DateTime.now().subtract(const Duration(minutes: 15)),
            charactersUsed: 420,
          ),
        ],
        uploadedAt: DateTime.now().subtract(const Duration(hours: 2)),
      ),
    );
  }

  /// Summarizes document text or PDF file using Gemini
  Future<Map<String, dynamic>> summarizeDocument({
    required String docName,
    String docText = '',
    required int byteSize,
    Uint8List? pdfBytes,
  }) async {
    final maxMb = QuotaService.maxFileSizeMb;
    if (byteSize > maxMb * 1024 * 1024) {
      throw Exception('File size exceeds $maxMb MB limit. Please upload a smaller document.');
    }

    if (!QuotaService().canUploadDocument()) {
      final cap = QuotaService.maxDailyDocUploads;
      throw Exception('Daily document upload quota reached ($cap/$cap). Please try again tomorrow.');
    }

    final isPdf = pdfBytes != null || docName.toLowerCase().endsWith('.pdf');
    final base64Pdf = pdfBytes != null ? base64Encode(pdfBytes) : null;

    var resolvedText = docText.trim();
    if (resolvedText.isEmpty && pdfBytes != null) {
      resolvedText = extractTextFromPdfBytes(pdfBytes);
    }

    String summary = 'Document summary generated successfully.';
    List<String> keyPoints = ['Key point extracted from document.'];

    final List<Map<String, dynamic>> parts = [];
    if (base64Pdf != null && resolvedText.isEmpty) {
      parts.add({
        'inline_data': {
          'mime_type': 'application/pdf',
          'data': base64Pdf,
        }
      });
      parts.add({
        'text': '''
Summarize this academic PDF document ("$docName") and extract 4-6 high-yield key revision points.
Return ONLY valid JSON matching this structure:
{
  "summary": "2-3 concise summary sentences",
  "key_points": ["Point 1", "Point 2", "Point 3", "Point 4"]
}
'''
      });
    } else if (resolvedText.isNotEmpty) {
      final excerpt = resolvedText.length > 12000
          ? resolvedText.substring(0, 12000)
          : resolvedText;
      parts.add({
        'text': '''
Summarize this academic document ("$docName") and extract 4-6 high-yield key revision points.
Return ONLY valid JSON matching this structure:
{
  "summary": "2-3 concise summary sentences",
  "key_points": ["Point 1", "Point 2", "Point 3", "Point 4"]
}

Document:
"""
$excerpt
"""
'''
      });
    }

    bool aiSummarized = false;
    if (parts.isNotEmpty) {
      try {
        final rawText = await GeminiClient.generateContent(
          contents: [
            {'role': 'user', 'parts': parts}
          ],
          temperature: 0.3,
          jsonMode: true,
          timeout: const Duration(seconds: 6),
        );
        if (rawText != null && rawText.isNotEmpty) {
          final parsed = jsonDecode(GeminiClient.stripMarkdownFences(rawText));
          summary = parsed['summary'] ?? summary;
          keyPoints = (parsed['key_points'] as List?)?.map((e) => e.toString()).toList() ?? keyPoints;
          aiSummarized = true;
        }
      } catch (e) {
        debugPrint('Gemini summary parsing error: $e');
      }

      // Tier 2 Free AI Summary if Gemini unavailable & we have text
      if (!aiSummarized && resolvedText.isNotEmpty) {
        try {
          final excerpt = resolvedText.length > 3500
              ? resolvedText.substring(0, 3500)
              : resolvedText;
          final freeText = await GeminiClient.callFreeOpenAi(
            messages: [
              {
                'role': 'system',
                'content': 'Return ONLY valid JSON with "summary" and "key_points" (list of 4 strings).'
              },
              {
                'role': 'user',
                'content': 'Summarize "$docName":\n$excerpt',
              },
            ],
            jsonMode: true,
          );
          if (freeText != null && freeText.isNotEmpty) {
            final parsed = jsonDecode(freeText);
            summary = parsed['summary'] ?? summary;
            keyPoints = (parsed['key_points'] as List?)?.map((e) => e.toString()).toList() ?? keyPoints;
            aiSummarized = true;
          }
        } catch (e) {
          debugPrint('Free AI summary error: $e');
        }
      }
    }

    if (!aiSummarized) {
      summary = 'Document processed and indexed for exam preparation.';
      if (resolvedText.isNotEmpty) {
        keyPoints = resolvedText
            .split('\n')
            .where((l) => l.trim().length > 10)
            .take(5)
            .toList();
      } else {
        keyPoints = [
          'Document: $docName (${(byteSize / 1024).toStringAsFixed(1)} KB)',
          'Ready for study and review',
        ];
      }
    }

    final doc = UploadedDoc(
      id: 'doc_${DateTime.now().millisecondsSinceEpoch}',
      name: docName,
      content: resolvedText.isNotEmpty
          ? resolvedText
          : 'PDF Document ($docName, ${(byteSize / 1024).toStringAsFixed(1)} KB)',
      byteSize: byteSize,
      summary: summary,
      keyPoints: keyPoints,
      chatHistory: [],
      uploadedAt: DateTime.now(),
      base64Pdf: base64Pdf,
      isPdf: isPdf,
    );

    _documents.insert(0, doc);
    QuotaService().consumeDocUpload();
    _persist();
    notifyListeners();

    return {
      'document': doc,
      'summary': summary,
      'keyPoints': keyPoints,
    };
  }

  /// Selects the most relevant chunks from a long document using keyword overlap.
  String _selectRelevantExcerpt(String content, String question, {int maxChars = 3500}) {
    if (content.length <= maxChars) return content;

    final tokens = question
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9\s]'), '')
        .split(RegExp(r'\s+'))
        .where((t) => t.length > 2)
        .toSet();

    final paragraphs = content.split(RegExp(r'\n\s*\n|\n'));
    final scored = <MapEntry<int, String>>[];
    for (final p in paragraphs) {
      final trimmed = p.trim();
      if (trimmed.isEmpty) continue;
      final lower = trimmed.toLowerCase();
      int score = 0;
      for (final t in tokens) {
        if (lower.contains(t)) score++;
      }
      scored.add(MapEntry(score, trimmed));
    }

    scored.sort((a, b) => b.key.compareTo(a.key));
    final buffer = StringBuffer();
    for (final entry in scored) {
      if (buffer.length + entry.value.length + 2 > maxChars) break;
      buffer.writeln(entry.value);
      buffer.writeln();
    }

    final result = buffer.toString().trim();
    return result.isNotEmpty ? result : content.substring(0, maxChars);
  }

  String? _detectQuestionFormat(String question, String? explicitFormat) {
    if (explicitFormat != null && explicitFormat.trim().isNotEmpty) {
      return explicitFormat.trim().toLowerCase();
    }
    final q = question.toLowerCase();
    final hasMcq = q.contains('mcq') || q.contains('multiple choice') || q.contains('ایم سی کیو');
    final hasShort = q.contains('short question') || q.contains('short answer') || q.contains('شارٹ');
    final hasLong = q.contains('long question') || q.contains('detailed question') || q.contains('descriptive') || q.contains('لانگ');
    final hasMix = q.contains('mix') || q.contains('all type') || q.contains('مکس');

    if (hasMix || ((hasMcq ? 1 : 0) + (hasShort ? 1 : 0) + (hasLong ? 1 : 0) > 1)) {
      return 'mixed';
    }
    if (hasMcq) return 'mcq';
    if (hasShort) return 'short';
    if (hasLong) return 'long';
    return null;
  }

  String _buildFormatInstruction(String? format) {
    switch (format) {
      case 'mcq':
        return '\nSTRICT FORMAT RULE: Generate ONLY 5 Multiple-Choice Questions (MCQs) strictly from this document, each with 4 options (A, B, C, D) and provide the Correct Answer + 1-line explanation. Do NOT include any short or long written questions.';
      case 'short':
        return '\nSTRICT FORMAT RULE: Generate ONLY 5 Short-Answer Questions strictly from this document, each followed by a concise 2–3 sentence model answer. Do NOT include any MCQs or long questions.';
      case 'long':
        return '\nSTRICT FORMAT RULE: Generate ONLY 3 Detailed Long-Answer / Descriptive Exam Questions strictly from this document, each followed by a structured multi-point model answer. Do NOT include any MCQs or short questions.';
      case 'mixed':
        return '\nSTRICT FORMAT RULE: Generate a Mixed Exam Paper strictly from this document divided into:\n- Section A: 3 Multiple-Choice Questions (MCQs with options A-D & answers)\n- Section B: 2 Short-Answer Questions (with concise 2–3 sentence answers)\n- Section C: 1 Detailed Long-Answer Question (with structured model answer).';
      default:
        return '';
    }
  }

  /// Generates crisp Q&A flashcards directly from an uploaded document.
  Future<List<Map<String, String>>> generateFlashcardsFromDoc(UploadedDoc doc) async {
    final excerpt = doc.content.length > 3500
        ? doc.content.substring(0, 3500)
        : doc.content;

    final prompt = '''
Create 5 high-yield study flashcards strictly from this document ("${doc.name}").
Return ONLY valid JSON matching this exact structure:
{
  "flashcards": [
    {
      "front": "Clear exam question or concept prompt?",
      "back": "Concise, accurate 1-2 sentence answer."
    }
  ]
}

Document:
"""
$excerpt
"""
''';

    // 1. Try Gemini fast
    if (GeminiClient.cleanApiKey.isNotEmpty) {
      try {
        final raw = await GeminiClient.generateContent(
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
        if (raw != null && raw.isNotEmpty) {
          final parsed = jsonDecode(GeminiClient.stripMarkdownFences(raw));
          final list = parsed['flashcards'] as List?;
          if (list != null && list.isNotEmpty) {
            return list
                .map((item) => {
                      'front': (item['front'] ?? '').toString().trim(),
                      'back': (item['back'] ?? '').toString().trim(),
                    })
                .where((m) => m['front']!.isNotEmpty && m['back']!.isNotEmpty)
                .toList();
          }
        }
      } catch (e) {
        debugPrint('Gemini flashcard generation error: $e');
      }
    }

    // 2. Try Free OpenAI fallback
    if (excerpt.trim().isNotEmpty) {
      try {
        final freeRaw = await GeminiClient.callFreeOpenAi(
          messages: [
            {
              'role': 'system',
              'content': 'Return ONLY valid JSON with a "flashcards" list of {"front": "...", "back": "..."} objects.'
            },
            {'role': 'user', 'content': prompt},
          ],
          jsonMode: true,
        );
        if (freeRaw != null && freeRaw.isNotEmpty) {
          final parsed = jsonDecode(freeRaw);
          final list = parsed['flashcards'] as List?;
          if (list != null && list.isNotEmpty) {
            return list
                .map((item) => {
                      'front': (item['front'] ?? '').toString().trim(),
                      'back': (item['back'] ?? '').toString().trim(),
                    })
                .where((m) => m['front']!.isNotEmpty && m['back']!.isNotEmpty)
                .toList();
          }
        }
      } catch (e) {
        debugPrint('Free AI flashcard generation error: $e');
      }
    }

    // 3. Instant deterministic fallback from keyPoints / content
    final fallback = <Map<String, String>>[];
    final sources = doc.keyPoints.isNotEmpty
        ? doc.keyPoints
        : doc.content
            .split('\n')
            .map((l) => l.trim())
            .where((l) => l.length > 15)
            .take(5)
            .toList();

    for (var i = 0; i < sources.length; i++) {
      final pt = sources[i].replaceAll('•', '').trim();
      final colonIdx = pt.indexOf(':');
      if (colonIdx > 2 && colonIdx < pt.length - 3) {
        final topic = pt.substring(0, colonIdx).trim();
        final detail = pt.substring(colonIdx + 1).trim();
        fallback.add({
          'front': 'What does "$topic" state or represent in ${doc.name}?',
          'back': detail,
        });
      } else {
        fallback.add({
          'front': 'Explain Key Point ${i + 1} from ${doc.name}:',
          'back': pt,
        });
      }
    }
    return fallback;
  }

  void logFlashcardGenerationInChat(String docId, String userPrompt, int count) {
    final docIndex = _documents.indexWhere((d) => d.id == docId);
    if (docIndex == -1) return;
    _appendChatMessage(
      docIndex,
      userPrompt,
      '✅ Generated **$count SM-2 Flashcards** from **"${_documents[docIndex].name}"** and added them to your **Study Notes** deck!',
      _documents[docIndex].totalCharacters,
    );
  }

  /// Grounded Document Q&A Chat (FR-03)
  Future<String> askDocumentChat({
    required String docId,
    required String question,
    required String language,
    String? questionFormat,
  }) async {
    final docIndex = _documents.indexWhere((d) => d.id == docId);
    if (docIndex == -1) return 'Document not found.';
    final doc = _documents[docIndex];

    if (!QuotaService().canMakeAiRequest()) {
      return '⚠️ Daily AI request limit reached. Resets at midnight.';
    }

    final effectiveFormat = _detectQuestionFormat(question, questionFormat);
    final formatInstruction = _buildFormatInstruction(effectiveFormat);
    final relevantExcerpt = effectiveFormat != null
        ? (doc.content.length > 5000 ? doc.content.substring(0, 5000) : doc.content)
        : _selectRelevantExcerpt(doc.content, question, maxChars: 6000);

    // Tier 1: Gemini
    if (GeminiClient.cleanApiKey.isNotEmpty) {
      final List<Map<String, dynamic>> parts = [];
      if (doc.isPdf && doc.base64Pdf != null && doc.content.startsWith('PDF Document (')) {
        parts.add({
          'inline_data': {
            'mime_type': 'application/pdf',
            'data': doc.base64Pdf,
          }
        });
        parts.add({
          'text': '''
You are an academic document tutor. Answer the student's request ONLY using the attached PDF document.$formatInstruction
If the requested topic is NOT present or cannot be inferred from this PDF, reply:
"This topic is not covered in your uploaded document."
Language: $language.
Request: $question
'''
        });
      } else {
        parts.add({
          'text': '''
You are an academic document tutor. Answer the student's request ONLY using the document excerpt below.$formatInstruction
If the requested topic is NOT present or cannot be inferred from the document text, reply:
"This topic is not covered in your uploaded document."
Language: $language.

Document ("${doc.name}"):
"""
$relevantExcerpt
"""

Request: $question
'''
        });
      }

      final answer = await GeminiClient.generateContent(
        contents: [
          {'role': 'user', 'parts': parts}
        ],
        temperature: 0.4,
        maxOutputTokens: 1600,
        timeout: const Duration(seconds: 6),
      );
      if (answer != null && answer.isNotEmpty) {
        QuotaService().consumeAiRequest();
        _appendChatMessage(docIndex, question, answer, relevantExcerpt.length);
        return answer;
      }
    }

    // Tier 2: Free Open AI Engine Grounded Q&A Fallback
    if (doc.content.trim().isNotEmpty) {
      final snippet = effectiveFormat != null
          ? (doc.content.length > 3000 ? doc.content.substring(0, 3000) : doc.content)
          : _selectRelevantExcerpt(doc.content, question, maxChars: 2800);
      final liveAnswer = await GeminiClient.callFreeOpenAi(
        messages: [
          {
            'role': 'system',
            'content':
                'You are an academic document tutor. Answer ONLY using the provided document excerpt.$formatInstruction If not covered, say "This topic is not covered in your uploaded document." Language: $language.'
          },
          {
            'role': 'user',
            'content': 'Document ("${doc.name}"):\n"""\n$snippet\n"""\n\nRequest: $question',
          },
        ],
      );
      if (liveAnswer != null && liveAnswer.isNotEmpty) {
        QuotaService().consumeAiRequest();
        _appendChatMessage(docIndex, question, liveAnswer, snippet.length);
        return liveAnswer;
      }
    }

    // Tier 3: Grounded Document Q&A Fallback (FR-03: answers ONLY from doc context)
    final answer = _extractGroundedDocAnswer(
      doc: doc,
      question: question,
      questionFormat: effectiveFormat,
    );
    QuotaService().consumeAiRequest();
    _appendChatMessage(docIndex, question, answer['text'] as String, answer['charactersUsed'] as int);
    return answer['text'] as String;
  }

  Map<String, dynamic> _extractGroundedDocAnswer({
    required UploadedDoc doc,
    required String question,
    String? questionFormat,
  }) {
    if (questionFormat != null) {
      final pts = doc.keyPoints.isNotEmpty
          ? doc.keyPoints
          : doc.content
              .split('\n')
              .map((l) => l.trim())
              .where((l) => l.length > 12)
              .take(5)
              .toList();
      final buf = StringBuffer();
      if (questionFormat == 'mcq') {
        buf.writeln('### MCQs from "${doc.name}"\n');
        for (var i = 0; i < pts.length; i++) {
          buf.writeln('**Q${i + 1}. Which statement accurately reflects concept ${i + 1} from "${doc.name}"?**');
          buf.writeln('- A) ${pts[i]}');
          buf.writeln('- B) The opposite of the stated principle holds under all conditions');
          buf.writeln('- C) None of the variables in this section are related');
          buf.writeln('- D) This rule is unrelated to the subject\n');
          buf.writeln('**Correct Answer:** A\n');
        }
      } else if (questionFormat == 'short') {
        buf.writeln('### Short-Answer Questions from "${doc.name}"\n');
        for (var i = 0; i < pts.length; i++) {
          final parts = pts[i].split(':');
          final head = parts.first.replaceAll('•', '').trim();
          buf.writeln('**Q${i + 1}. Briefly explain "$head" as covered in the document.**');
          buf.writeln('**Answer:** ${pts[i]}\n');
        }
      } else if (questionFormat == 'long') {
        buf.writeln('### Long-Answer Questions from "${doc.name}"\n');
        buf.writeln('**Q1. Provide a comprehensive explanation of the core concepts in "${doc.name}" along with their key takeaways.**');
        buf.writeln('**Model Answer:**\n${doc.summary}\n');
        for (final p in pts) {
          buf.writeln('- $p');
        }
      } else {
        buf.writeln('### Mixed Exam Paper from "${doc.name}"\n');
        if (pts.isNotEmpty) {
          buf.writeln('**Section A — MCQ:**');
          buf.writeln('**Q1. Which of the following is explicitly stated in "${doc.name}"?**');
          buf.writeln('- A) ${pts.first}\n- B) Unrelated hypothesis\n- C) Inverse assumption\n- D) None of these\n**Answer:** A\n');
        }
        buf.writeln('**Section B — Short Question:**');
        buf.writeln('**Q2. Summarize the primary takeaway of "${doc.name}".**');
        buf.writeln('**Answer:** ${doc.summary}\n');
        buf.writeln('**Section C — Long Question:**');
        buf.writeln('**Q3. Discuss all major points covered in "${doc.name}" in detail.**');
        buf.writeln('**Model Answer:**\n${pts.map((e) => '- $e').join('\n')}');
      }
      return {
        'text': buf.toString().trim(),
        'charactersUsed': doc.totalCharacters,
      };
    }
    final lowerQ = question.toLowerCase();
    final stopWords = {'what', 'is', 'the', 'of', 'and', 'in', 'to', 'a', 'an', 'are', 'for', 'with', 'on', 'how', 'why', 'describe', 'explain', 'tell', 'me', 'about'};
    final tokens = lowerQ
        .replaceAll(RegExp(r'[^a-zA-Z0-9\s]'), '')
        .split(RegExp(r'\s+'))
        .where((t) => t.length > 2 && !stopWords.contains(t))
        .toList();

    final lines = doc.content.split('\n').where((l) => l.trim().isNotEmpty).toList();
    final matchedLines = <String>[];

    for (final line in lines) {
      final lowerLine = line.toLowerCase();
      for (final t in tokens) {
        if (lowerLine.contains(t)) {
          if (!matchedLines.contains(line.trim())) {
            matchedLines.add(line.trim());
          }
          break;
        }
      }
    }

    if (matchedLines.isEmpty) {
      return {
        'text': 'This topic is not covered in your uploaded document.',
        'charactersUsed': 0,
      };
    }

    final matchedSection = matchedLines.join('\n\n');
    final responseText = '''
Based on your uploaded document "${doc.name}":

$matchedSection

(Grounded extraction: Referenced ${matchedSection.length} characters of your total ${doc.totalCharacters} document characters).
''';

    return {
      'text': responseText.trim(),
      'charactersUsed': matchedSection.length,
    };
  }

  void _appendChatMessage(int docIndex, String userText, String aiText, int charCount) {
    _documents[docIndex].chatHistory.add(
      DocChatMessage(
        id: DateTime.now().millisecondsSinceEpoch.toString(),
        text: userText,
        isUser: true,
        timestamp: DateTime.now(),
      ),
    );
    _documents[docIndex].chatHistory.add(
      DocChatMessage(
        id: (DateTime.now().millisecondsSinceEpoch + 1).toString(),
        text: aiText,
        isUser: false,
        timestamp: DateTime.now(),
        charactersUsed: charCount,
      ),
    );
    _persist();
    notifyListeners();
  }
}
