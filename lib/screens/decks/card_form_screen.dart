import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/constants/app_colors.dart';
import '../../core/services/ai_service.dart';
import '../../core/services/api_key_store.dart';
import '../../core/utils/json_import_helper.dart';
import '../../models/card_model.dart';
import '../../providers/auth_provider.dart';
import '../../providers/cards_provider.dart';
import '../../providers/decks_provider.dart';
import '../../widgets/ai_prompt_dialog.dart';
import '../../widgets/app_bottom_sheet.dart';
import '../ai_import/ai_import_screen.dart';
import '../profile/api_keys_screen.dart';

/// Shows the "Yangi so'z qo'shish" modal bottom sheet matching the exact design.
Future<void> showAddWordModal(
  BuildContext context, {
  required String deckId,
  CardModel? card,
  int initialTab = 0,
}) {
  return showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    barrierColor: Colors.black.withValues(alpha: 0.45),
    sheetAnimationStyle: appSheetAnimationStyle,
    builder: (ctx) => RepaintBoundary(
      child: CardFormModal(deckId: deckId, card: card, initialTab: initialTab),
    ),
  );
}

/// Custom painter for dashed rounded border button
class DashedBorderPainter extends CustomPainter {
  final Color color;
  final double strokeWidth;
  final double dashPattern;
  final double gapPattern;
  final double radius;

  DashedBorderPainter({
    required this.color,
    this.strokeWidth = 1.2,
    this.dashPattern = 5.0,
    this.gapPattern = 4.0,
    this.radius = 14.0,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = strokeWidth
      ..style = PaintingStyle.stroke;

    final rrect = RRect.fromRectAndRadius(
      Rect.fromLTWH(0, 0, size.width, size.height),
      Radius.circular(radius),
    );
    final path = Path()..addRRect(rrect);

    for (final metric in path.computeMetrics()) {
      double start = 0;
      while (start < metric.length) {
        final end = (start + dashPattern).clamp(0.0, metric.length);
        canvas.drawPath(metric.extractPath(start, end), paint);
        start += dashPattern + gapPattern;
      }
    }
  }

  @override
  bool shouldRepaint(covariant DashedBorderPainter oldDelegate) {
    return oldDelegate.color != color ||
        oldDelegate.strokeWidth != strokeWidth ||
        oldDelegate.radius != radius;
  }
}

class CardFormModal extends StatefulWidget {
  final String deckId;
  final CardModel? card;
  final int initialTab;

  const CardFormModal({
    super.key,
    required this.deckId,
    this.card,
    this.initialTab = 0,
  });

  @override
  State<CardFormModal> createState() => _CardFormModalState();
}

class _CardFormModalState extends State<CardFormModal> {
  late int _selectedTab; // 0: Yangi so'z, 1: AI bilan, 2: JSON import

  // Single word controllers
  final _formKey = GlobalKey<FormState>();
  final _wordController = TextEditingController();
  final _translationController = TextEditingController();
  final _exampleController = TextEditingController();
  bool _isSubmitting = false;
  bool _isAutofilling = false;
  String? _aiPronunciation;
  String? _aiDefinition;
  String? _aiSynonyms;
  String? _aiAntonyms;
  String? _aiError;

  // AI tab controllers
  final _aiPromptController = TextEditingController();
  Map<AiProvider, String> _aiKeys = {};
  AiProvider? _aiProvider;
  bool _aiKeysLoaded = false;
  bool _isGeneratingAi = false;

  // JSON import controllers
  final _jsonController = TextEditingController();
  bool _isImporting = false;

  @override
  void initState() {
    super.initState();
    _selectedTab = widget.card != null ? 0 : widget.initialTab.clamp(0, 2);
    if (widget.card != null) {
      _wordController.text = widget.card!.word;
      _translationController.text = widget.card!.translation;
      _exampleController.text = widget.card!.exampleSentence ?? '';
      _aiPronunciation = widget.card!.pronunciation;
      _aiDefinition = widget.card!.definition;
      _aiSynonyms = widget.card!.synonyms;
      _aiAntonyms = widget.card!.antonyms;
    }
    _loadAiKeys();
  }

