import 'package:flutter/foundation.dart';

import '../models/quiz_model.dart';
import '../models/user_profile.dart';
import 'adaptive_service.dart';
import 'gemini_client.dart';
import 'storage_service.dart';
import 'user_service.dart';

class ChatMessage {
  final String id;
  final String text;
  final bool isUser;
  final DateTime timestamp;
  final String? imageBase64;
  int feedback; // 0 = none, 1 = thumbs up, -1 = thumbs down

  ChatMessage({
    required this.id,
    required this.text,
    required this.isUser,
    required this.timestamp,
    this.imageBase64,
    this.feedback = 0,
  });

  Map<String, dynamic> toJson() => {
    'id': id,
    'text': text,
    'isUser': isUser,
    'timestamp': timestamp.toIso8601String(),
    'feedback': feedback,
  };

  factory ChatMessage.fromJson(Map<String, dynamic> json) => ChatMessage(
    id: (json['id'] ?? '').toString(),
    text: (json['text'] ?? '').toString(),
    isUser: json['isUser'] == true,
    timestamp: DateTime.tryParse(json['timestamp']?.toString() ?? '') ?? DateTime.now(),
    feedback: (json['feedback'] as num?)?.toInt() ?? 0,
  );
}

class AiTutorService {
  static final AiTutorService _instance = AiTutorService._internal();
  factory AiTutorService() => _instance;
  AiTutorService._internal();

  static const String _chatStorageKey = 'ai_tutor_history';

  // Google AI Studio / Gemini API Key (delegated to shared GeminiClient)
  static String get apiKey => GeminiClient.apiKey;
  static set apiKey(String value) => GeminiClient.apiKey = value;

  static void setApiKey(String key) {
    GeminiClient.apiKey = key.trim().replaceAll('"', '').replaceAll("'", "");
  }

  static void setModel(String model) {
    GeminiClient.activeModel = model.trim();
  }

  // Diagnostic tracking for live Gemini API calls
  static String? get lastApiError => GeminiClient.lastApiError;
  static int? get lastStatusCode => GeminiClient.lastStatusCode;

