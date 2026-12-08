import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:file_picker/file_picker.dart';

import '../services/document_service.dart';
import '../services/quota_service.dart';
import '../services/user_service.dart';
import '../services/flashcard_service.dart';
import '../widgets/academic_markdown_view.dart';
import 'flashcards_screen.dart';
import 'quiz_screen.dart';

class DocumentChatScreen extends StatefulWidget {
  final String? initialDocId;
  final bool autoOpenNewDialog;
  const DocumentChatScreen({
    super.key,
    this.initialDocId,
    this.autoOpenNewDialog = false,
  });

  @override
  State<DocumentChatScreen> createState() => _DocumentChatScreenState();
}

class _DocumentChatScreenState extends State<DocumentChatScreen> {
  final _docService = DocumentService();
  final _quotaService = QuotaService();
  final _userService = UserService();

  final _textController = TextEditingController();
  final _scrollController = ScrollController();

  String? _selectedDocId;
  bool _isProcessing = false;
  bool _isUploading = false;

  @override
  void initState() {
    super.initState();
    if (_docService.documents.isNotEmpty) {
      _selectedDocId = widget.initialDocId ?? _docService.documents.first.id;
    }
    if (widget.autoOpenNewDialog) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _showNewDocDialog();
      });
    }
  }

  @override
  void dispose() {
    _textController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  UploadedDoc? get _currentDoc {
    if (_selectedDocId == null) return null;
    try {
      return _docService.documents.firstWhere((d) => d.id == _selectedDocId);
    } catch (_) {
      return null;
    }
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          _scrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOut,
        );
      }
    });
  }

  Future<void> _generateAndOpenFlashcards(
    UploadedDoc doc, {
    String? userPrompt,
  }) async {
    if (_isProcessing) return;
    setState(() => _isProcessing = true);
    _scrollToBottom();

    try {
      final generated = await _docService.generateFlashcardsFromDoc(doc);
      final flashService = FlashcardService();
      int added = 0;
      for (final card in generated.reversed) {
        final front = card['front']?.trim() ?? '';
        final back = card['back']?.trim() ?? '';
        if (front.isEmpty || back.isEmpty) continue;
        flashService.addFlashcard(
          category: 'Study Notes',
          front: front,
          back: back,
        );
        added++;
      }

      _docService.logFlashcardGenerationInChat(
        doc.id,
        userPrompt ?? 'Generate Flashcards from "${doc.name}"',
        added,
      );

      if (!mounted) return;
      setState(() => _isProcessing = false);

      await Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => FlashcardsScreen(
            initialCategory: 'Study Notes',
            generatedCount: added,
            sourceTitle: doc.name,
          ),
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _isProcessing = false);
      }
    }
  }

  Future<void> _handleQuickQuestionFormat(String format, String label) async {
    if (_selectedDocId == null || _isProcessing) return;
    if (!_quotaService.canMakeAiRequest()) {
      _showQuotaDialog();
      return;
    }
    setState(() => _isProcessing = true);
    _scrollToBottom();

    try {
      await _docService.askDocumentChat(
        docId: _selectedDocId!,
        question: label,
        language: _userService.profile.language,
        questionFormat: format,
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not generate answer: $e')),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isProcessing = false);
        _scrollToBottom();
      }
    }
  }

  Future<void> _handleSendMessage() async {
    final query = _textController.text.trim();
    if (query.isEmpty || _selectedDocId == null || _isProcessing) return;

    final lower = query.toLowerCase();
    final doc = _currentDoc;
    if (doc != null &&
        (lower.contains('flashcard') ||
            lower.contains('flash card') ||
            lower.contains('فلیش کارڈ'))) {
      _textController.clear();
      await _generateAndOpenFlashcards(doc, userPrompt: query);
      return;
    }

    if (!_quotaService.canMakeAiRequest()) {
      _showQuotaDialog();
      return;
    }

    _textController.clear();
    setState(() => _isProcessing = true);
    _scrollToBottom();

    try {
      await _docService.askDocumentChat(
        docId: _selectedDocId!,
        question: query,
        language: _userService.profile.language,
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not process query: $e')),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isProcessing = false);
        _scrollToBottom();
      }
    }
  }

  void _showNewDocDialog() {
    final nameController = TextEditingController();
    final contentController = TextEditingController();
    Uint8List? pickedBytes;
    String? pickedFileName;
    int pickedByteSize = 0;
    bool isPickingFile = false;
    String? modalError;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setModalState) {
          Future<void> choosePdf() async {
            setModalState(() {
              isPickingFile = true;
              modalError = null;
            });
            try {
              final file = await FilePicker.pickFile(
                type: FileType.custom,
                allowedExtensions: ['pdf', 'txt', 'md'],
              );
              if (file != null) {
                final bytes = await file.readAsBytes();
                final size = file.lengthSync() ?? bytes.length;
                if (!context.mounted) return;
                setModalState(() {
                  pickedBytes = bytes;
                  pickedFileName = file.name;
                  pickedByteSize = size;
                  if (nameController.text.trim().isEmpty) {
                    nameController.text = file.name.replaceAll(RegExp(r'\.[a-zA-Z0-9]+$'), '');
                  }
                  if (file.name.toLowerCase().endsWith('.txt') || file.name.toLowerCase().endsWith('.md')) {
                    try {
                      contentController.text = utf8.decode(bytes);
                    } catch (_) {}
                  }
                });
              }
            } catch (e) {
              debugPrint('File picker error: $e');
              if (context.mounted) {
                setModalState(() {
                  modalError = 'Device file picker notice: $e\n(If you just added packages, do a full app rebuild). You can also paste notes or load the sample below!';
                });
              }
            } finally {
              if (context.mounted) {
                setModalState(() => isPickingFile = false);
              }
            }
          }

          return Container(
            padding: EdgeInsets.only(
              left: 20,
              right: 20,
              top: 20,
              bottom: MediaQuery.of(context).viewInsets.bottom + 20,
            ),
            decoration: const BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
            ),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Row(
                        children: [
                          Icon(
                            Icons.picture_as_pdf_rounded,
                            color: Color(0xFFEF4444),
                            size: 24,
                          ),
                          SizedBox(width: 8),
                          Text(
                            'Upload PDF / Study Notes',
                            style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ],
                      ),
                      IconButton(
                        icon: const Icon(Icons.close_rounded),
                        onPressed: () => Navigator.pop(ctx),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Upload a PDF document from your phone or paste notes (Max 5 MB). The AI tutor analyzes the full document and answers your questions.',
                    style: TextStyle(color: Colors.grey.shade600, fontSize: 13),
                  ),
                  const SizedBox(height: 16),

                  if (modalError != null)
                    Container(
                      padding: const EdgeInsets.all(12),
                      margin: const EdgeInsets.only(bottom: 12),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFEF2F2),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: const Color(0xFFFECACA)),
                      ),
                      child: Row(
                        children: [
                          const Icon(Icons.info_outline_rounded, color: Color(0xFFDC2626), size: 18),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              modalError!,
                              style: const TextStyle(fontSize: 12, color: Color(0xFF991B1B)),
                            ),
                          ),
                        ],
                      ),
                    ),

                  // FILE PICKER CARD / BUTTON
                  InkWell(
                    onTap: isPickingFile ? null : choosePdf,
                    borderRadius: BorderRadius.circular(16),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
                      decoration: BoxDecoration(
                        color: pickedFileName != null ? const Color(0xFFF0FDF4) : const Color(0xFFE3F1EA),
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(
                          color: pickedFileName != null ? const Color(0xFF86EFAC) : const Color(0xFFB9DCC9),
                          width: 1.5,
                        ),
                      ),
                      child: Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(
                              color: pickedFileName != null ? const Color(0xFFDCFCE7) : const Color(0xFFE3F1EA),
                              shape: BoxShape.circle,
                            ),
                            child: Icon(
                              pickedFileName != null ? Icons.check_circle_rounded : Icons.upload_file_rounded,
                              color: pickedFileName != null ? const Color(0xFF16A34A) : const Color(0xFF0B6B4F),
                              size: 26,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  pickedFileName ?? 'Tap to Select PDF from Phone',
                                  style: TextStyle(
                                    fontWeight: FontWeight.bold,
                                    fontSize: 14,
                                    color: pickedFileName != null ? const Color(0xFF15803D) : const Color(0xFF0F1A16),
                                  ),
                                  overflow: TextOverflow.ellipsis,
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  pickedFileName != null
                                      ? 'Selected file • ${(pickedByteSize / (1024 * 1024)).toStringAsFixed(2)} MB • Tap to change'
                                      : 'Supports .pdf, .txt, .docx (Max 5 MB)',
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: pickedFileName != null ? const Color(0xFF16A34A) : const Color(0xFF0B6B4F),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          if (pickedFileName != null)
                            IconButton(
                              icon: const Icon(Icons.close_rounded, size: 20, color: Color(0xFF991B1B)),
                              tooltip: 'Remove File',
                              onPressed: () {
                                setModalState(() {
                                  pickedBytes = null;
                                  pickedFileName = null;
                                  pickedByteSize = 0;
                                });
                              },
                            )
                          else if (isPickingFile)
                            const SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(strokeWidth: 2, color: Color(0xFF0B6B4F)),
                            )
                          else
                            const Icon(Icons.arrow_forward_ios_rounded, size: 14, color: Color(0xFF0B6B4F)),
                        ],
                      ),
                    ),
                  ),

                  // Quick Demo Loader
                  Align(
                    alignment: Alignment.centerRight,
                    child: TextButton.icon(
                      onPressed: () {
                        setModalState(() {
                          nameController.text = 'CS301: Data Structures - Binary Search Trees';
                          contentController.text = '''Data Structures & Algorithms - Chapter 4: Binary Search Trees
1. Definition: A Binary Search Tree (BST) is a node-based binary tree data structure where each node has at most two children.
2. Property: For every node X, all elements in the left subtree are smaller than X (key < X.key), and all elements in the right subtree are greater than X (key > X.key).
3. Search Time Complexity: Average case O(log n), Worst case O(n) when unbalanced (skewed).
4. Balanced BST: AVL trees and Red-Black trees maintain O(log n) worst-case height via rotations.
5. In-order Traversal: Visiting left subtree, root, then right subtree yields values in sorted ascending order.
6. Insertion: Compare target with root, recursively branch left if smaller or right if greater until reaching an empty leaf position.''';
                          pickedFileName = 'CS301_Binary_Search_Trees.pdf';
                          pickedByteSize = 48 * 1024;
                          modalError = null;
                        });
                      },
                      icon: const Icon(Icons.auto_stories_rounded, size: 14, color: Color(0xFF0B6B4F)),
                      label: const Text(
                        'Load Sample Lecture Notes',
                        style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold, color: Color(0xFF0B6B4F)),
                      ),
                    ),
                  ),

                  Row(
                    children: [
                      const Expanded(child: Divider(color: Color(0xFFE3E6E1))),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                        child: Text(
                          pickedFileName != null ? 'DOCUMENT DETAILS' : 'OR PASTE TEXT MANUALLY',
                          style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Color(0xFF8A9590)),
                        ),
                      ),
                      const Expanded(child: Divider(color: Color(0xFFE3E6E1))),
                    ],
                  ),
                  const SizedBox(height: 12),

                  TextField(
                    controller: nameController,
                    decoration: InputDecoration(
                      labelText: 'Document / Chapter Title',
                      hintText: 'e.g. Chapter 4: Chemical Bonding Notes',
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                      prefixIcon: const Icon(Icons.title_rounded),
                    ),
                  ),
                  const SizedBox(height: 12),

                  if (pickedFileName == null)
                    TextField(
                      controller: contentController,
                      maxLines: 5,
                      decoration: InputDecoration(
                        labelText: 'Paste Document / Notes Text',
                        hintText: 'Paste the content of your PDF, book excerpt, or lecture notes here...',
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                        alignLabelWithHint: true,
                      ),
                    ),

                  const SizedBox(height: 18),
                  ElevatedButton(
                    onPressed: _isUploading || isPickingFile
                        ? null
                        : () async {
                            final rawContent = contentController.text.trim();

                            // If no file picked and no text entered, trigger file selection for user!
                            if (pickedBytes == null && rawContent.isEmpty) {
                              await choosePdf();
                              return;
                            }

                            final name = nameController.text.trim().isNotEmpty
                                ? nameController.text.trim()
                                : (pickedFileName != null
                                    ? pickedFileName!.replaceAll(RegExp(r'\.[a-zA-Z0-9]+$'), '')
                                    : 'Study Notes (${DateTime.now().hour}:${DateTime.now().minute.toString().padLeft(2, '0')})');

                            final byteSize = pickedBytes != null ? pickedByteSize : rawContent.length;
                            if (byteSize > 5 * 1024 * 1024) {
                              setModalState(() {
                                modalError = 'File exceeds 5 MB limit. Please select a smaller document.';
                              });
                              return;
                            }

                            Navigator.pop(ctx);
                            setState(() => _isUploading = true);

                            final messenger = ScaffoldMessenger.of(context);

                            try {
                              final res = await _docService.summarizeDocument(
                                docName: name,
                                docText: rawContent,
                                byteSize: byteSize,
                                pdfBytes: pickedBytes,
                              );
                              if (!mounted) return;
                              final doc = res['document'] as UploadedDoc;
                              setState(() {
                                _selectedDocId = doc.id;
                                _isUploading = false;
                              });
                              messenger.showSnackBar(
                                SnackBar(
                                  content: Text('Document "${doc.name}" processed & ready to chat!'),
                                  backgroundColor: const Color(0xFF059669),
                                  behavior: SnackBarBehavior.floating,
                                ),
                              );
                            } catch (e) {
                              if (!mounted) return;
                              setState(() => _isUploading = false);
                              messenger.showSnackBar(
                                SnackBar(
                                  content: Text(e.toString().replaceAll('Exception: ', '')),
                                  backgroundColor: Colors.red,
                                  behavior: SnackBarBehavior.floating,
                                ),
                              );
                            }
                          },
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF0B6B4F),
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    child: _isUploading
                        ? const SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(
                                (pickedBytes != null || pickedFileName != null)
                                    ? Icons.picture_as_pdf_rounded
                                    : (contentController.text.trim().isNotEmpty ? Icons.auto_awesome_rounded : Icons.file_upload_rounded),
                                size: 20,
                              ),
                              const SizedBox(width: 8),
                              Text(
                                (pickedBytes != null || pickedFileName != null)
                                    ? 'Upload & Analyze PDF'
                                    : (contentController.text.trim().isNotEmpty
                                        ? 'Process & Summarize Notes'
                                        : 'Select & Upload PDF Document'),
                                style: const TextStyle(fontWeight: FontWeight.bold),
                              ),
                            ],
                          ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    ).whenComplete(() {
      nameController.dispose();
      contentController.dispose();
    });
  }

  void _showQuotaDialog() {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Row(
          children: [
            Icon(Icons.bolt_rounded, color: Color(0xFFEF4444)),
            SizedBox(width: 8),
            Text('Daily Limit Reached'),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'You have used all free AI requests for today. This helps ensure fair usage under our free tier.',
              style: TextStyle(fontSize: 14, color: Color(0xFF4A5752)),
            ),
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: const Color(0xFFEEF0EC),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                _quotaService.getResetCountdownText(),
                style: const TextStyle(
                  fontWeight: FontWeight.bold,
                  color: Color(0xFF0F1A16),
                ),
              ),
            ),
          ],
        ),
        actions: [
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx),
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF0B6B4F),
            ),
            child: const Text('Got It', style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final doc = _currentDoc;

    return Scaffold(
      backgroundColor: const Color(0xFFF4F5F2),
      appBar: AppBar(
        backgroundColor: const Color(0xFFF4F5F2),
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        title: const Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Document Chat & Notes',
              style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w800,
                color: Color(0xFF0F1A16),
              ),
            ),
            Text(
              'Grounded strictly in your syllabus notes',
              style: TextStyle(fontSize: 11, color: Color(0xFF5B6762)),
            ),
          ],
        ),
        actions: [
          // Language Switcher Pill
          InkWell(
            onTap: () {
              _userService.toggleLanguage();
              setState(() {});
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text(
                    _userService.profile.language == 'Urdu'
                        ? 'اردو زبان منتخب ہو گئی ہے'
                        : 'Switched to English',
                  ),
                  duration: const Duration(seconds: 1),
                  behavior: SnackBarBehavior.floating,
                ),
              );
            },
            borderRadius: BorderRadius.circular(16),
            child: Container(
              margin: const EdgeInsets.symmetric(vertical: 12),
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
              decoration: BoxDecoration(
                color: const Color(0xFFE3F1EA),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: const Color(0xFFB9DCC9)),
              ),
              child: Row(
                children: [
                  const Icon(
                    Icons.translate_rounded,
                    size: 14,
                    color: Color(0xFF0B6B4F),
                  ),
                  const SizedBox(width: 4),
                  Text(
                    _userService.profile.language == 'Urdu' ? 'اردو' : 'EN',
                    style: const TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.bold,
                      color: Color(0xFF0B6B4F),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 4),
          IconButton(
            tooltip: 'Add Notes (Max 5MB)',
            icon: const Icon(
              Icons.add_circle_outline_rounded,
              color: Color(0xFF0B6B4F),
            ),
            onPressed: _showNewDocDialog,
          ),
          const SizedBox(width: 6),
        ],
      ),
      body: Column(
        children: [
          // Document Selector Tabs
          Container(
            height: 52,
            padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 12),
            color: Colors.white,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: _docService.documents.length,
              separatorBuilder: (_, _) => const SizedBox(width: 8),
              itemBuilder: (context, i) {
                final d = _docService.documents[i];
                final isSelected = d.id == _selectedDocId;
                return ChoiceChip(
                  label: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        d.isPdf ? Icons.picture_as_pdf_rounded : Icons.description_rounded,
                        size: 14,
                        color: isSelected
                            ? Colors.white
                            : (d.isPdf ? const Color(0xFFEF4444) : const Color(0xFF0B6B4F)),
                      ),
                      const SizedBox(width: 5),
                      Text(
                        d.name,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: isSelected
                              ? FontWeight.bold
                              : FontWeight.normal,
                          color: isSelected
                              ? Colors.white
                              : const Color(0xFF33403B),
                        ),
                      ),
                    ],
                  ),
                  selected: isSelected,
                  selectedColor: const Color(0xFF0B6B4F),
                  backgroundColor: const Color(0xFFEEF0EC),
                  onSelected: (val) {
                    if (val) setState(() => _selectedDocId = d.id);
                  },
                );
              },
            ),
          ),
          const Divider(height: 1, thickness: 1, color: Color(0xFFE3E6E1)),

          // Main Chat / Summary Area
          Expanded(
            child: doc == null
                ? Center(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        const Icon(
                          Icons.picture_as_pdf_rounded,
                          size: 54,
                          color: Color(0xFF8A9590),
                        ),
                        const SizedBox(height: 12),
                        const Text(
                          'No Document Selected',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                            color: Color(0xFF33403B),
                          ),
                        ),
                        const SizedBox(height: 10),
                        ElevatedButton.icon(
                          onPressed: _showNewDocDialog,
                          icon: const Icon(Icons.upload_file_rounded),
                          label: const Text('Upload PDF / Add Notes'),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFF0B6B4F),
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                          ),
                        ),
                      ],
                    ),
                  )
                : ListView(
                    controller: _scrollController,
                    padding: const EdgeInsets.all(16),
                    children: [
                      // Document Summary & Key Points Card
                      _buildSummaryCard(doc),
                      const SizedBox(height: 16),

                      // Document Usage Pill
                      Center(
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 6,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xFFEEF0EC),
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(color: const Color(0xFFE3E6E1)),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(
                                Icons.data_usage_rounded,
                                size: 14,
                                color: Color(0xFF5B6762),
                              ),
                              const SizedBox(width: 6),
                              Text(
                                '${doc.totalCharacters} chars loaded • ${(doc.byteSize / 1024).toStringAsFixed(1)} KB (Max 5MB)',
                                style: const TextStyle(
                                  fontSize: 11,
                                  color: Color(0xFF5B6762),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 16),

                      // Chat Messages
                      ...doc.chatHistory.map((m) => _buildChatBubble(m)),

                      if (_isProcessing)
                        const Padding(
                          padding: EdgeInsets.symmetric(vertical: 12),
                          child: Row(
                            children: [
                              SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Color(0xFF0B6B4F),
                                ),
                              ),
                              SizedBox(width: 10),
                              Text(
                                'Consulting document text...',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: Color(0xFF5B6762),
                                ),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
          ),

          // Quick Exam Question Format & Flashcards Bar
          if (doc != null)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
              decoration: const BoxDecoration(
                color: Colors.white,
                border: Border(top: BorderSide(color: Color(0xFFE3E6E1))),
              ),
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    _buildQuickFormatChip(
                      label: 'MCQs Only',
                      icon: Icons.check_circle_outline_rounded,
                      onTap: () => _handleQuickQuestionFormat(
                        'mcq',
                        'Generate 5 MCQs strictly from this document',
                      ),
                    ),
                    const SizedBox(width: 6),
                    _buildQuickFormatChip(
                      label: 'Short Questions',
                      icon: Icons.short_text_rounded,
                      onTap: () => _handleQuickQuestionFormat(
                        'short',
                        'Generate 5 Short-Answer Questions strictly from this document',
                      ),
                    ),
                    const SizedBox(width: 6),
                    _buildQuickFormatChip(
                      label: 'Long Questions',
                      icon: Icons.subject_rounded,
                      onTap: () => _handleQuickQuestionFormat(
                        'long',
                        'Generate 3 Detailed Long Questions strictly from this document',
                      ),
                    ),
                    const SizedBox(width: 6),
                    _buildQuickFormatChip(
                      label: 'Mixed Exam',
                      icon: Icons.assignment_outlined,
                      onTap: () => _handleQuickQuestionFormat(
                        'mixed',
                        'Generate a Mixed Exam (MCQs, Short & Long Questions) from this document',
                      ),
                    ),
                    const SizedBox(width: 6),
                    _buildQuickFormatChip(
                      label: 'Flashcards',
                      icon: Icons.style_rounded,
                      isAccent: true,
                      onTap: () => _generateAndOpenFlashcards(doc),
                    ),
                  ],
                ),
              ),
            ),

          // Message Input Bar
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              color: Colors.white,
              border: doc == null
                  ? const Border(top: BorderSide(color: Color(0xFFE3E6E1)))
                  : null,
            ),
            child: SafeArea(
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _textController,
                      decoration: InputDecoration(
                        hintText: _userService.profile.language == 'Urdu'
                            ? 'دستاویز کے بارے میں سوال پوچھیں...'
                            : 'Ask anything covered in this document...',
                        hintStyle: const TextStyle(
                          fontSize: 13.5,
                          color: Color(0xFF8A9590),
                        ),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(24),
                          borderSide: const BorderSide(
                            color: Color(0xFFE3E6E1),
                          ),
                        ),
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 10,
                        ),
                        filled: true,
                        fillColor: const Color(0xFFF4F5F2),
                      ),
                      onSubmitted: (_) => _handleSendMessage(),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    decoration: const BoxDecoration(
                      gradient: LinearGradient(
                        colors: [Color(0xFF0B6B4F), Color(0xFF0B6B4F)],
                      ),
                      shape: BoxShape.circle,
                    ),
                    child: IconButton(
                      icon: const Icon(
                        Icons.arrow_upward_rounded,
                        color: Colors.white,
                        size: 20,
                      ),
                      onPressed: _isProcessing ? null : _handleSendMessage,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSummaryCard(UploadedDoc doc) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0xFFE3E6E1)),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF0F1A16).withValues(alpha: 0.0),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(6),
                decoration: BoxDecoration(
                  color: const Color(0xFFE3F1EA),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: const Icon(
                  Icons.auto_stories_rounded,
                  size: 16,
                  color: Color(0xFF0B6B4F),
                ),
              ),
              const SizedBox(width: 8),
              const Expanded(
                child: Text(
                  'Auto-Generated Summary & Key Points',
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 13.5,
                    color: Color(0xFF0F1A16),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            doc.summary,
            style: const TextStyle(
              fontSize: 13,
              height: 1.4,
              color: Color(0xFF33403B),
            ),
          ),
          const SizedBox(height: 12),
          const Text(
            'High-Yield Key Takeaways:',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.bold,
              color: Color(0xFF5B6762),
            ),
          ),
          const SizedBox(height: 6),
          ...doc.keyPoints.map(
            (point) => Padding(
              padding: const EdgeInsets.symmetric(vertical: 2.5),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    '• ',
                    style: TextStyle(
                      color: Color(0xFF0B6B4F),
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  Expanded(
                    child: Text(
                      point,
                      style: const TextStyle(
                        fontSize: 12.5,
                        color: Color(0xFF33403B),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 14),
          const Divider(height: 1, color: Color(0xFFE3E6E1)),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: ElevatedButton.icon(
                  onPressed: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => QuizScreen(
                          initialTopic: doc.name,
                          documentContext: doc.content,
                        ),
                      ),
                    );
                  },
                  icon: const Icon(Icons.quiz_rounded, size: 15),
                  label: const Text(
                    'Take Quiz on Note',
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 11.5,
                    ),
                  ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF059669),
                    foregroundColor: Colors.white,
                    elevation: 0,
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              ElevatedButton.icon(
                onPressed: _isProcessing ? null : () => _generateAndOpenFlashcards(doc),
                icon: const Icon(Icons.style_rounded, size: 15),
                label: const Text(
                  'Make Flashcards',
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 11.5),
                ),
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF0B6B4F),
                  foregroundColor: Colors.white,
                  elevation: 0,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 10,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildChatBubble(DocChatMessage m) {
    return Align(
      alignment: m.isUser ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: 5),
        padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 11),
        constraints: BoxConstraints(
          maxWidth: MediaQuery.of(context).size.width * 0.78,
        ),
        decoration: BoxDecoration(
          color: m.isUser ? const Color(0xFF0B6B4F) : Colors.white,
          borderRadius: BorderRadius.circular(16).copyWith(
            bottomRight: m.isUser
                ? const Radius.circular(0)
                : const Radius.circular(16),
            bottomLeft: !m.isUser
                ? const Radius.circular(0)
                : const Radius.circular(16),
          ),
          border: m.isUser ? null : Border.all(color: const Color(0xFFE3E6E1)),
          boxShadow: [
            BoxShadow(
              color: const Color(0xFF0F1A16).withValues(alpha: 0.0),
              blurRadius: 6,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            m.isUser
                ? Text(
                    m.text,
                    style: const TextStyle(
                      fontSize: 13.5,
                      height: 1.4,
                      color: Colors.white,
                    ),
                  )
                : AcademicMarkdownView(
                    text: m.text,
                    baseStyle: const TextStyle(
                      fontSize: 13.5,
                      height: 1.55,
                      color: Color(0xFF0F1A16),
                    ),
                  ),
            if (!m.isUser && m.charactersUsed > 0) ...[
              const SizedBox(height: 6),
              Text(
                'Grounded in ${m.charactersUsed} doc characters',
                style: const TextStyle(fontSize: 10, color: Color(0xFF8A9590)),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildQuickFormatChip({
    required String label,
    required IconData icon,
    required VoidCallback onTap,
    bool isAccent = false,
  }) {
    return InkWell(
      borderRadius: BorderRadius.circular(20),
      onTap: _isProcessing ? null : onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6.5),
        decoration: BoxDecoration(
          color: isAccent ? const Color(0xFF0B6B4F) : const Color(0xFFF4F5F2),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: isAccent ? const Color(0xFF0B6B4F) : const Color(0xFFD5DBD7),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: 14,
              color: isAccent ? Colors.white : const Color(0xFF0B6B4F),
            ),
            const SizedBox(width: 5),
            Text(
              label,
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
                color: isAccent ? Colors.white : const Color(0xFF15211C),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