  @override
  void dispose() {
    _wordController.dispose();
    _translationController.dispose();
    _exampleController.dispose();
    _aiPromptController.dispose();
    _jsonController.dispose();
    super.dispose();
  }

  Future<void> _loadAiKeys() async {
    final keys = await ApiKeyStore.instance.readAll();
    final preferred = await ApiKeyStore.instance.preferredProvider();
    if (!mounted) return;
    setState(() {
      _aiKeys = keys;
      _aiKeysLoaded = true;
      if (_aiProvider == null || !keys.containsKey(_aiProvider)) {
        _aiProvider = keys.containsKey(preferred)
            ? preferred
            : (keys.keys.isEmpty ? null : keys.keys.first);
      }
    });
  }

  Future<void> _openApiKeys() async {
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const ApiKeysScreen()),
    );
    await _loadAiKeys();
  }

  Future<void> _handleAiAutofill() async {
    final word = _wordController.text.trim();
    if (word.isEmpty) {
      setState(() => _aiError = 'Avval inglizcha so\'zni kiriting');
      return;
    }

    if (!_aiKeysLoaded) await _loadAiKeys();
    if (!mounted) return;
    if (_aiKeys.isEmpty) {
      setState(() {
        _aiError =
            'AI ishlashi uchun avval Groq yoki Gemini API kalitini kiriting.';
      });
      return;
    }

    FocusScope.of(context).unfocus();
    setState(() {
      _isAutofilling = true;
      _aiError = null;
    });

    final orderedProviders = <AiProvider>[
      if (_aiProvider != null && _aiKeys.containsKey(_aiProvider))
        _aiProvider!,
      ..._aiKeys.keys.where((p) => p != _aiProvider),
    ];

    AiException? lastError;
    for (final provider in orderedProviders) {
      try {
        final filled = await AiService.autofillWord(
          provider: provider,
          apiKey: _aiKeys[provider]!,
          word: word,
        );
        if (!mounted) return;
        setState(() {
          _isAutofilling = false;
          _wordController.text = filled.word;
          _translationController.text = filled.translation;
          if (filled.example != null && filled.example!.trim().isNotEmpty) {
            _exampleController.text = filled.example!.trim();
          }
          _aiPronunciation = filled.pronunciation;
          _aiDefinition = filled.definition;
          _aiSynonyms = filled.synonyms;
          _aiAntonyms = filled.antonyms;
        });
        return;
      } on AiException catch (e) {
        lastError = e;
      } catch (_) {
        lastError = const AiException('AI javob bera olmadi. Qayta urinib ko\'ring.');
      }
    }

    if (!mounted) return;
    setState(() {
      _isAutofilling = false;
      _aiError = lastError?.message ?? 'AI tarjima topa olmadi';
    });
  }

  Future<void> _handleGenerateAiCards() async {
    final prompt = _aiPromptController.text.trim();
    if (prompt.isEmpty) {
      setState(() => _aiError = 'Mavzu yoki so\'rov matnini kiriting');
      return;
    }
    final provider = _aiProvider;
    final key = provider == null ? null : _aiKeys[provider];
    if (provider == null || key == null) {
      setState(() {
        _aiError = 'Avval Groq yoki Gemini API kalitini ulang.';
      });
      return;
    }

    final userId = context.read<AuthProvider>().user?.id;
    if (userId == null) return;

    FocusScope.of(context).unfocus();
    setState(() {
      _isGeneratingAi = true;
      _aiError = null;
    });

    try {
      await ApiKeyStore.instance.setPreferredProvider(provider);
      final words = await AiService.extractWords(
        provider: provider,
        apiKey: key,
        instruction: prompt,
      );
      if (!mounted) return;

      final cardsProv = context.read<CardsProvider>();
      final decksProv = context.read<DecksProvider>();
      final count = await cardsProv.bulkImportCards(
        userId: userId,
        deckId: widget.deckId,
        items: words.map((w) => w.toImportMap()).toList(),
      );
      if (count == 0) {
        throw const AiException('So\'zlar serverga saqlanmadi');
      }
      decksProv.updateCardCount(widget.deckId, count);

      if (!mounted) return;
      final messenger = ScaffoldMessenger.of(context);
      Navigator.pop(context);
      messenger.showSnackBar(
        SnackBar(
          content: Text('$count ta so\'z AI yordamida qo\'shildi ✨'),
          backgroundColor: AppColors.success,
          behavior: SnackBarBehavior.floating,
        ),
      );
    } on AiException catch (e) {
      if (mounted) {
        setState(() {
          _isGeneratingAi = false;
          _aiError = e.message;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _isGeneratingAi = false;
          _aiError = 'So\'z yaratishda xatolik yuz berdi.';
        });
      }
    }
  }

  Future<void> _pickFile() async {
    try {
      final files = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['json'],
      );
      if (files.isNotEmpty && files.first.path != null) {
        final file = File(files.first.path!);
        final content = await file.readAsString();
        if (!mounted) return;
        setState(() {
          _jsonController.text = content;
        });
      }
    } catch (e) {
      debugPrint('File picker error: $e');
    }
  }

  Future<void> _handleSaveSingle() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _isSubmitting = true);

    final auth = context.read<AuthProvider>();
    final cardsProv = context.read<CardsProvider>();
    final decksProv = context.read<DecksProvider>();

    final word = _wordController.text.trim();
    final translation = _translationController.text.trim();
    final example = _exampleController.text.trim();

    if (widget.card != null) {
      await cardsProv.updateCard(
        cardId: widget.card!.id,
        deckId: widget.deckId,
        word: word,
        translation: translation,
        exampleSentence: example,
        pronunciation: _aiPronunciation,
        definition: _aiDefinition,
        synonyms: _aiSynonyms,
        antonyms: _aiAntonyms,
      );
    } else {
      final userId = auth.user?.id;
      if (userId != null) {
        final added = await cardsProv.addCard(
          userId: userId,
          deckId: widget.deckId,
          word: word,
          translation: translation,
          exampleSentence: example,
          pronunciation: _aiPronunciation,
          definition: _aiDefinition,
          synonyms: _aiSynonyms,
          antonyms: _aiAntonyms,
        );
        if (added == null) {
          if (mounted) {
            setState(() => _isSubmitting = false);
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text('So\'zni saqlab bo\'lmadi'),
                backgroundColor: AppColors.destructive,
                behavior: SnackBarBehavior.floating,
              ),
            );
          }
          return;
        }
        decksProv.updateCardCount(widget.deckId, 1);
      }
    }

    if (mounted) {
      setState(() => _isSubmitting = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            widget.card != null ? 'Yangilandi' : 'So\'z qo\'shildi 🎉',
          ),
          backgroundColor: AppColors.success,
          behavior: SnackBarBehavior.floating,
        ),
      );
      Navigator.pop(context);
    }
  }

  Future<void> _handleBulkImport() async {
    final userId = context.read<AuthProvider>().user?.id;
    if (userId == null) return;

    final items = JsonImportHelper.parse(_jsonController.text);
    final validItems = items
        .where(
          (e) =>
              e['word']?.toString().trim().isNotEmpty == true &&
              e['translation']?.toString().trim().isNotEmpty == true,
        )
        .toList();

    if (validItems.isEmpty) return;

    setState(() => _isImporting = true);
    final cardsProv = context.read<CardsProvider>();
    final decksProv = context.read<DecksProvider>();

    try {
      final count = await cardsProv.bulkImportCards(
        userId: userId,
        deckId: widget.deckId,
        items: validItems,
      );
      if (count == 0) throw Exception('So\'zlar serverga saqlanmadi');
      decksProv.updateCardCount(widget.deckId, count);

      if (mounted) {
        setState(() => _isImporting = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('$count ta so\'z muvaffaqiyatli import qilindi! 🎉'),
            backgroundColor: AppColors.success,
            behavior: SnackBarBehavior.floating,
          ),
        );
        Navigator.pop(context);
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isImporting = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Import qilishda xatolik: $e'),
            backgroundColor: AppColors.destructive,
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final parsedItems = JsonImportHelper.parse(_jsonController.text);
    final validItems = parsedItems
        .where(
          (e) =>
              e['word']?.toString().trim().isNotEmpty == true &&
              e['translation']?.toString().trim().isNotEmpty == true,
        )
        .toList();

    final inputBorder = OutlineInputBorder(
      borderRadius: BorderRadius.circular(14),
      borderSide: BorderSide(
        color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
        width: 1.2,
      ),
    );
    final focusedInputBorder = OutlineInputBorder(
      borderRadius: BorderRadius.circular(14),
      borderSide: BorderSide(
        color: isDark ? const Color(0xFF94A3B8) : const Color(0xFF1E293B),
        width: 1.6,
      ),
    );
    final fieldFillColor = isDark
        ? const Color(0xFF1E293B)
        : const Color(0xFFF8FAFC);

    return Container(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.of(context).size.height * 0.9,
      ),
      padding: EdgeInsets.only(
        bottom: MediaQuery.of(context).viewInsets.bottom,
      ),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF151C28) : Colors.white,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Header Row: Centered Title + Close Button
              Stack(
                alignment: Alignment.center,
                children: [
                  Text(
                    widget.card != null
                        ? 'So\'zni tahrirlash'
                        : 'Yangi so\'z qo\'shish',
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                      color: isDark ? Colors.white : const Color(0xFF0F172A),
                    ),
                  ),
                  Align(
                    alignment: Alignment.centerRight,
                    child: IconButton(
                      icon: const Icon(Icons.close_rounded, size: 22),
                      color: isDark ? Colors.white70 : const Color(0xFF64748B),
                      onPressed: () => Navigator.pop(context),
                      splashRadius: 20,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),

              // Segmented Toggle Tabs (only if adding new word)
              if (widget.card == null) ...[
                _buildSegmentedToggle(isDark),
                const SizedBox(height: 20),
              ],

              // Content based on tab
              if (_selectedTab == 0)
                _buildSingleWordTab(
                  isDark,
                  inputBorder,
                  focusedInputBorder,
                  fieldFillColor,
                )
              else if (_selectedTab == 1)
                _buildAiTab(
                  isDark,
                  inputBorder,
                  focusedInputBorder,
                  fieldFillColor,
                )
              else
                _buildJsonImportTab(
                  isDark,
                  inputBorder,
                  focusedInputBorder,
                  fieldFillColor,
                  parsedItems,
                  validItems,
                ),
            ],
          ),
        ),
      ),
    );
  }

  // Segmented Pill Control: [ Yangi so'z | AI bilan | JSON import ]
  Widget _buildSegmentedToggle(bool isDark) {
    final bgColor = isDark ? const Color(0xFF1E293B) : const Color(0xFFF1F5F9);
    final activeColor = isDark ? const Color(0xFF28364F) : Colors.white;
    final activeTextColor = isDark ? Colors.white : const Color(0xFF0F172A);
    final inactiveTextColor = isDark ? Colors.white60 : const Color(0xFF64748B);

    const tabs = [
      (0, 'Yangi so\'z', null),
      (1, 'AI bilan', Icons.auto_awesome_rounded),
      (2, 'JSON import', null),
    ];

    return Container(
      height: 46,
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          for (final tab in tabs)
            Expanded(
              child: GestureDetector(
                onTap: () => setState(() {
                  _selectedTab = tab.$1;
                  _aiError = null;
                }),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 180),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: _selectedTab == tab.$1
                        ? activeColor
                        : Colors.transparent,
                    borderRadius: BorderRadius.circular(10),
                    boxShadow: _selectedTab == tab.$1
                        ? [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: 0.05),
                              blurRadius: 3,
                              offset: const Offset(0, 1),
                            ),
                          ]
                        : null,
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (tab.$3 != null) ...[
                        Icon(
                          tab.$3,
                          size: 14,
                          color: _selectedTab == tab.$1
                              ? AppColors.brandDark
                              : inactiveTextColor,
                        ),
                        const SizedBox(width: 4),
                      ],
                      Flexible(
                        child: Text(
                          tab.$2,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: _selectedTab == tab.$1
                                ? FontWeight.w600
                                : FontWeight.w500,
                            color: _selectedTab == tab.$1
                                ? activeTextColor
                                : inactiveTextColor,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  // TAB 1: Single Word Form + AI Autofill
  Widget _buildSingleWordTab(
    bool isDark,
    OutlineInputBorder inputBorder,
    OutlineInputBorder focusedInputBorder,
    Color fieldFillColor,
  ) {
    return Form(
      key: _formKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // 1. So'z (English) * + "AI orqali to'ldirish"
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'So\'z (English) *',
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: isDark ? Colors.white : const Color(0xFF0F172A),
                ),
              ),
              TextButton.icon(
                onPressed: _isAutofilling ? null : _handleAiAutofill,
                style: TextButton.styleFrom(
                  foregroundColor: AppColors.brandDark,
                  backgroundColor: AppColors.brandDark.withValues(alpha: 0.10),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  minimumSize: Size.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
                icon: _isAutofilling
                    ? const SizedBox(
                        width: 13,
                        height: 13,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: AppColors.brandDark,
                        ),
                      )
                    : const Icon(Icons.auto_awesome_rounded, size: 15),
                label: Text(
                  _isAutofilling
                      ? 'To\'ldirilmoqda...'
                      : 'AI orqali to\'ldirish',
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          TextFormField(
            controller: _wordController,
            autofocus: false,
            style: const TextStyle(fontSize: 14.5),
            decoration: InputDecoration(
              hintText: 'serendipity',
              hintStyle: TextStyle(
                color: isDark
                    ? const Color(0xFF64748B)
                    : const Color(0xFF94A3B8),
                fontSize: 14,
              ),
              filled: true,
              fillColor: fieldFillColor,
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 16,
                vertical: 14,
              ),
              border: inputBorder,
              enabledBorder: inputBorder,
              focusedBorder: focusedInputBorder,
            ),
            validator: (v) {
              if (v == null || v.trim().isEmpty) return 'So\'z kiriting';
              return null;
            },
            onChanged: (_) {
              if (_aiError != null) {
                setState(() => _aiError = null);
              }
            },
          ),
          if (_aiError != null) ...[
            const SizedBox(height: 10),
            _buildAiErrorBanner(isDark),
          ],
          const SizedBox(height: 16),

          // 2. O'zbekcha tarjima *
          Text(
            'O\'zbekcha tarjima *',
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w600,
              color: isDark ? Colors.white : const Color(0xFF0F172A),
            ),
          ),
          const SizedBox(height: 6),
          TextFormField(
            controller: _translationController,
            style: const TextStyle(fontSize: 14.5),
            decoration: InputDecoration(
              hintText: 'tasodifiy yaxshi narsa topish',
              hintStyle: TextStyle(
                color: isDark
                    ? const Color(0xFF64748B)
                    : const Color(0xFF94A3B8),
                fontSize: 14,
              ),
              filled: true,
              fillColor: fieldFillColor,
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 16,
                vertical: 14,
              ),
              border: inputBorder,
              enabledBorder: inputBorder,
              focusedBorder: focusedInputBorder,
            ),
            validator: (v) {
              if (v == null || v.trim().isEmpty) return 'Tarjimani kiriting';
              return null;
            },
          ),
          const SizedBox(height: 16),

          // 3. Misol gap
          Text(
            'Misol gap',
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w600,
              color: isDark ? Colors.white : const Color(0xFF0F172A),
            ),
          ),
          const SizedBox(height: 6),
          TextFormField(
            controller: _exampleController,
            minLines: 3,
            maxLines: 4,
            style: const TextStyle(fontSize: 14),
            decoration: InputDecoration(
              hintText: 'Meeting her was pure serendipity.',
              hintStyle: TextStyle(
                color: isDark
                    ? const Color(0xFF64748B)
                    : const Color(0xFF94A3B8),
                fontSize: 14,
              ),
              filled: true,
              fillColor: fieldFillColor,
              contentPadding: const EdgeInsets.all(14),
              border: inputBorder,
              enabledBorder: inputBorder,
              focusedBorder: focusedInputBorder,
            ),
          ),
          if (_aiPronunciation != null || _aiDefinition != null) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppColors.brandDark.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: AppColors.brandDark.withValues(alpha: 0.22),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (_aiPronunciation != null)
                    Text(
                      'Talaffuz: $_aiPronunciation',
                      style: const TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: AppColors.brandDark,
                      ),
                    ),
                  if (_aiDefinition != null) ...[
                    if (_aiPronunciation != null) const SizedBox(height: 4),
                    Text(
                      _aiDefinition!,
                      style: TextStyle(
                        fontSize: 12.5,
                        color: isDark
                            ? AppColors.darkTextMuted
                            : AppColors.lightTextMuted,
                      ),
                    ),
                  ],
                  if (_aiSynonyms != null) ...[
                    const SizedBox(height: 4),
                    Text(
                      'Sinonimlar: $_aiSynonyms',
                      style: TextStyle(
                        fontSize: 12,
                        color: isDark
                            ? AppColors.darkTextMuted
                            : AppColors.lightTextMuted,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
          const SizedBox(height: 22),

          // 4. Qo'shish Button
          ElevatedButton(
            onPressed: _isSubmitting ? null : _handleSaveSingle,
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.brand,
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(vertical: 15),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
              elevation: 0,
            ),
            child: _isSubmitting
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.white,
                    ),
                  )
                : Text(
                    widget.card != null ? 'Saqlash' : 'Qo\'shish',
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildAiErrorBanner(bool isDark) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: AppColors.destructive.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: AppColors.destructive.withValues(alpha: 0.35),
        ),
      ),
      child: Row(
        children: [
          const Icon(
            Icons.error_outline_rounded,
            color: AppColors.destructive,
            size: 18,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              _aiError!,
              style: const TextStyle(
                color: AppColors.destructive,
                fontSize: 12.5,
              ),
            ),
          ),
          if (_aiKeys.isEmpty)
            TextButton(
              onPressed: _openApiKeys,
              style: TextButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                minimumSize: Size.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              child: const Text('Kalit qo\'shish'),
            ),
        ],
      ),
    );
  }

  // TAB 2: AI bilan so'z qo'shish (Matn yoki Rasm)
  Widget _buildAiTab(
    bool isDark,
    OutlineInputBorder inputBorder,
    OutlineInputBorder focusedInputBorder,
    Color fieldFillColor,
  ) {
    const quickPrompts = [
      'IELTS uchun 10 ta academic so\'z',
      'Kundalik 10 ta phrasal verb',
      'IT va biznesga oid 10 ta so\'z',
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_aiKeys.isEmpty && _aiKeysLoaded) ...[
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: AppColors.brandDark.withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: AppColors.brandDark.withValues(alpha: 0.25),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  'AI funksiyasidan foydalanish uchun Groq yoki Gemini API kalitini ulang.',
                  style: TextStyle(fontSize: 13.5, height: 1.4),
                ),
                const SizedBox(height: 10),
                ElevatedButton.icon(
                  onPressed: _openApiKeys,
                  icon: const Icon(Icons.key_rounded, size: 18),
                  label: const Text('API kalitni sozlash'),
                ),
              ],
            ),
          ),
        ] else ...[
          if (_aiKeys.length > 1) ...[
            Row(
              children: [
                Text(
                  'AI provayder:',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: isDark
                        ? AppColors.darkTextMuted
                        : AppColors.lightTextMuted,
                  ),
                ),
                const SizedBox(width: 10),
                for (final p in _aiKeys.keys)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(
                      label: Text(p.label),
                      selected: _aiProvider == p,
                      onSelected: (_) => setState(() => _aiProvider = p),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 10),
          ],
          Text(
            'Mavzu yoki so\'rov',
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w600,
              color: isDark ? Colors.white : const Color(0xFF0F172A),
            ),
          ),
          const SizedBox(height: 6),
          TextFormField(
            controller: _aiPromptController,
            minLines: 2,
            maxLines: 4,
            onChanged: (_) {
              if (_aiError != null) setState(() => _aiError = null);
            },
            decoration: InputDecoration(
              hintText: 'Masalan: Sayohatga oid 10 ta foydali so\'z...',
              filled: true,
              fillColor: fieldFillColor,
              border: inputBorder,
              enabledBorder: inputBorder,
              focusedBorder: focusedInputBorder,
            ),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              for (final s in quickPrompts)
                ActionChip(
                  label: Text(s, style: const TextStyle(fontSize: 12)),
                  onPressed: () {
                    setState(() {
                      _aiPromptController.text = s;
                      _aiError = null;
                    });
                  },
                ),
            ],
          ),
          if (_aiError != null) ...[
            const SizedBox(height: 10),
            _buildAiErrorBanner(isDark),
          ],
          const SizedBox(height: 16),
          ElevatedButton.icon(
            onPressed: _isGeneratingAi ? null : _handleGenerateAiCards,
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.brand,
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(vertical: 15),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
              elevation: 0,
            ),
            icon: _isGeneratingAi
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.white,
                    ),
                  )
                : const Icon(Icons.auto_awesome_rounded, size: 18),
            label: Text(
              _isGeneratingAi
                  ? 'So\'zlar yaratilmoqda...'
                  : 'AI bilan yaratish va qo\'shish',
              style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.bold),
            ),
          ),
        ],
        const SizedBox(height: 12),
        CustomPaint(
          painter: DashedBorderPainter(
            color: isDark ? const Color(0xFF475569) : const Color(0xFFCBD5E1),
            strokeWidth: 1.2,
            radius: 14,
          ),
          child: InkWell(
            onTap: () {
              final nav = Navigator.of(context);
              nav.pop();
              nav.push(
                MaterialPageRoute(
                  builder: (_) => AiImportScreen(initialDeckId: widget.deckId),
                ),
              );
            },
            borderRadius: BorderRadius.circular(14),
            child: Container(
              padding: const EdgeInsets.symmetric(vertical: 13),
              alignment: Alignment.center,
              child: const Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.photo_camera_outlined, size: 19),
                  SizedBox(width: 8),
                  Text(
                    'Rasm / Daftar suratidan qo\'shish',
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  // TAB 2: JSON Import Form
  Widget _buildJsonImportTab(
    bool isDark,
    OutlineInputBorder inputBorder,
    OutlineInputBorder focusedInputBorder,
    Color fieldFillColor,
    List<Map<String, dynamic>> parsedItems,
    List<Map<String, dynamic>> validItems,
  ) {
    final validCount = validItems.length;
    final totalCount = parsedItems.isNotEmpty ? parsedItems.length : 0;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Header Row: "JSON ma'lumot" + "Promptni olish"
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              'JSON ma\'lumot',
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: isDark ? Colors.white : const Color(0xFF0F172A),
              ),
            ),
            GestureDetector(
              onTap: () => showAiPromptDialog(context, isDark),
              child: const Text(
                'Promptni olish',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                  color: Color(0xFF2563EB),
                  decoration: TextDecoration.underline,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),

        // JSON Text Area
        TextFormField(
          controller: _jsonController,
          minLines: 5,
          maxLines: 7,
          style: const TextStyle(
            fontFamily: 'monospace',
            fontSize: 12.5,
            height: 1.45,
          ),
          decoration: InputDecoration(
            hintText: JsonImportHelper.sampleJson,
            hintStyle: TextStyle(
              fontFamily: 'monospace',
              fontSize: 12,
              color: isDark ? const Color(0xFF64748B) : const Color(0xFF94A3B8),
            ),
            filled: true,
            fillColor: fieldFillColor,
            contentPadding: const EdgeInsets.all(14),
            border: inputBorder,
            enabledBorder: inputBorder,
            focusedBorder: focusedInputBorder,
          ),
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: 12),

        // Dashed Border Button: .json fayl yuklash
        CustomPaint(
          painter: DashedBorderPainter(
            color: isDark ? const Color(0xFF475569) : const Color(0xFFCBD5E1),
            strokeWidth: 1.2,
            radius: 14,
          ),
          child: InkWell(
            onTap: _pickFile,
            borderRadius: BorderRadius.circular(14),
            child: Container(
              padding: const EdgeInsets.symmetric(vertical: 13),
              alignment: Alignment.center,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    Icons.file_upload_outlined,
                    size: 20,
                    color: isDark ? Colors.white70 : const Color(0xFF475569),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    '.json fayl yuklash',
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                      color: isDark ? Colors.white : const Color(0xFF334155),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: 16),

        // Validation & Preview Box (shown when user entered text)
        if (_jsonController.text.trim().isNotEmpty) ...[
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: isDark ? const Color(0xFF1B2433) : const Color(0xFFF8FAFC),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: isDark
                    ? const Color(0xFF334155)
                    : const Color(0xFFE2E8F0),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Row: Checkmark + count
                Row(
                  children: [
                    Icon(
                      validCount > 0
                          ? Icons.check_circle_outline_rounded
                          : Icons.error_outline_rounded,
                      color: validCount > 0
                          ? const Color(0xFF10B981)
                          : AppColors.destructive,
                      size: 20,
                    ),
                    const SizedBox(width: 8),
                    Text(
                      '$validCount / $totalCount ta so\'z yaroqli',
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                        color: validCount > 0
                            ? (isDark ? Colors.white : const Color(0xFF0F172A))
                            : AppColors.destructive,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),

                // Row: Eye icon + "Ko'rib chiqish"
                Row(
                  children: [
                    Icon(
                      Icons.visibility_outlined,
                      size: 15,
                      color: isDark ? Colors.white54 : const Color(0xFF64748B),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      'Ko\'rib chiqish',
                      style: TextStyle(
                        fontSize: 12.5,
                        color: isDark
                            ? Colors.white54
                            : const Color(0xFF64748B),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),

                // Card Preview Items - exactly matches screenshot (word bold + translation)
                if (validItems.isNotEmpty)
                  ...validItems.take(4).map((item) {
                    final w = item['word']?.toString() ?? '';
                    final t = item['translation']?.toString() ?? '';

                    return Container(
                      width: double.infinity,
                      margin: const EdgeInsets.only(bottom: 8),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 12,
                      ),
                      decoration: BoxDecoration(
                        color: isDark ? const Color(0xFF151C28) : Colors.white,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: isDark
                              ? const Color(0xFF334155)
                              : const Color(0xFFEDF2F7),
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            w,
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                              color: isDark
                                  ? Colors.white
                                  : const Color(0xFF0F172A),
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            t,
                            style: TextStyle(
                              fontSize: 13,
                              color: isDark
                                  ? Colors.white60
                                  : const Color(0xFF64748B),
                            ),
                          ),
                        ],
                      ),
                    );
                  })
                else
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      'Yaroqli so\'zlar topilmadi. JSON ni tekshiring.',
                      style: TextStyle(
                        color: AppColors.destructive,
                        fontSize: 12.5,
                      ),
                    ),
                  ),

                if (validItems.length > 4)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(
                      '+ yana ${validItems.length - 4} ta so\'z import qilinadi',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontStyle: FontStyle.italic,
                        color: isDark
                            ? Colors.white54
                            : const Color(0xFF64748B),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 20),
        ],

        // Submit Button: [📄] X ta so'zni import qilish
        ElevatedButton.icon(
          onPressed: (validCount == 0 || _isImporting)
              ? null
              : _handleBulkImport,
          icon: _isImporting
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: Colors.white,
                  ),
                )
              : const Icon(Icons.integration_instructions_outlined, size: 18),
          label: Text(
            _isImporting
                ? 'Import qilinmoqda...'
                : '$validCount ta so\'zni import qilish',
            style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.bold),
          ),
          style: ElevatedButton.styleFrom(
            backgroundColor: const Color(0xFF1E293B),
            foregroundColor: Colors.white,
            disabledBackgroundColor: isDark
                ? const Color(0xFF1E293B).withValues(alpha: 0.4)
                : const Color(0xFFE2E8F0),
            disabledForegroundColor: isDark
                ? Colors.white38
                : const Color(0xFF94A3B8),
            padding: const EdgeInsets.symmetric(vertical: 15),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
            ),
            elevation: 0,
          ),
        ),
      ],
    );
  }
}