  static String _storageKeyForSubject(String subject) {
    final trimmed = subject.trim();
    if (trimmed.isEmpty ||
        trimmed == 'All Subjects' ||
        trimmed == 'تمام مضامین') {
      return '${_chatStorageKey}_all';
    }
    final slug = trimmed.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '_');
    return '${_chatStorageKey}_$slug';
  }

  Future<List<ChatMessage>> loadChatHistory({String subject = ''}) async {
    try {
      final key = _storageKeyForSubject(subject);
      final raw = await StorageService().loadJson(key);
      if (raw is List) {
        return raw
            .whereType<Map>()
            .map((m) => ChatMessage.fromJson(Map<String, dynamic>.from(m)))
            .toList();
      }
      // Backward compatibility: migrate legacy single-thread history for "All Subjects"
      if (key == '${_chatStorageKey}_all') {
        final legacy = await StorageService().loadJson(_chatStorageKey);
        if (legacy is List) {
          return legacy
              .whereType<Map>()
              .map((m) => ChatMessage.fromJson(Map<String, dynamic>.from(m)))
              .toList();
        }
      }
    } catch (e) {
      debugPrint('Failed to load chat history: $e');
    }
    return [];
  }

  Future<void> saveChatHistory(
    List<ChatMessage> messages, {
    String subject = '',
  }) async {
    final recent = messages.length > 60
        ? messages.sublist(messages.length - 60)
        : messages;
    await StorageService().saveJson(
      _storageKeyForSubject(subject),
      recent.map((m) => m.toJson()).toList(),
    );
  }

  // Feedback logging (FR-16)
  static final List<Map<String, dynamic>> feedbackLog = [];

  void recordFeedback({
    required String messageId,
    required int rating,
    String? comment,
  }) {
    feedbackLog.add({
      'messageId': messageId,
      'rating': rating, // 1 = positive, -1 = negative
      'comment':
          comment ?? (rating > 0 ? 'Helpful explanation' : 'Needs more detail'),
      'timestamp': DateTime.now(),
    });
  }

  Future<String> askTutor({
    required String question,
    required String
    studentLevel, // e.g. "FSc Part 1 / Medical" or full academic level
    required String language, // "English" or "Urdu"
    String?
    activeSubject, // e.g. "Database Systems", "Operating Systems", "Physics"
    UserProfile? profile,
    List<TopicPerformance>? weakTopics,
    List<ChatMessage>? conversationHistory,
    String? imageBase64,
  }) async {
    final activeProfile = profile ?? UserService().profile;
    final activeWeakTopics = weakTopics ?? AdaptiveService().weakTopics;
    final activeLevel = studentLevel.isNotEmpty
        ? studentLevel
        : activeProfile.academicLevelString;

    final personalizedPrompt = _buildPersonalizedAcademicPrompt(
      profile: activeProfile,
      weakTopics: activeWeakTopics,
      studentLevel: activeLevel,
      language: language,
      activeSubject: activeSubject,
    );

    // Build recent multi-turn context (excluding welcome message)
    final recentHistory = (conversationHistory ?? const <ChatMessage>[])
        .where((m) => m.id != 'welcome' && m.text.trim().isNotEmpty)
        .toList();
    final historyWindow = recentHistory.length > 8
        ? recentHistory.sublist(recentHistory.length - 8)
        : recentHistory;

    // 1. Tier 0/1: Live Groq / Google Gemini API (via shared GeminiClient)
    if (GeminiClient.cleanApiKey.isNotEmpty || GeminiClient.groqApiKey.isNotEmpty) {
      try {
        final contents = <Map<String, dynamic>>[];
        for (final msg in historyWindow) {
          contents.add({
            'role': msg.isUser ? 'user' : 'model',
            'parts': [
              {'text': msg.text}
            ],
          });
        }
        final userParts = <Map<String, dynamic>>[
          {'text': question},
        ];
        if (imageBase64 != null && imageBase64.isNotEmpty) {
          userParts.add({
            'inlineData': {'mimeType': 'image/jpeg', 'data': imageBase64},
          });
        }
        contents.add({'role': 'user', 'parts': userParts});

        final liveResult = await GeminiClient.generateContent(
          contents: contents,
          systemInstruction: personalizedPrompt,
          temperature: 0.7,
          maxOutputTokens: 4096,
          timeout: imageBase64 != null
              ? const Duration(seconds: 25)
              : const Duration(seconds: 18),
        );
        if (liveResult != null && liveResult.trim().isNotEmpty) {
          return liveResult;
        }
      } catch (e) {
        debugPrint(
          'Gemini live call failed or timed out: $e. Falling back to free AI engine.',
        );
      }
    }

    // 2. Tier 2: Free Zero-Key Open AI Engine with multi-turn context
    try {
      final messages = <Map<String, String>>[
        {'role': 'system', 'content': personalizedPrompt},
        for (final msg in historyWindow)
          {'role': msg.isUser ? 'user' : 'assistant', 'content': msg.text},
        {'role': 'user', 'content': question},
      ];
      final freeAiResult = await GeminiClient.callFreeOpenAi(messages: messages);
      if (freeAiResult != null && freeAiResult.trim().isNotEmpty) {
        return freeAiResult;
      }
    } catch (e) {
      debugPrint(
        'Free Open AI engine failed or offline: $e. Falling back to offline syllabus engine.',
      );
    }

    // 3. Tier 3: High-Yield Academic Syllabus Knowledge Engine Fallback
    return _generateIntelligentAcademicExplanation(
      question: question,
      studentLevel: activeLevel,
      language: language,
      profile: activeProfile,
    );
  }

  /// Constructs a personalized, department-tailored, and adaptive pedagogical system instruction.
  String _buildPersonalizedAcademicPrompt({
    required UserProfile profile,
    required List<TopicPerformance> weakTopics,
    required String studentLevel,
    required String language,
    String? activeSubject,
  }) {
    final buffer = StringBuffer();
    buffer.writeln(
      'You are the Learnozi AI Study Companion & Specialized Academic Tutor.',
    );
    buffer.writeln('Answer Language: $language.');
    buffer.writeln('\n=== STUDENT ACADEMIC PROFILE & DEPARTMENT ===');
    buffer.writeln(
      'Name: ${profile.name.isNotEmpty ? profile.name : "Student"}',
    );
    buffer.writeln(
      'Education Tier: ${profile.educationType == EducationType.university ? "University Degree Program" : "School / College (Intermediate)"}',
    );

    if (profile.educationType == EducationType.university) {
      buffer.writeln('University: ${profile.universityName}');
      buffer.writeln('Degree Program / Discipline: ${profile.program}');
      buffer.writeln('Current Semester: ${profile.semester}');
    } else {
      buffer.writeln('Class / Grade: ${profile.schoolGrade}');
      buffer.writeln('Academic Stream / Group: ${profile.schoolCourse}');
    }
    buffer.writeln('Full Curriculum Descriptor: $studentLevel');

    if (activeSubject != null &&
        activeSubject.isNotEmpty &&
        activeSubject != 'All Subjects' &&
        activeSubject != 'تمام مضامین') {
      buffer.writeln('\n=== ENROLLED SUBJECT / ACTIVE COURSE FOCUS ===');
      buffer.writeln('Target Active Course: $activeSubject');
      buffer.writeln(
        'CRITICAL INSTRUCTION: Frame your explanation, code examples, formulas, and examination standards exclusively through the syllabus of "$activeSubject" for this student\'s level. Do not deviate into unrelated fields.',
      );
    }

    if (weakTopics.isNotEmpty) {
      final weakList = weakTopics
          .map(
            (w) =>
                '${w.subject}: ${w.topic} (${(w.accuracy * 100).toInt()}% accuracy)',
          )
          .join(', ');
      buffer.writeln('\n=== ADAPTIVE LEARNING & WEAK AREAS ===');
      buffer.writeln('Diagnosed Weak Topics from Adaptive Engine: $weakList');
      buffer.writeln(
        'CRITICAL ADAPTATION: If the student\'s question touches on or relates to any of these weak areas, provide extra foundational scaffolding, intuitive visual breakdowns, and explicitly highlight common exam pitfalls to resolve their learning gap.',
      );
    }

    buffer.writeln('\n=== STRICT PEDAGOGICAL CALIBRATION INSTRUCTIONS ===');
    buffer.writeln(
      'CRITICAL: DO NOT give generic or random chatbot responses like standard ChatGPT. Your answer must strictly align with the student\'s exact discipline, department, and semester level:',
    );

    if (profile.educationType == EducationType.school) {
      if (profile.schoolGrade.contains('9th') ||
          profile.schoolGrade.contains('10th') ||
          profile.schoolGrade.contains('Matric')) {
        buffer.writeln(
          '- TARGET: Pakistani Secondary School Certificate (Matric 9th/10th Board Exams - FBISE / Punjab / Sindh / KPK / Balochistan).',
        );
        buffer.writeln(
          '- DEPTH & TONE: Keep concepts foundational, intuitive, and textbook-oriented. Use clear everyday analogies.',
        );
        buffer.writeln(
          '- EXAM FORMAT: Structure for 2-3 mark Short Questions and 5-mark Long Questions with labeled points. Avoid advanced calculus or college-level terminology.',
        );
      } else {
        buffer.writeln(
          '- TARGET: Intermediate / Higher Secondary (FSc Pre-Medical, FSc Pre-Engineering, ICS, I.Com, FA).',
        );
        buffer.writeln(
          '- DEPTH & TONE: Emphasize board exam definitions, precise SI units, dimensional formulas, and structured derivations.',
        );
        if (profile.schoolCourse.toLowerCase().contains('medical')) {
          buffer.writeln(
            '- MEDICAL STREAM: Emphasize physiological mechanisms, cellular structures, biological terminology, and high-yield MDCAT entry test points.',
          );
        } else if (profile.schoolCourse.toLowerCase().contains('engineering')) {
          buffer.writeln(
            '- ENGINEERING STREAM: Emphasize vector calculus, physics free-body diagrams, mathematical proofs, and ECAT formulas.',
          );
        } else if (profile.schoolCourse.toLowerCase().contains('ics') ||
            profile.schoolCourse.toLowerCase().contains('computer')) {
          buffer.writeln(
            '- ICS STREAM: Emphasize C/C++ language loops, arrays, pointers, data types, and Board exam programming questions.',
          );
        } else if (profile.schoolCourse.toLowerCase().contains('commerce') ||
            profile.schoolCourse.toLowerCase().contains('i.com')) {
          buffer.writeln(
            '- COMMERCE STREAM: Emphasize double-entry bookkeeping, debit & credit rules, journal to ledger, and financial statements.',
          );
        }
      }
    } else {
      // University
      buffer.writeln(
        '- TARGET: Higher Education / University Level at ${profile.universityName} (${profile.program}, ${profile.semester}).',
      );
      buffer.writeln(
        '- DEPTH & TONE: Professional academic rigor. Use precise industry terminology, theoretical foundations, and university examination standards.',
      );

      final prog = profile.program.toLowerCase();
      if (prog.contains('computer') ||
          prog.contains('software') ||
          prog.contains('artificial intelligence') ||
          prog.contains('data science') ||
          prog.contains('it')) {
        buffer.writeln(
          '- CS/SE/IT DISCIPLINE: Provide production-quality, runnable code (C#, Python, C++, Java, or SQL) with proper syntax highlighting.',
        );
        buffer.writeln(
          '- Explain algorithm logic, state Big-O Time & Space Complexity explicitly, and discuss edge cases.',
        );
        buffer.writeln(
          '- Address relevant university topics (OOP, Data Structures, Operating Systems, DBMS/SQL, Computer Networks, Software Architecture).',
        );
      } else if (prog.contains('business') ||
          prog.contains('bba') ||
          prog.contains('accounting') ||
          prog.contains('finance') ||
          prog.contains('economics')) {
        buffer.writeln(
          '- BUSINESS/MANAGEMENT: Analyze using formal frameworks (SWOT, 4Ps, Porter\'s Five Forces, Accounting Equations, Financial Ratios).',
        );
      } else if (prog.contains('medical') ||
          prog.contains('mbbs') ||
          prog.contains('pharm') ||
          prog.contains('dpt')) {
        buffer.writeln(
          '- MEDICAL/HEALTH SCIENCES: Address anatomy, pathophysiology, clinical presentation, pharmacodynamics, and differential diagnoses.',
        );
      } else if (prog.contains('engineering') ||
          prog.contains('mechanical') ||
          prog.contains('electrical') ||
          prog.contains('civil')) {
        buffer.writeln(
          '- ENGINEERING DISCIPLINE: State governing differential equations, boundary conditions, free-body diagrams, and step-by-step engineering calculations with units.',
        );
      } else if (prog.contains('law') || prog.contains('llb')) {
        buffer.writeln(
          '- LAW/LEGAL STUDIES: Cite relevant statutory sections (Constitution of Pakistan 1973, PPC, CrPC) and legal doctrines.',
        );
      }
    }

    buffer.writeln('\n=== OUTPUT STRUCTURE ===');
    buffer.writeln(
      '1. ONLY if the student\'s message is purely a greeting (e.g. "hi", "salam", "hello", "kese ho") with NO academic question, greet them warmly by their name (${profile.name}), acknowledge their program (${profile.program.isNotEmpty ? profile.program : profile.academicLevelString}), and ask what topic or chapter they want to master.',
    );
    buffer.writeln('2. For ANY academic question (even short ones like "What is AI?"), NEVER reply with just a greeting — immediately answer the question thoroughly using:');
    buffer.writeln('   ### 1. Conceptual Breakdown & Syllabus Definition');
    buffer.writeln(
      '   ### 2. Practical Worked Exam Example (Worked Calculation, Complete Code Snippet, or Domain Case Study)',
    );
    buffer.writeln('   ### 3. 3-Point Revision Summary for Exam Prep');
    buffer.writeln(
      '3. Format code in clean markdown code blocks (```csharp, ```python, ```sql, etc.).',
    );
    buffer.writeln(
      '4. Format equations clearly without unreadable raw LaTeX backslash codes.',
    );
    buffer.writeln(
      '5. If language is Urdu or Roman Urdu, respond in natural academic Urdu with English terms in parentheses.',
    );

    return buffer.toString();
  }

  /// Curriculum-aligned academic knowledge engine (FR-02 & Registration Guide Section F)
  String _generateIntelligentAcademicExplanation({
    required String question,
    required String studentLevel,
    required String language,
    UserProfile? profile,
  }) {
    final q = question.toLowerCase();
    final bool isUrdu =
        language == 'Urdu' || RegExp(r'[\u0600-\u06FF]').hasMatch(question);

    final studentName = profile?.name.isNotEmpty == true
        ? profile!.name
        : 'Student';
    final department = (profile?.educationType == EducationType.university)
        ? (profile?.program.isNotEmpty == true
              ? '${profile!.program}${profile.semester.isNotEmpty ? " (${profile.semester})" : ""}'
              : studentLevel)
        : (profile?.schoolGrade.isNotEmpty == true
              ? '${profile!.schoolGrade}${profile.schoolCourse.isNotEmpty ? " • ${profile.schoolCourse}" : ""}'
              : studentLevel);

    // Greetings & Casual check
    final trimmed = q.trim();
    if (trimmed == 'hi' ||
        trimmed == 'hello' ||
        trimmed == 'hey' ||
        trimmed == 'salam' ||
        trimmed.contains('assalam') ||
        trimmed.contains('السلام') ||
        trimmed.contains('سلام') ||
        trimmed.contains('kese ho') ||
        trimmed.contains('kaise ho') ||
        trimmed.contains('kia hal') ||
        trimmed.contains('kya hal') ||
        trimmed.contains('who are you') ||
        trimmed.contains('tum kon ho')) {
      if (isUrdu) {
        return '''
وعلیکم السلام $studentName! 🎓 میں آپ کا لرنوزی اے آئی اسٹڈی کمپینین ہوں۔
میں آپ کے شعبے ($department) کے نصاب کے مطابق کسی بھی موضوع، نظریے، کوڈ یا امتحانی سوال کو مرحلہ وار سمجھانے اور 3 نکاتی خلاصے کے ساتھ واضح کرنے کے لیے حاضر ہوں۔

آج آپ کس مضمون یا ٹاپک پر مطالعہ کرنا چاہتے ہیں؟ مجھے بتائیں، ہم مل کر تیاری کرتے ہیں!
''';
      } else {
        return '''
Walaikum Assalam! Hello! 🎓 I am your Learnozi AI Study Companion.
I am here to help you master any concept, formula, or exam topic for $studentLevel with step-by-step breakdowns and worked examples.

What subject or topic are you studying today? Feel free to ask any question!
''';
      }
    }

    // 00. Artificial Intelligence (AI), Machine Learning & Data Science Engine
    final bool isAiRequest = RegExp(
      r'\b(ai|artificial intelligence|machine learning|ml|deep learning|neural network|neural networks|nlp|natural language processing|computer vision|llm|chatgpt|expert system|generative ai)\b',
    ).hasMatch(q);

    if (isAiRequest) {
      if (isUrdu) {
        return '''
🎓 **مصنوعی ذہانت (Artificial Intelligence - AI) کی جامع امتحانی گائیڈ**
(نصاب: $studentLevel)

📌 **مرحلہ وار مفہوم اور بنیادی اقسام:**
1. **تعریف:** مصنوعی ذہانت (AI) کمپیوٹر سائنس کا وہ جدید شعبہ ہے جس کا مقصد ایسے ذہین کمپیوٹر سسٹمز بنانا ہے جو انسانی عقل کی طرح سوچنے، سیکھنے اور مسائل حل کرنے کی صلاحیت رکھتے ہوں (جیسے بصری شناخت، زبان کا فہم، اور خودکار فیصلے)۔
2. **بنیادی درجہ بندی:**
   - **محدود اے آئی (Narrow / Weak AI):** کسی ایک مخصوص کام کے لیے تربیت یافتہ (مثلاً چیٹ بوٹس، گوگل سرچ، فیس بک ریکمنڈیشن، سیری)۔
   - **عمومی اے آئی (General / Strong AI - AGI):** وہ مستقبل کی اے آئی جو انسانی سطح پر مختلف شعبوں میں خود مختار سوچ اور فہم رکھتی ہو۔
   - **سپر اے آئی (Super AI - ASI):** انسانی ذہانت سے بھی برتر متوقع نظام۔
3. **اے آئی، مشین لرننگ، اور ڈیپ لرننگ کا باہمی تعلق:**
   - **Artificial Intelligence:** سب سے وسیع چھتری ہے۔
   - **Machine Learning (ML):** وہ طریقہ کار جس میں کمپیوٹر ڈیٹا سے خود پیٹرن سیکھتا ہے (Supervised, Unsupervised, Reinforcement)۔
   - **Deep Learning (DL):** انسانی دماغ کی طرح کثیر پرتوں والے نیورل نیٹ ورکس (Neural Networks)۔

💡 **امتحانی عملی مثال (Supervised Learning):**
طالب علم کے مطالعہ کے اوقات اور امتحان پاس کرنے کے امکان کی پیشن گوئی:
```python
# Simple AI Classification using Python (Scikit-Learn)
from sklearn.linear_model import LogisticRegression
import numpy as np

# [مطالعہ کے گھنٹے, سابقہ اسکور]
X = np.array([[1, 40], [2, 50], [5, 75], [8, 90]])
y = np.array([0, 0, 1, 1])  # 0 = Fail, 1 = Pass

model = LogisticRegression()
model.fit(X, y)

# 6 گھنٹے پڑھائی پر پیشن گوئی
pred = model.predict([[6, 80]])
print("نتیجہ (1 = Pass, 0 = Fail):", pred[0])
```

🎯 **امتحان کی تیاری کے لیے 3 نکاتی خلاصہ:**
1. ٹورنگ ٹیسٹ (Turing Test - 1950) مشین کی ذہانت جانچنے کا بنیادی تاریخی پیمانہ ہے۔
2. روایتی پروگرامنگ (Rules + Data = Output) جبکہ مشین لرننگ (Data + Output = Rules) پر استوار ہے۔
3. اوور فٹنگ (Overfitting) اور الگورتھمک بائیس (Bias) امتحانات کے اہم ترین تکنیکی موضوعات ہیں۔
''';
      } else {
        return '''
🎓 **Artificial Intelligence (AI) - Comprehensive Academic Overview**
(Target Curriculum: $studentLevel)

📌 **Step 1: Core Definition & Foundations**
1. **Definition:** Artificial Intelligence (AI) is a subfield of Computer Science dedicated to creating systems capable of performing tasks that traditionally require human intelligence, including visual perception, speech recognition, decision-making, and contextual problem-solving. (Term coined by John McCarthy in 1956).
2. **Key Classifications of AI:**
   - **Narrow / Weak AI (ANI):** Specialized in executing a single, predefined task (e.g., Apple Siri, recommendation engines, autonomous driving subsystems, medical image diagnostic models). All existing modern AI is Narrow AI.
   - **General / Strong AI (AGI):** Hypothetical machines that possess human-level cognitive flexibility to understand, reason, and learn across any intellectual domain.
   - **Artificial Superintelligence (ASI):** A theoretical state where machine cognitive capabilities surpass all collective human intellect.
3. **The AI Hierarchy & Architecture:**
   **Artificial Intelligence** ⊃ **Machine Learning (ML)** ⊃ **Deep Learning (DL)**
   - **Machine Learning:** Statistical algorithms that optimize model weights from experience/data rather than explicit rule programming (Supervised, Unsupervised, Reinforcement Learning).
   - **Deep Learning:** Multi-layered Artificial Neural Networks (ANN, CNN for images, RNN/Transformers for NLP) capable of automatic hierarchical feature extraction from raw unstructured data.

💡 **Practical Exam Worked Example & Implementation:**
A cornerstone exam topic is Supervised Machine Learning classification:
```python
# Machine Learning: Binary Classification using Logistic Regression
from sklearn.linear_model import LogisticRegression
import numpy as np

# Features: [Daily Study Hours, Attendance Percentage]
X = np.array([[1, 50], [2, 60], [4, 75], [6, 85], [8, 95]])
y = np.array([0, 0, 1, 1, 1])  # Labels: 0 = At Risk, 1 = Cleared

model = LogisticRegression()
model.fit(X, y)

# Predict for a student with 5 study hours and 80% attendance
test_student = np.array([[5, 80]])
result = model.predict(test_student)
print("Exam Prediction (1=Cleared, 0=At Risk):", result[0])
```

🎯 **3-Point Revision Summary for Exam Prep:**
1. **The Turing Test (Alan Turing, 1950):** The foundational benchmark where an interrogator cannot distinguish machine responses from human responses.
2. **Core Paradigm Shift:** Traditional Software = `Rules + Data → Output`; Machine Learning = `Data + Output → Rules (Model)`.
3. **Critical Exam Concepts:** Overfitting (memorizing noise) vs Underfitting (too simple), Cost Function optimization (Gradient Descent), and Ethical AI (Bias & Fairness).
''';
      }
    }

    // 00b. Database Management Systems (DBMS) & SQL Engine
    final bool isDbRequest = RegExp(
      r'\b(dbms|database|sql|normalization|acid|relational|primary key|foreign key|rdbms|nosql)\b',
    ).hasMatch(q);
    if (isDbRequest) {
      return '''
🎓 **Database Management Systems (DBMS) & Relational Foundations**
(Target Curriculum: $studentLevel)

📌 **Step 1: Core Theoretical Principles**
1. **Relational Model & Keys:**
   - **Primary Key (PK):** A unique, non-null attribute identifying each record in a relation.
   - **Foreign Key (FK):** An attribute in one table referencing the Primary Key of another table, enforcing **Referential Integrity**.
2. **ACID Properties of Transactions:**
   - **Atomicity:** All operations within a transaction execute successfully, or none do (All-or-Nothing).
   - **Consistency:** Transactions move the database from one valid state to another, maintaining all schema constraints.
   - **Isolation:** Concurrent transaction executions yield the same state as serial execution.
   - **Durability:** Committed changes persist permanently even in system crashes.
3. **Database Normalization:**
   - **1NF:** Atomic attribute values; eliminates repeating groups.
   - **2NF:** In 1NF and removes partial dependency (all non-key attributes fully depend on candidate keys).
   - **3NF:** In 2NF and removes transitive dependency (non-key attributes do not depend on other non-key attributes).

💻 **Step 2: Practical SQL Schema & Query Example**
```sql
-- Creating normalized Student and Enrollment tables
CREATE TABLE Students (
    StudentID INT PRIMARY KEY,
    FullName VARCHAR(100) NOT NULL,
    Semester INT CHECK (Semester BETWEEN 1 AND 8)
);

CREATE TABLE Enrollments (
    EnrollmentID INT PRIMARY KEY,
    StudentID INT,
    CourseCode VARCHAR(10),
    FOREIGN KEY (StudentID) REFERENCES Students(StudentID) ON DELETE CASCADE
);

-- Query with INNER JOIN
SELECT S.FullName, E.CourseCode
FROM Students S
INNER JOIN Enrollments E ON S.StudentID = E.StudentID
WHERE S.Semester >= 6;
```

🎯 **3-Point Revision Summary for Exam Prep:**
1. **Normalization vs Denormalization:** Normalization eliminates update/insert/delete anomalies; Denormalization optimizes read latency in data warehouses.
2. **Indexing:** A table can have 1 Clustered Index (physical disk order) and multiple Non-Clustered Indexes (B-tree pointers).
3. **SQL DDL vs DML:** DDL (`CREATE`, `ALTER`, `DROP`) changes structure; DML (`SELECT`, `INSERT`, `UPDATE`, `DELETE`) manipulates data.
''';
    }

    // 00c. Operating Systems (OS) Engine
    final bool isOsRequest = RegExp(
      r'\b(operating system|deadlock|process|thread|cpu scheduling|paging|virtual memory|semaphore)\b',
    ).hasMatch(q);
    if (isOsRequest) {
      return '''
🎓 **Operating Systems Concepts & Process Management**
(Target Curriculum: $studentLevel)

📌 **Step 1: Step-by-Step Conceptual Breakdown**
1. **Processes vs Threads:**
   - **Process:** An independent program in execution with separate memory space, open file descriptors, and PCB (Process Control Block).
   - **Thread:** A lightweight dispatch unit sharing the process's code, data, and heap, but having its own private stack and registers.
2. **CPU Scheduling Algorithms:**
   - **FCFS (First-Come First-Served):** Non-preemptive; susceptible to the *Convoy Effect*.
   - **SJF / SRTF (Shortest Job First):** Optimal for minimizing Average Waiting Time.
   - **Round Robin (RR):** Preemptive scheduling using a fixed time slice (quantum); crucial for interactive systems.
3. **Deadlock Conditions (Coffman's 4 Necessary Conditions):**
   - **Mutual Exclusion:** Non-shareable resource allocation.
   - **Hold and Wait:** Process holding resources requests additional ones.
   - **No Preemption:** Resources can only be released voluntarily.
   - **Circular Wait:** Closed cycle of processes waiting on one another.

💡 **Practical Exam Scenario (Banker's Algorithm & Safe State):**
Total Resources = 10 units. Allocation = {P1: 3, P2: 2, P3: 2}. Total Allocated = 7 → Available = 10 - 7 = 3 units.
Any process with `Need <= Available` can execute, release its allocated units, and keep the system in a safe sequence.

🎯 **3-Point Revision Summary for Exam Prep:**
1. **Deadlock Strategies:** Prevention (break 1 of 4 conditions), Avoidance (Banker's algorithm), Detection & Recovery, or Ignorance.
2. **Thrashing:** System spends more time paging (swapping pages) than executing instructions due to insufficient frame allocation.
3. **Context Switch:** The state save and reload overhead incurred by the CPU when switching execution between processes.
''';
    }

    // 0. Computer Science & Programming Engine (C#, C++, Python, Java, SQL, OOP, Loops, Tables)
    final bool isCodeRequest =
        q.contains('program') ||
        q.contains('code') ||
        q.contains('c#') ||
        q.contains('csharp') ||
        q.contains('c sharp') ||
        q.contains('c++') ||
        q.contains('cpp') ||
        q.contains('python') ||
        q.contains('java') ||
        q.contains('javascript') ||
        q.contains('sql') ||
        q.contains('table of') ||
        (q.contains('table') && RegExp(r'\b\d+\b').hasMatch(q)) ||
        q.contains('loop') ||
        q.contains('for loop') ||
        q.contains('while loop') ||
        q.contains('function') ||
        q.contains('array') ||
        q.contains('oop') ||
        q.contains('inheritance') ||
        q.contains('polymorphism') ||
        q.contains('encapsulation') ||
        q.contains('abstraction') ||
        q.contains('factorial') ||
        q.contains('fibonacci') ||
        q.contains('prime') ||
        q.contains('palindrome');

    if (isCodeRequest) {
      // 0a. Mathematical / Multiplication Tables (e.g., "table of 5 in c#")
      if (q.contains('table')) {
        final match = RegExp(r'\b(\d+)\b').firstMatch(q);
        final int n = match != null ? (int.tryParse(match.group(1)!) ?? 5) : 5;

        final bool isPython = q.contains('python');
        final bool isCpp = q.contains('c++') || q.contains('cpp');
        final bool isJava = q.contains('java') && !q.contains('javascript');
        final bool isCsharp =
            q.contains('c#') ||
            q.contains('csharp') ||
            q.contains('c sharp') ||
            (!isPython && !isCpp && !isJava);

        if (isCsharp) {
          return '''
🎓 **C# Program: Display Multiplication Table of $n**
(Target Curriculum: $studentLevel)

📌 **Step 1: Program Logic & Explanation**
To display the mathematical table of $n in C#:
1. We declare an integer variable `number = $n`.
2. We use a standard `for` loop initialized at `i = 1`, running up to `i = 10`.
3. In each iteration, we multiply `number * i` and print the output using `Console.WriteLine()` with string interpolation `\$"..."`.

💻 **Step 2: Complete C# Source Code**
```csharp
using System;

namespace LearnoziProgramming
{
    class TableProgram
    {
        static void Main(string[] args)
        {
            int number = $n; // Number whose table is to be printed

            Console.WriteLine("========================================");
            Console.WriteLine(\$"      Multiplication Table of {number}");
            Console.WriteLine("========================================");

            // For loop iterating from 1 to 10
            for (int i = 1; i <= 10; i++)
            {
                int result = number * i;
                Console.WriteLine(\$"{number} x {i,2} = {result,2}");
            }

            Console.WriteLine("========================================");
            Console.WriteLine("Program executed successfully.");
            Console.ReadLine(); // Keeps console window open
        }
    }
}
```

🖥️ **Expected Program Output:**
```text
========================================
      Multiplication Table of $n
========================================
$n x  1 =  ${n * 1}
$n x  2 =  ${n * 2}
$n x  3 =  ${n * 3}
$n x  4 =  ${n * 4}
$n x  5 =  ${n * 5}
$n x  6 =  ${n * 6}
$n x  7 =  ${n * 7}
$n x  8 =  ${n * 8}
$n x  9 =  ${n * 9}
$n x 10 = ${n * 10}
========================================
Program executed successfully.
```

💡 **Alternative: Using a While Loop in C#**
```csharp
int i = 1;
while (i <= 10)
{
    Console.WriteLine(\$"{number} x {i} = {number * i}");
    i++;
}
```

🎯 **3-Point Revision Summary for Exam Prep:**
1. **Loop Construct:** A `for` loop is ideal because the iteration count (1 to 10) is predetermined.
2. **String Interpolation:** Modern C# `\$"..."` syntax provides safe, clean variable binding without string concatenation.
3. **Complexity:** Time Complexity is **O(1)** (constant 10 iterations); Space Complexity is **O(1)** (no extra dynamic memory allocated).
''';
        } else if (isPython) {
          return '''
🎓 **Python Program: Display Multiplication Table of $n**
(Target Curriculum: $studentLevel)

📌 **Step 1: Program Logic & Explanation**
In Python, we use the built-in `range(1, 11)` generator with a clean `for` loop and formatted f-strings.

💻 **Step 2: Python Source Code**
```python
# Program to print multiplication table of $n
number = $n

print(f"=== Multiplication Table of {number} ===")
for i in range(1, 11):
    print(f"{number} x {i:2d} = {number * i:2d}")
print("=========================================")
```

🖥️ **Expected Output:**
```text
=== Multiplication Table of $n ===
$n x  1 =  ${n * 1}
$n x  2 =  ${n * 2}
$n x  3 =  ${n * 3}
$n x  4 =  ${n * 4}
$n x  5 =  ${n * 5}
$n x  6 =  ${n * 6}
$n x  7 =  ${n * 7}
$n x  8 =  ${n * 8}
$n x  9 =  ${n * 9}
$n x 10 = ${n * 10}
=========================================
```

🎯 **3-Point Revision Summary for Exam Prep:**
1. `range(start, stop)` goes up to `stop - 1`. `range(1, 11)` generates 1 through 10.
2. `f"{i:2d}"` specifies 2-digit decimal field width for aligned columns.
3. Time & Space Complexity: **O(1)** runtime, **O(1)** auxiliary memory.
''';
        } else if (isCpp) {
          return '''
🎓 **C++ Program: Display Multiplication Table of $n**
(Target Curriculum: $studentLevel)

📌 **Step 1: Program Logic & Explanation**
In C++, we utilize `<iostream>` for console output and `<iomanip>` (`setw`) for column alignment.

💻 **Step 2: C++ Source Code**
```cpp
#include <iostream>
#include <iomanip>

using namespace std;

int main() {
    int number = $n;

    cout << "========================================" << endl;
    cout << "      Multiplication Table of " << number << endl;
    cout << "========================================" << endl;

    for (int i = 1; i <= 10; ++i) {
        cout << number << " x " << setw(2) << i << " = " << setw(2) << (number * i) << endl;
    }

    cout << "========================================" << endl;
    return 0;
}
```

🎯 **3-Point Revision Summary for Exam Prep:**
1. `setw(2)` from `<iomanip>` ensures numbers align nicely in exam terminal outputs.
2. Increment prefix `++i` is standard best practice in C++ loops.
3. Time Complexity: **O(1)**; Space Complexity: **O(1)**.
''';
        }
      }

      // 0b. Object-Oriented Programming (OOP)
      if (q.contains('oop') ||
          q.contains('inheritance') ||
          q.contains('polymorphism') ||
          q.contains('encapsulation') ||
          q.contains('abstraction')) {
        return '''
🎓 **Object-Oriented Programming (OOP) Principles & C# Implementation**
(Target Curriculum: $studentLevel)

📌 **Step 1: The 4 Core Pillars of OOP**
1. **Encapsulation:** Bundling fields and methods inside a class and restricting direct state access using properties with get/set accessors.
2. **Inheritance:** Enabling a subclass (`Dog`) to inherit methods and properties from a superclass (`Animal`) using `:` in C#.
3. **Polymorphism:** Allowing derived classes to override base behavior using `virtual` in the base class and `override` in the child class.
4. **Abstraction:** Hiding complex low-level implementation details and exposing only the essential public interface via `abstract` classes or `interface`s.

💻 **Step 2: Worked C# Example Demonstrating Inheritance & Polymorphism**
```csharp
using System;

namespace OOPDemo
{
    // 1. Base Class with Abstraction
    abstract class Animal
    {
        public string Name { get; set; }
        public Animal(string name) => Name = name;

        // Abstract method to be overridden
        public abstract void MakeSound();
    }

    // 2. Derived Class (Inheritance)
    class Dog : Animal
    {
        public Dog(string name) : base(name) { }

        // Polymorphic implementation
        public override void MakeSound()
        {
            Console.WriteLine(\$"{Name} says: Woof! Woof!");
        }
    }

    class Program
    {
        static void Main()
        {
            Animal pet = new Dog("Buddy");
            pet.MakeSound(); // Polymorphism in action
        }
    }
}
```

🎯 **3-Point Revision Summary for Exam Prep:**
1. An `abstract` class can contain implemented methods, whereas an `interface` contains only method contracts (prior to C# 8).
2. Use `override` keyword in C# to override a `virtual` or `abstract` method.
3. Access modifiers: `private` (same class), `protected` (class & subclasses), `public` (accessible everywhere).
''';
      }

      // 0c. General Programming / Coding Problem Solver
      final String codeLang = q.contains('python')
          ? 'Python'
          : (q.contains('c++') ? 'C++' : 'C#');
      final String codeFence = codeLang == 'C++' ? 'cpp' : (codeLang == 'C#' ? 'csharp' : 'python');
      final String sampleCode = codeLang == 'Python'
          ? '''def solve_syllabus_problem(data):
    for item in data:
        print(f"Processing item: {item}")

if __name__ == "__main__":
    print("Syllabus Solution: $question")
    solve_syllabus_problem([10, 20, 30, 40, 50])
    print("Completed successfully.")'''
          : codeLang == 'C++'
              ? '''#include <iostream>
#include <vector>
using namespace std;

int main() {
    cout << "Syllabus Solution: $question" << endl;
    vector<int> data = {10, 20, 30, 40, 50};
    for (int item : data) {
        cout << "Processing item: " << item << endl;
    }
    cout << "Completed successfully." << endl;
    return 0;
}'''
              : '''using System;

namespace LearnoziSolution
{
    class Program
    {
        static void Main(string[] args)
        {
            Console.WriteLine("Syllabus Solution: $question");

            int[] data = { 10, 20, 30, 40, 50 };
            foreach (var item in data)
            {
                Console.WriteLine(\$"Processing item: {item}");
            }

            Console.WriteLine("Completed successfully.");
        }
    }
}''';
      return '''
🎓 **$codeLang Programming Solution & Algorithm Breakdown**
(Target Curriculum: $studentLevel | Question: "$question")

📌 **Step 1: Algorithm & Logical Breakdown**
1. **Input Requirements:** Clarify data types, boundary constraints, and given inputs.
2. **Processing Strategy:** Apply appropriate control flow (loops, condition checks) to fulfill the syllabus requirement.
3. **Output Formatting:** Present results cleanly with proper labels and error handling.

💻 **Step 2: Complete $codeLang Implementation**
```$codeFence
$sampleCode
```

🎯 **3-Point Revision Summary for Exam Prep:**
1. Always validate inputs against boundary edge cases (zero, negative numbers, null values).
2. Document code with brief, meaningful comments for examination viva clarity.
3. State Time & Space Complexity explicitly when answering university exam questions.
''';
    }

    // 1. Newton's Laws / Mechanics
    if (q.contains('newton') ||
        q.contains('law of motion') ||
        (q.contains('force') && q.contains('mass'))) {
      if (isUrdu) {
        return '''
🎓 **نیوٹن کے حرکت کے قوانین کی تفصیلی وضاحت**
(طالب علم کی سطح: $studentLevel)

📌 **مرحلہ وار وضاحت:**
1. **پہلا قانون (جمود / Inertia):** کوئی بھی جسم اس وقت تک ساکن یا یکساں حرکت میں رہتا ہے جب تک کوئی بیرونی قوت (External Force) اس پر اثر انداز نہ ہو۔
2. **دوسرا قانون (F = m × a):** جب کسی جسم پر قوت لگائی جائے تو اس میں قوت کی سمت میں اسراع (Acceleration) پیدا ہوتا ہے، جو قوت کے راست متناسب اور ماس کے معکوس متناسب ہوتا ہے۔
3. **تیسرا قانون (Action & Reaction):** ہر عمل کا ردعمل برابر مگر مخالف سمت میں ہوتا ہے (F₁ = -F₂).

💡 **امتحانی عملی مثال:**
ایک 10 کلوگرام وزنی کار کو 20 نیوٹن کی افقی قوت سے دھکیلا جائے تو اسراع کیا ہوگا؟
- فارمولا: a = F / m
- حل: a = 20 / 10 = 2 m/s²

🎯 **امتحان کی تیاری کے لیے 3 نکاتی خلاصہ:**
1. نیوٹن کا پہلا قانون جمود (Inertia) کی تعریف پیش کرتا ہے۔
2. دوسرے قانون سے فورس کا ایس آئی یونٹ نیوٹن (1 N = 1 kg·m/s²) حاصل ہوتا ہے۔
3. عمل اور ردعمل کی قوتیں ہمیشہ دو مختلف اجسام پر ایک ہی وقت میں لگتی ہیں۔
''';
      } else {
        return '''
🎓 **Newton's Laws of Motion - Step-by-Step Academic Breakdown**
(Target Curriculum: $studentLevel)

📌 **Step 1: Conceptual Explanation**
1. **First Law (Law of Inertia):** An object remains at rest or in uniform motion along a straight line unless acted upon by a net external force.
2. **Second Law (Fundamental Equation of Dynamics):** The acceleration produced in a body is directly proportional to the applied net force and inversely proportional to its inertial mass:
   F = m × a = Δp / Δt
3. **Third Law (Action & Reaction):** To every action there is always an equal and opposite reaction (F_AB = -F_BA). Action and reaction never act on the same body, hence they do not cancel out.

💡 **Practical Worked Exam Example:**
Question: A force of 25 N acts on a cart of mass 5 kg initially at rest on a frictionless surface. Calculate the acceleration and its velocity after 4 seconds.
- Step 1: Calculate Acceleration:
  a = F / m = 25 N / 5 kg = 5 m/s²
- Step 2: Using First Equation of Motion (v_f = v_i + a × t):
  v_f = 0 + (5 × 4) = 20 m/s

🎯 **3-Point Revision Summary for Exam Prep:**
1. Inertia depends solely on mass; heavier objects resist changes in state more strongly.
2. Newton's 2nd Law connects force with rate of change of linear momentum (F = Δp / Δt).
3. Action-reaction pairs act on two different bodies simultaneously; forces in nature always occur in pairs.
''';
      }
    }

    // 2. Mitosis vs Meiosis / Biology
    if (q.contains('mitosis') ||
        q.contains('meiosis') ||
        q.contains('cell division')) {
      if (isUrdu) {
        return '''
🎓 **مائیٹوسس اور میوسس میں واضح فرق**
(نصاب: $studentLevel)

📌 **مرحلہ وار موازنہ:**
1. **مائیٹوسس (Mitosis):** جسمانی خلیات (Somatic Cells) میں واقع ہوتی ہے۔ اس کے نتیجے میں 2 ہم شکل ڈپلائیڈ (2n) خلیات بنتے ہیں۔ یہ نشوونما اور مرمت کے لیے لازمی ہے۔
2. **میوسس (Meiosis):** تولیدی خلیات (Germ Cells / Gametes) میں ہوتی ہے۔ اس میں دو مرحلہ وار تقسیمات ہوتی ہیں اور 4 ہیپلائیڈ (1n) خلیات پیدا ہوتے ہیں۔
3. **کراسنگ اوور (Crossing Over):** میوسس کے پروفیز-1 میں کروموسومز کے مابین جینیاتی مواد کا تبادلہ ہوتا ہے جس سے جینیاتی تنوع (Genetic Variation) جنم لیتا ہے۔

💡 **امتحانی عملی مثال:**
انسان کے خلیے میں 46 کروموسومز ہوتے ہیں:
- مائیٹوسس کے بعد: بننے والے دونوں خلیات میں 46، 46 کروموسومز برقرار رہتے ہیں۔
- میوسس کے بعد: سپرم یا اووم میں کروموسومز کی تعداد نصف ہو کر 23 رہ جاتی ہے۔

🎯 **3 نکاتی امتحانی خلاصہ:**
1. مائیٹوسس مساوی تقسیم ہے (2n → 2n)، جبکہ میوسس تخفیفی تقسیم ہے (2n → 1n)۔
2. کراسنگ اوور صرف میوسس میں ہوتی ہے، مائیٹوسس میں نہیں۔
3. مائیٹوسس 1 مرحلے پر مشتمل ہے جبکہ میوسس 2 مراحل (Meiosis I & II) پر مکمل ہوتی ہے۔
''';
      } else {
        return '''
🎓 **Mitosis vs Meiosis - Comprehensive Comparative Analysis**
(Target Curriculum: $studentLevel)

📌 **Step 1: Step-by-Step Explanation**
1. **Purpose & Location:**
   - Mitosis: Occurs in somatic (body) cells for growth, tissue repair, and asexual reproduction.
   - Meiosis: Occurs in germline cells to produce gametes (sperm and egg cells) for sexual reproduction.
2. **Daughter Cells & Ploidy Level:**
   - Mitosis: Produces 2 genetically identical diploid (2n) daughter cells.
   - Meiosis: Produces 4 genetically diverse haploid (1n) daughter cells through two successive nuclear divisions (Meiosis I and Meiosis II).
3. **Recombination & Crossing Over:**
   - In Prophase I of Meiosis, homologous chromosomes pair up (synapsis) and exchange non-sister chromatid segments (crossing over), creating genetic variation. Mitosis involves zero crossing over.

💡 **Practical Worked Exam Example:**
Scenario: A human cell with 46 chromosomes (2n) undergoes cell division.
- If it undergoes Mitosis (e.g., skin regeneration): It yields 2 daughter cells, each with exactly 46 chromosomes (2n).
- If it undergoes Meiosis (e.g., spermatogenesis): It yields 4 viable gametes, each containing 23 single chromosomes (1n).

🎯 **3-Point Revision Summary for Exam Prep:**
1. Ploidy Equation: Mitosis keeps ploidy (2n → 2n); Meiosis halves ploidy (2n → 1n).
2. Genetic Identity: Mitotic daughter cells are clones; meiotic gametes are recombinant.
3. Phases: Mitosis has 1 round of division; Meiosis requires 2 rounds (Reductional Meiosis I & Equational Meiosis II).
''';
      }
    }

    // 3. DNA Structure & Molecular Genetics
    if (q.contains('dna') ||
        q.contains('rna') ||
        q.contains('nucleotide') ||
        q.contains('genetic')) {
      return '''
🎓 **Molecular Structure of DNA (Watson-Crick Model)**
(Target Curriculum: $studentLevel)

📌 **Step 1: Step-by-Step Architectural Overview**
1. **Double Helix Framework:** DNA is composed of two polynucleotide chains wound around a central axis in a right-handed antiparallel helix (5' → 3' and 3' → 5').
2. **Nucleotide Building Blocks:** Each nucleotide consists of:
   - Deoxyribose pentose sugar
   - Inorganic phosphate group (forming the phosphodiester backbone)
   - Nitrogenous base (Adenine, Thymine, Guanine, Cytosine)
3. **Complementary Base Pairing (Chargaff's Rule):**
   - Adenine pairs specifically with Thymine via 2 Hydrogen bonds (A = T).
   - Guanine pairs with Cytosine via 3 Hydrogen bonds (G ≡ C).

💡 **Practical Worked Exam Example:**
Problem: If a double-stranded DNA sample contains 28% Cytosine (C), calculate the percentage of Thymine (T).
- By Chargaff's rule: %G = %C = 28%.
- Combined G + C = 28% + 28% = 56%.
- Remaining for A + T = 100% - 56% = 44%.
- Since %A = %T:
  %T = 44% / 2 = 22%

🎯 **3-Point Revision Summary for Exam Prep:**
1. The helical diameter is 2.0 nm, with 10 base pairs per 3.4 nm pitch turn.
2. G-C base pairs have 3 hydrogen bonds, making GC-rich DNA thermally more stable than AT-rich DNA.
3. DNA strands are antiparallel: replication always proceeds in the 5' → 3' direction.
''';
    }

    // 4. Data Structures / Binary Trees / Computer Science
    if (q.contains('tree') ||
        q.contains('binary search') ||
        q.contains('bst') ||
        q.contains('data structure') ||
        q.contains('stack') ||
        q.contains('queue')) {
      return '''
🎓 **Binary Search Trees (BST) & Data Structures**
(Target Curriculum: $studentLevel)

📌 **Step 1: Step-by-Step Concept Breakdown**
1. **BST Invariant Property:** For every node N:
   - All keys in the left subtree are strictly less than Key(N).
   - All keys in the right subtree are strictly greater than Key(N).
2. **Search & Insertion Complexity:**
   - Balanced Tree (AVL / Red-Black): Time complexity is O(log n).
   - Degenerate Tree (Skewed Linked List): Worst-case degradation to O(n).
3. **Tree Traversals:**
   - Inorder (Left, Root, Right): Produces keys in strictly sorted ascending order.
   - Preorder (Root, Left, Right): Ideal for cloning / serialization.
   - Postorder (Left, Right, Root): Ideal for bottom-up deletion / syntax evaluation.

💡 **Practical Worked Exam Example:**
Insert Sequence: [50, 30, 70, 20, 40] into an empty BST:
- Insert 50: Root node.
- Insert 30: 30 < 50 → Left child of 50.
- Insert 70: 70 > 50 → Right child of 50.
- Insert 20: 20 < 50, 20 < 30 → Left child of 30.
- Insert 40: 40 < 50, 40 > 30 → Right child of 30.
Inorder Traversal Output: 20, 30, 40, 50, 70 (Sorted!).

🎯 **3-Point Revision Summary for Exam Prep:**
1. A BST guarantees average search, insertion, and deletion in O(log n) time.
2. Performing an Inorder Traversal on a valid BST always yields a sorted sequence.
3. Tree height determines efficiency; self-balancing mechanisms prevent worst-case O(n) degeneration.
''';
    }

    // 5. Quadratic Equations / Mathematics
    if (q.contains('quadratic') ||
        q.contains('factorization') ||
        q.contains('algebra') ||
        q.contains('matrix') ||
        q.contains('derivative')) {
      return '''
🎓 **Quadratic Equations & Roots Diagnostic**
(Target Curriculum: $studentLevel)

📌 **Step 1: Foundational Theory**
1. **Standard Form:** Any second-degree polynomial equation expressed as:
   a·x² + b·x + c = 0 (where a ≠ 0)
2. **The Quadratic Formula:**
   x = [-b ± √(b² - 4ac)] / (2a)
3. **Discriminant Analysis (D = b² - 4ac):**
   - If D > 0: Two distinct, real roots.
   - If D = 0: Two equal (repeated), real roots.
   - If D < 0: Two complex conjugate roots.

💡 **Practical Worked Exam Example:**
Solve: x² - 7x + 12 = 0
- Method 1 (Factorization):
  Find two numbers whose product is +12 and sum is -7: (-3) and (-4).
  (x - 3)(x - 4) = 0 → x₁ = 3, x₂ = 4
- Method 2 (Formula Check):
  a = 1, b = -7, c = 12.
  D = (-7)² - 4(1)(12) = 49 - 48 = 1 > 0.
  x = [7 ± √1] / 2 = [7 ± 1] / 2 → x = 4 or 3.

🎯 **3-Point Revision Summary for Exam Prep:**
1. Sum of roots: S = α + β = -b/a; Product of roots: P = α·β = c/a.
2. The sign of the Discriminant (b² - 4ac) determines the nature and graphical intercepts of the parabola.
3. Factorization works when roots are rational; the quadratic formula works universally.
''';
    }

    // 5b. Direct Math / Arithmetic Expression Solver (Offline Calculator)
    final mathSolved = _trySolveSimpleArithmetic(question, isUrdu);
    if (mathSolved != null) {
      return mathSolved;
    }

    // 5c. Learnozi Architecture / SM-2 / Adaptive Learning
    if (q.contains('learnozi') ||
        q.contains('sm-2') ||
        q.contains('spaced repetition') ||
        q.contains('adaptive learning')) {
      return isUrdu
          ? '''
🎓 **لرنوزی (Learnozi) انٹیلی جنٹ اسٹڈی سسٹم آرکیٹیکچر**

📌 **1. بنیادی ٹیکنالوجیز اور الگورتھمز:**
- **SM-2 Spaced Repetition:** فلیش کارڈز کی دہرائی کے وقفے کو طالب علم کی یادداشت کے سکور (0 سے 5) اور Ease Factor کے مطابق خودکار طور پر ایڈجسٹ کرتا ہے۔
- **Adaptive Weak-Topic Engine:** ہر کوئز کے نتائج اور درستگی (<60%) کا تجزیہ کر کے کمزور عنوانات کی نشاندہی کرتا ہے اور اگلے ٹیسٹ میں ان پر خصوصی توجہ دیتا ہے۔
- **Grounded Document RAG:** اپلوڈ کردہ PDF اور نوٹس سے براہِ راست خلاصہ، اہم نکات، MCQs، شارٹ/لانگ سوالات اور فلیش کارڈز تیار کرتا ہے۔

🎯 **3 نکاتی خلاصہ:**
1. ملٹی ٹئیر AI آرکیٹیکچر آن لائن اور آف لائن دونوں صورتوں میں بلا تعطل کام کرتا ہے۔
2. پاکستانی بورڈز اور یونیورسٹی نصاب کے مطابق ذاتی نوعیت کی تیاری فراہم کرتا ہے۔
3. Pomodoro ٹائمر، سٹریک اور بیجز کے ذریعے مستقل مزاجی بڑھاتا ہے۔
'''
          : '''
🎓 **Learnozi Intelligent Academic Architecture**

📌 **1. Core Algorithmic Modules:**
1. **SuperMemo SM-2 Spaced Repetition:** Dynamically schedules flashcard review intervals using recall quality rating `q ∈ [0, 5]` and Ease Factor `EF' = EF + (0.1 - (5 - q) * (0.08 + (5 - q) * 0.02))`.
2. **Adaptive Weak-Topic Diagnostic Engine:** Evaluates topic-level quiz accuracy and flags sub-60% mastery areas for targeted remedial quizzes and extra tutor scaffolding.
3. **Grounded Document RAG & Exam Builder:** Extracts PDF/notes text locally via Syncfusion PDF to generate grounded answers, MCQs, Short/Long questions, and instant SM-2 flashcards.

🎯 **3-Point Revision Summary:**
1. Multi-tier AI failover (Gemini → Zero-Key LLM → Offline Syllabus Engine) ensures 100% uptime.
2. Tailored to Pakistani Intermediate Boards and University (BS) curricula in English & Urdu.
3. Combines active recall, adaptive testing, and Pomodoro focus tracking in one unified platform.
''';
    }

    // 5d. Data Structures & Algorithms (Stack, Queue, Linked List, Sorting, Big-O, Graph)
    if (RegExp(r'\b(dsa|data structure|data structures|stack|queue|linked list|array|sorting|quicksort|mergesort|bubble sort|binary search|big o|time complexity|bfs|dfs|hash)\b').hasMatch(q)) {
      return isUrdu
          ? '''
🎓 **ڈیٹا اسٹرکچرز اور الگورتھمز (DSA) — مکمل امتحانی گائیڈ**
(شعبہ: $department)

📌 **1. اہم ڈیٹا اسٹرکچرز کا موازنہ:**
- **Array بمقابلہ Linked List:** Array میں انڈیکس کے ذریعے رسائی `O(1)` تیز ہوتی ہے مگر سائز فکس ہوتا ہے؛ Linked List ڈائنامک میموری استعمال کرتی ہے اور شروع میں Insertion/Deletion `O(1)` میں کرتی ہے۔
- **Stack (LIFO):** آخری داخل ہونے والا عنصر پہلے نکلتا ہے (`push`, `pop` — `O(1)`، مثلاً Undo اور Recursion کال اسٹیک)۔
- **Queue (FIFO):** پہلے آنے والا عنصر پہلے نکلتا ہے (`enqueue`, `dequeue` — `O(1)`، مثلاً CPU اور پرنٹر شیڈولنگ)۔

💡 **2. اہم الگورتھمز کی Time Complexity:**
- **Binary Search:** Sorted ڈیٹا پر `O(log n)`۔
- **Merge Sort / Quick Sort (Avg):** `O(n log n)`۔
- **Bubble / Insertion Sort (Worst):** `O(n²)`۔

🎯 **امتحان کے لیے 3 نکاتی خلاصہ:**
1. تیز تلاش کے لیے Hash Table اوسطاً `O(1)` وقت لیتی ہے۔
2. گراف میں مختصر ترین راستے (Unweighted) کے لیے **BFS** (Queue) اور گہرائی میں تلاش کے لیے **DFS** (Stack/Recursion) استعمال ہوتا ہے۔
3. الگورتھم منتخب کرتے وقت ہمیشہ Time اور Space ٹریڈ آف چیک کریں۔
'''
          : '''
🎓 **Data Structures & Algorithms (DSA) — Examination Guide**
(Target Curriculum: $studentLevel)

📌 **1. Step-by-Step Structural Comparison:**
1. **Array vs. Linked List:**
   - **Array:** Contiguous memory; random access in `O(1)`, middle insertion/deletion in `O(n)`.
   - **Linked List:** Node-pointer structure; dynamic size; head insertion/deletion in `O(1)`, search in `O(n)`.
2. **Stack (LIFO) vs. Queue (FIFO):**
   - **Stack:** Last-In, First-Out (`push`, `pop`, `peek` in `O(1)`). Used in function call stacks, expression evaluation, and backtracking.
   - **Queue:** First-In, First-Out (`enqueue`, `dequeue` in `O(1)`). Used in BFS traversal, CPU task scheduling, and IO buffers.

💡 **2. Complexity Cheat-Sheet & Worked Example:**
- **Binary Search (Sorted Array):** Halves search space each step → `T(n) = O(log n)` (e.g., 1,024 elements take at most 10 comparisons!).
- **Merge Sort:** Guaranteed `O(n log n)` time, `O(n)` auxiliary space (stable).
- **Quick Sort:** `O(n log n)` average, `O(n²)` worst-case, `O(log n)` in-place stack space.

🎯 **3-Point Revision Summary for Exam Prep:**
1. Hash Tables achieve `O(1)` average lookup/insert using hash functions + collision handling (chaining or open addressing).
2. **BFS** uses a **Queue** (shortest unweighted path); **DFS** uses a **Stack / Recursion** (cycle detection, topological sort).
3. Always state both **Time Complexity** and **Auxiliary Space Complexity** in university exams.
''';
    }

    // 5e. Database Management Systems (DBMS, SQL, Normalization, ACID)
    if (RegExp(r'\b(dbms|database|sql|normalization|1nf|2nf|3nf|bcnf|acid|join|inner join|primary key|foreign key|nosql|transaction)\b').hasMatch(q)) {
      return isUrdu
          ? '''
🎓 **ڈیٹا بیس مینجمنٹ سسٹمز (DBMS & SQL) — امتحانی گائیڈ**

📌 **1. Normalization کے مراحل (ڈیٹا کی تکرار ختم کرنے کے لیے):**
- **1NF:** ہر سیل میں صرف ایک (Atomic) ویلیو ہو۔
- **2NF:** 1NF میں ہو اور کوئی Partial Dependency نہ ہو۔
- **3NF:** 2NF میں ہو اور کوئی Transitive Dependency (`A → B → C`) نہ ہو۔

💡 **2. ACID خصوصیات اور SQL Joins:**
- **ACID:** Atomicity (مکمل یا کچھ نہیں)، Consistency، Isolation، Durability (کیش کے بعد بھی ڈیٹا محفوظ)۔
- **INNER JOIN:** دونوں ٹیبلز کے یکساں ریکارڈز لاتا ہے؛ **LEFT JOIN** بائیں ٹیبل کے تمام ریکارڈز لاتا ہے۔

🎯 **3 نکاتی خلاصہ:**
1. **Primary Key** منفرد اور `NOT NULL` ہوتی ہے، جبکہ **Foreign Key** دو ٹیبلز کے درمیان تعلق بناتی ہے۔
2. Indexing (`B+ Tree`) سلیکٹ کوئریز کی رفتار تیز کرتی ہے۔
3. ٹرانزیکشنز کی حفاظت کے لیے ہمیشہ ACID اصول لاگو کیے جاتے ہیں۔
'''
          : '''
🎓 **Database Management Systems (DBMS & SQL) — Examination Guide**
(Target Curriculum: $studentLevel)

📌 **1. Core Theory — Normalization & Keys:**
- **Primary Key vs. Foreign Key:** A Primary Key uniquely identifies each tuple (`UNIQUE + NOT NULL`), whereas a Foreign Key enforces referential integrity by referencing another table's Primary Key.
- **Normalization Hierarchy:**
  - **1NF:** Atomic attribute values (no repeating groups).
  - **2NF:** 1NF + no *Partial Dependency* on a composite key.
  - **3NF:** 2NF + no *Transitive Dependency* (`Non-Key → Non-Key`).
  - **BCNF:** For every functional dependency `X → Y`, `X` must be a superkey.

💡 **2. ACID Transactions & SQL Join Example:**
- **ACID:** **A**tomicity (all-or-nothing), **C**onsistency (valid constraints), **I**solation (serializable concurrency), **D**urability (persisted via WAL logs).
- **Worked SQL Query:**
```sql
SELECT s.name, d.dept_name
FROM Students s
INNER JOIN Departments d ON s.dept_id = d.id
WHERE s.cgpa >= 3.5;
```

🎯 **3-Point Revision Summary for Exam Prep:**
1. Normalization eliminates Insertion, Update, and Deletion anomalies.
2. `INNER JOIN` returns matching rows only; `LEFT JOIN` preserves all left-table rows with `NULL`s for non-matches.
3. B+ Tree Indexes speed up `SELECT`/`WHERE` lookups (`O(log n)`) at a slight `INSERT`/`UPDATE` maintenance cost.
''';
    }

    // 5f. Operating Systems (Process, Thread, Deadlock, Scheduling, Virtual Memory)
    if (RegExp(r'\b(operating system|deadlock|process|thread|cpu scheduling|round robin|fcfs|sjf|paging|virtual memory|semaphore|mutex|kernel)\b').hasMatch(q)) {
      return '''
🎓 **Operating Systems (OS) — Core Concepts & Exam Breakdown**
(Target Curriculum: $studentLevel)

📌 **1. Process vs. Thread & CPU Scheduling:**
- **Process:** An independent program in execution with its own isolated PCB and virtual address space (heavier context switch).
- **Thread:** Lightweight execution unit within a process sharing code, heap, and open files while keeping its own stack and registers.
- **CPU Scheduling:**
  - **FCFS:** Non-preemptive queue; suffers from the *Convoy Effect*.
  - **SJF / SRTF:** Minimizes average waiting time; risks starvation of long jobs.
  - **Round Robin (RR):** Preemptive fixed time quantum `q` — ideal for interactive time-sharing systems.

💡 **2. Deadlock — The 4 Necessary Coffman Conditions:**
A deadlock occurs ONLY if all four hold simultaneously:
1. **Mutual Exclusion** (non-shareable resource)
2. **Hold and Wait** (holding one resource while waiting for another)
3. **No Preemption** (resources cannot be forcibly taken)
4. **Circular Wait** (`P1 → P2 → ... → Pn → P1`)

🎯 **3-Point Revision Summary for Exam Prep:**
1. Breaking **Circular Wait** (by imposing a global resource ordering) is the most practical deadlock prevention strategy.
2. **Paging** eliminates external fragmentation by mapping fixed-size logical pages to physical frames via a Page Table + TLB.
3. A **Mutex** enforces single-thread ownership lock; a **Counting Semaphore** coordinates access across `N` resource instances.
''';
    }

    // 5g. Computer Networks (OSI Model, TCP/UDP, HTTP/HTTPS, DNS, IP)
    if (RegExp(r'\b(osi|tcp|udp|network|networking|http|https|dns|ip address|subnet|protocol|router|routing)\b').hasMatch(q)) {
      return '''
🎓 **Computer Networks — OSI Model & Transport Protocols**
(Target Curriculum: $studentLevel)

📌 **1. The 7-Layer OSI Reference Model (Top → Bottom):**
7. **Application** (HTTP, HTTPS, DNS, SMTP — user network services)
6. **Presentation** (TLS encryption, compression, encoding)
5. **Session** (Dialog control & session checkpoints)
4. **Transport** (End-to-end segments: **TCP** / **UDP**, port addressing)
3. **Network** (Logical IP addressing & packet routing: **IP, ICMP, OSPF**)
2. **Data Link** (MAC framing, ARP, error detection via FCS/CRC, switches)
1. **Physical** (Raw bit transmission over fiber, copper, RF)

💡 **2. TCP vs. UDP Key Exam Comparison:**
- **TCP (Transmission Control Protocol):** Connection-oriented (3-Way Handshake: `SYN → SYN-ACK → ACK`), reliable ordering, congestion & flow control. Used for HTTPS, SSH, Email.
- **UDP (User Datagram Protocol):** Connectionless, minimal 8-byte header, low latency, no retransmission delay. Used for DNS, Live Video/Voice streaming, VoIP, Gaming.

🎯 **3-Point Revision Summary for Exam Prep:**
1. **DNS** resolves human-readable domain names (`learnozi.pk`) into IP addresses.
2. **HTTPS** secures HTTP over **TLS** (port `443`) providing confidentiality, integrity, and server authentication.
3. Routers operate at **Layer 3 (Network)** using IP; Switches operate at **Layer 2 (Data Link)** using MAC tables.
''';
    }

    // 5h. Software Engineering, Flutter & Web/REST APIs
    if (RegExp(r'\b(flutter|dart|stateless|stateful|widget|sdlc|agile|scrum|mvc|mvvm|rest api|software engineering)\b').hasMatch(q)) {
      return '''
🎓 **Software Engineering & Flutter Architecture — Exam Guide**
(Target Curriculum: $studentLevel)

📌 **1. Core Engineering & Flutter Principles:**
- **StatelessWidget vs. StatefulWidget (Flutter):**
  - `StatelessWidget`: Immutable configuration; rebuilds only when parent passes updated constructor arguments.
  - `StatefulWidget`: Separates immutable widget config from a persistent `State<T>` object that triggers reactive UI updates via `setState()` or `ListenableBuilder`.
- **SDLC & Agile Scrum:** Iterative development in 1–4 week **Sprints** with Product Backlog, Sprint Planning, Daily Standups, and Retrospectives — delivering working increments early.
- **RESTful APIs:** Stateless client-server communication over HTTP using resource URIs and standard verbs (`GET` read, `POST` create, `PUT/PATCH` update, `DELETE` remove) returning JSON status codes (`200 OK`, `201 Created`, `400 Bad Request`, `401 Unauthorized`, `500 Server Error`).

🎯 **3-Point Revision Summary for Exam Prep:**
1. Separation of Concerns (UI Screens vs. Business Logic Services vs. Data Models) ensures maintainable, testable apps.
2. Flutter's 3-tree architecture (**Widget → Element → RenderObject**) reuses RenderObjects for 60–120 FPS performance.
3. Always handle loading, success, offline fallback, and validation states cleanly in production applications.
''';
    }

    // 5i. Rotational & Circular Motion / Ohm's Law / Thermodynamics (Physics)
    if (RegExp(r'\b(rotation|rotational|circular motion|centripetal|angular|moment of inertia|torque|ohm|thermodynamics|voltage|current)\b').hasMatch(q)) {
      return '''
🎓 **Physics — Rotational Dynamics & Electromagnetism Guide**
(Target Curriculum: $studentLevel)

📌 **1. Fundamental Equations & Definitions:**
1. **Angular & Linear Link:** `v = r · ω` and `a_t = r · α` (where `θ` is in radians).
2. **Centripetal Force:** Inward radial force maintaining circular motion:
   `F_c = (m · v²) / r = m · r · ω²`
3. **Moment of Inertia & Torque:**
   - `I = Σ m_i · r_i²` (rotational analogue of mass `m`)
   - `τ = r × F = I · α` (SI unit: `N·m`)
4. **Conservation of Angular Momentum:** When net external torque `Στ_ext = 0`, `L = I · ω = constant` (`I₁ω₁ = I₂ω₂`).

💡 **2. Worked Exam Example:**
A `2 kg` stone rotates in a horizontal circle of radius `0.5 m` at `4 m/s`. Find the centripetal force:
- `F_c = (m · v²) / r = (2 × 4²) / 0.5 = 32 / 0.5 = 64 N` directed toward the center.

🎯 **3-Point Revision Summary for Exam Prep:**
1. Always convert angular speed from RPM to `rad/s` using `ω = (2π · N) / 60`.
2. Ice skaters spin faster when pulling arms inward because decreasing `r` lowers `I`, increasing `ω` to conserve `L = Iω`.
3. In electrical circuits, Ohm's Law states `V = I · R` and electrical power dissipated is `P = V · I = I²R`.
''';
    }

    // 5j. Chemistry & Biology High-Yield Topics
    if (RegExp(r'\b(photosynthesis|respiration|cell|osmosis|enzyme|acid|base|ph|covalent|ionic|periodic table|mole|molarity|organic chemistry)\b').hasMatch(q)) {
      return '''
🎓 **Natural Sciences (Chemistry & Biology) — High-Yield Exam Guide**
(Target Curriculum: $studentLevel)

📌 **1. Core Conceptual Breakdown:**
- **Chemical Bonding & pH (Chemistry):**
  - **Ionic Bond:** Complete electron transfer between metal & non-metal (`NaCl`, high melting point, conducts when molten/aqueous).
  - **Covalent Bond:** Shared electron pairs between non-metals (`H₂O`, `CH₄`, `CO₂`).
  - **pH Scale:** `pH = -log₁₀[H⁺]`; `< 7` Acidic, `= 7` Neutral, `> 7` Basic/Alkaline.
- **Photosynthesis vs. Cellular Respiration (Biology):**
  - **Photosynthesis (Chloroplast):** `6CO₂ + 6H₂O + Light → C₆H₁₂O₆ + 6O₂` (Light reactions in Thylakoids produce ATP/NADPH; Calvin Cycle in Stroma fixes carbon).
  - **Aerobic Respiration (Mitochondria):** `C₆H₁₂O₆ + 6O₂ → 6CO₂ + 6H₂O + ~36–38 ATP` (Glycolysis → Krebs Cycle → Electron Transport Chain).

🎯 **3-Point Revision Summary for Exam Prep:**
1. Enzymes act as biological catalysts by **lowering activation energy (`E_a`)** without being consumed.
2. Molarity `M = moles of solute / liters of solution` (`mol/L`).
3. Always write balanced stoichiometric equations with physical state symbols in board/university exams.
''';
    }

    // 6. Generic / Custom Question Handler (Cleanly extracts core topic title)
    final cleanTopic = question
        .replaceAll(
          RegExp(
            r'^(what is|what are|define|explain|describe|tell me about|how does|how to|write a note on)\s+',
            caseSensitive: false,
          ),
          '',
        )
        .replaceAll('?', '')
        .trim();
    final displayTopic = cleanTopic.isNotEmpty ? cleanTopic : question.trim();

    if (isUrdu) {
      return '''
🎓 **لرنوزی تعلیمی گائیڈ — $displayTopic**
(شعبہ: $department | طالب علم: $studentName)

📌 **1. بنیادی تعریف اور مرحلہ وار تشریح:**
- **$displayTopic** شعبہ $department کے نصاب کا ایک اہم امتحانی موضوع ہے۔
- **بنیادی تصور:** یہ موضوع کسی سسٹم یا مسئلے کے بنیادی اصولوں، ساخت (Structure) اور عملی اطلاق کی وضاحت کرتا ہے۔
- **امتحانی طریقہ کار:** امتحان میں اس سوال کے مکمل نمبر حاصل کرنے کے لیے سب سے پہلے جامع تعریف لکھیں، پھر اس کے اہم اجزاء یا مراحل کو نمبر وار بیان کریں۔

💡 **2. عملی امتحانی خاکہ (Model Answer Structure):**
1. **تعارف (Definition):** $displayTopic کا بنیادی مقصد اور معیاری تعریف۔
2. **اہم نکات / فارمولا:** اس کے بنیادی قواعد، شرائط اور تکنیکی پہلو۔
3. **عملی مثال:** روزمرہ یا نصابی مثال کے ذریعے وضاحت اور نتیجہ۔

🎯 **3. امتحان کے لیے 3 نکاتی خلاصہ:**
1. اہم اصطلاحات (Key Terms) کو ہیڈنگز کے ساتھ واضح لکھیں۔
2. جہاں ممکن ہو ڈایاگرام، فلو چارٹ یا مثال ضرور شامل کریں۔
3. مزید پریکٹس کے لیے **Quiz** ٹیب میں "$displayTopic" لکھ کر فوری ٹیسٹ حل کریں!
''';
    } else {
      return '''
🎓 **Academic Concept Guide — $displayTopic**
(Curriculum: $department | Student: $studentName)

📌 **1. Structured Exam Breakdown:**
1. **Formal Overview:**
   **$displayTopic** is a core analytical topic within **$department** assessments, testing both conceptual understanding and structured application.
2. **Key Mechanisms & Components:**
   - **Foundational Rule:** Identify the primary definition, inputs/assumptions, and governing relationship of *$displayTopic*.
   - **Operational Flow:** Break complex behavior into ordered stages (Initialization / Input → Core Transformation / Principle → Output / Verification).
   - **Constraints & Edge Cases:** Always note boundary conditions, limitations, or trade-offs to earn full analytical marks.

💡 **2. High-Scoring Exam Answer Template:**
- **Step 1 (Define):** Start with a crisp 2-sentence textbook definition of *$displayTopic*.
- **Step 2 (Illustrate):** Provide a labeled diagram, equation, or concrete domain example relevant to $department.
- **Step 3 (Conclude):** Summarize real-world utility and contrast with closely related concepts.

🎯 **3-Point Revision Summary for Exam Prep:**
1. Structure long answers with clear sub-headings: *Definition → Mechanism → Example → Advantages/Limitations*.
2. Highlight technical keywords and units clearly for examiners.
3. Tap the **Quiz** or **Flashcards** tab and enter **"$displayTopic"** to practice active recall right now!
''';
    }
  }

  /// Evaluates simple arithmetic queries offline (e.g. "What is 25 * 14?", "144 / 12").
  String? _trySolveSimpleArithmetic(String rawQuestion, bool isUrdu) {
    final match = RegExp(
      r'(-?\d+(?:\.\d+)?)\s*([+\-*/x×÷^])\s*(-?\d+(?:\.\d+)?)',
    ).firstMatch(rawQuestion);
    if (match == null) return null;
    // Avoid triggering on hyphenated chapter names like "1-2" inside long text unless math-like
    final lower = rawQuestion.toLowerCase();
    final hasOpWord = RegExp(r'[+*/×÷^]|solve|calculate|what is|kitna|کتنا|حل|=\s*\?').hasMatch(lower) ||
        RegExp(r'^\s*-?\d+(?:\.\d+)?\s*[+\-*/x×÷^]\s*-?\d+(?:\.\d+)?\s*\??\s*$').hasMatch(rawQuestion);
    if (!hasOpWord) return null;

    final a = double.tryParse(match.group(1)!);
    final op = match.group(2)!;
    final b = double.tryParse(match.group(3)!);
    if (a == null || b == null) return null;

    double result;
    String opName;
    switch (op) {
      case '+':
        result = a + b;
        opName = 'Addition';
        break;
      case '-':
        result = a - b;
        opName = 'Subtraction';
        break;
      case '*':
      case 'x':
      case '×':
        result = a * b;
        opName = 'Multiplication';
        break;
      case '/':
      case '÷':
        if (b == 0) {
          return isUrdu
              ? '⚠️ صفر (0) سے تقسیم ریاضی میں غیر متعین (Undefined) ہے۔'
              : '⚠️ Division by zero (`0`) is mathematically **undefined**.';
        }
        result = a / b;
        opName = 'Division';
        break;
      case '^':
        result = 1;
        if (b >= 0 && b == b.roundToDouble() && b <= 20) {
          for (var i = 0; i < b.toInt(); i++) {
            result *= a;
          }
          opName = 'Exponentiation';
        } else {
          return null;
        }
        break;
      default:
        return null;
    }

    String fmt(double v) =>
        v == v.roundToDouble() ? v.toInt().toString() : v.toStringAsFixed(4).replaceFirst(RegExp(r'0+$'), '').replaceFirst(RegExp(r'\.$'), '');

    final expr = '${fmt(a)} $op ${fmt(b)}';
    final ans = fmt(result);
    return isUrdu
        ? '🧮 **حساب کا نتیجہ:**\n\n`$expr = $ans`\n\n- پہلا عدد: `${fmt(a)}`\n- عمل: `$op` ($opName)\n- دوسرا عدد: `${fmt(b)}`\n- **درست جواب:** **$ans**'
        : '🧮 **Step-by-Step Calculation ($opName):**\n\n`$expr = $ans`\n\n- **First Operand:** `${fmt(a)}`\n- **Operation:** `$op` ($opName)\n- **Second Operand:** `${fmt(b)}`\n- **Final Answer:** **$ans**';
  }
}
