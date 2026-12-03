import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:provider/provider.dart';

import '../../core/constants/app_colors.dart';
import '../../core/services/ai_service.dart';
import '../../core/services/api_key_store.dart';
import '../../providers/auth_provider.dart';
import '../../providers/cards_provider.dart';
import '../../providers/decks_provider.dart';
import '../../widgets/app_bottom_sheet.dart';
import '../profile/api_keys_screen.dart';

const _newDeckId = '__new_deck__';

class _Entry {
  final AiWord word;
  bool selected;
  _Entry(this.word, {this.selected = true});
}

class AiImportScreen extends StatefulWidget {
  final String? initialDeckId;
  const AiImportScreen({super.key, this.initialDeckId});

  @override
  State<AiImportScreen> createState() => _AiImportScreenState();
}

class _AiImportScreenState extends State<AiImportScreen> {
  final _promptController = TextEditingController();
  final _newDeckController = TextEditingController();
  final _picker = ImagePicker();

  Map<AiProvider, String> _keys = {};
  AiProvider? _provider;
  bool _keysLoading = true;

  String? _deckId;
  bool _deckTouched = false;
  AiImage? _image;

  bool _generating = false;
  bool _saving = false;
  String? _error;
  List<_Entry> _results = [];
  Set<String> _existing = const {};

  static const _imageSuggestions = [
    'Barcha so\'zlarni qo\'sh',
    'Faqat qalin (bold) so\'zlarni qo\'sh',
    'Highlight qilingan so\'zlarni qo\'sh',
    'Daftardagi qo\'lyozma so\'zlarni qo\'sh',
  ];

  static const _textSuggestions = [
    'IELTS uchun 15 ta academic so\'z',
    'Ish bilan bog\'liq 10 ta so\'z',
    'Kundalik 10 ta phrasal verb',
  ];

  @override
  void initState() {
    super.initState();
    final decks = context.read<DecksProvider>().decks;
    _deckId =
        widget.initialDeckId ?? (decks.isNotEmpty ? decks.first.id : _newDeckId);
    _loadKeys();
    _recoverLostImage();
  }

  /// On low-memory Android devices the camera app can kill this activity; the
  /// photo is then delivered here after the app restarts.
  Future<void> _recoverLostImage() async {
    if (kIsWeb || !Platform.isAndroid) return;
    try {
      final lost = await _picker.retrieveLostData();
      final file = lost.file;
      if (lost.isEmpty || file == null) return;
      final bytes = await file.readAsBytes();
      if (!mounted || bytes.length > AiService.maxImageBytes) return;
      setState(() => _image = AiImage(bytes, AiImage.detectMime(bytes)));
    } catch (e) {
      debugPrint('Lost image recovery failed: $e');
    }
  }

  @override
  void dispose() {
    _promptController.dispose();
    _newDeckController.dispose();
    super.dispose();
  }

  Future<void> _loadKeys() async {
    final keys = await ApiKeyStore.instance.readAll();
    final preferred = await ApiKeyStore.instance.preferredProvider();
    if (!mounted) return;
    setState(() {
      _keys = keys;
      _keysLoading = false;
      if (_provider == null || !keys.containsKey(_provider)) {
        _provider = keys.containsKey(preferred)
            ? preferred
            : (keys.keys.isEmpty ? null : keys.keys.first);
      }
    });
  }

  Future<void> _openKeys() async {
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const ApiKeysScreen()),
    );
    await _loadKeys();
  }

  void _toast(String message, {bool error = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(message),
          behavior: SnackBarBehavior.floating,
          backgroundColor: error ? AppColors.destructive : AppColors.success,
        ),
      );
  }

  // --------------------------------------------------------------- image

  Future<void> _showSettingsDialog({required String what}) async {
    final open = await showConfirmBottomSheet(
      context: context,
      title: '$what ruxsati kerak',
      message:
          '$what ruxsati berilmagan. Rasmga olish uchun sozlamalarda ruxsat bering.',
      confirmLabel: 'Sozlamalar',
      icon: Icons.settings_outlined,
    );
    if (open) await openAppSettings();
  }

  /// Android needs an explicit runtime request. On iOS image_picker shows the
  /// system prompt itself (and reports `camera_access_denied` if refused).
  Future<bool> _ensureCameraPermission() async {
    if (kIsWeb || !Platform.isAndroid) return true;
    var status = await Permission.camera.status;
    if (status.isGranted) return true;
    status = await Permission.camera.request();
    if (status.isGranted) return true;
    if (status.isPermanentlyDenied || status.isRestricted) {
      if (mounted) await _showSettingsDialog(what: 'Kamera');
    } else {
      _toast('Kameradan foydalanish uchun ruxsat kerak', error: true);
    }
    return false;
  }

  Future<void> _pickImage(ImageSource source) async {
    if (_generating) return;
    try {
      if (source == ImageSource.camera && !await _ensureCameraPermission()) {
        return;
      }
      final file = await _picker.pickImage(
        source: source,
        maxWidth: 1800,
        maxHeight: 1800,
        imageQuality: 85,
      );
      if (file == null) return;
      final bytes = await file.readAsBytes();
      if (bytes.length > AiService.maxImageBytes) {
        _toast('Rasm juda katta. Boshqa rasm tanlang.', error: true);
        return;
      }
      if (!mounted) return;
      setState(() {
        _image = AiImage(bytes, AiImage.detectMime(bytes));
        _error = null;
      });
    } on PlatformException catch (e) {
      if (e.code == 'camera_access_denied' ||
          e.code == 'photo_access_denied') {
        if (mounted) {
          await _showSettingsDialog(
            what: e.code == 'camera_access_denied' ? 'Kamera' : 'Galereya',
          );
        }
      } else {
        _toast('Rasm tanlashda xatolik: ${e.message ?? e.code}', error: true);
      }
    } catch (e) {
      _toast('Rasm tanlashda xatolik yuz berdi', error: true);
    }
  }

  void _showImageSourceSheet() {
    showAppBottomSheet<void>(
      context: context,
      builder: (ctx) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'Rasm manbasini tanlang',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 14),
          ListTile(
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
            ),
            leading: Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: AppColors.brandDark.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(12),
              ),
              child: const Icon(
                Icons.photo_camera_rounded,
                color: AppColors.brandDark,
              ),
            ),
            title: const Text(
              'Kamera',
              style: TextStyle(fontWeight: FontWeight.w600),
            ),
            subtitle: const Text('Yangi suratga olish'),
            onTap: () {
              Navigator.pop(ctx);
              _pickImage(ImageSource.camera);
            },
          ),
          const SizedBox(height: 6),
          ListTile(
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
            ),
            leading: Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: AppColors.success.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(12),
              ),
              child: const Icon(
                Icons.photo_library_rounded,
                color: AppColors.success,
              ),
            ),
            title: const Text(
              'Galereya',
              style: TextStyle(fontWeight: FontWeight.w600),
            ),
            subtitle: const Text('Qurilmadan rasm tanlash'),
            onTap: () {
              Navigator.pop(ctx);
              _pickImage(ImageSource.gallery);
            },
          ),
        ],
      ),
    );
  }

  // ------------------------------------------------------------ generate

  Set<String> _existingWords() {
    final id = _deckId;
    if (id == null || id == _newDeckId) return {};
    return context
        .read<CardsProvider>()
        .allCards
        .where((c) => c.deckId == id)
        .map((c) => c.word.trim().toLowerCase())
        .toSet();
  }

  Future<void> _generate() async {
    FocusScope.of(context).unfocus();
    final provider = _provider;
    final key = provider == null ? null : _keys[provider];
    if (provider == null || key == null) {
      _toast('Avval API kalitni kiriting', error: true);
      return;
    }
    if (_image == null && _promptController.text.trim().isEmpty) {
      _toast('Rasm tanlang yoki so\'rov yozing', error: true);
      return;
    }

    await ApiKeyStore.instance.setPreferredProvider(provider);
    setState(() {
      _generating = true;
      _error = null;
      _results = [];
    });

    try {
      final words = await AiService.extractWords(
        provider: provider,
        apiKey: key,
        instruction: _promptController.text,
        image: _image,
      );
      if (!mounted) return;
      final existing = _existingWords();
      setState(() {
        _existing = existing;
        _results = words
            .map(
              (w) => _Entry(
                w,
                selected: !existing.contains(w.word.trim().toLowerCase()),
              ),
            )
            .toList();
      });
    } on AiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (e) {
      debugPrint('AI error: $e');
      if (mounted) {
        setState(() => _error = 'Kutilmagan xatolik yuz berdi. Qayta urinib ko\'ring.');
      }
    } finally {
      if (mounted) setState(() => _generating = false);
    }
  }

  // ---------------------------------------------------------------- save

  int get _selectedCount => _results.where((e) => e.selected).length;

  Future<void> _save() async {
    final userId = context.read<AuthProvider>().user?.id;
    if (userId == null) return;
    final selected = _results.where((e) => e.selected).toList();
    if (selected.isEmpty) return;

    final decksProv = context.read<DecksProvider>();
    final cardsProv = context.read<CardsProvider>();

    var deckId = _deckId;
    if (deckId == null) return;
    if (deckId == _newDeckId) {
      final name = _newDeckController.text.trim();
      if (name.isEmpty) {
        _toast('Yangi to\'plam nomini kiriting', error: true);
        return;
      }
    }

    setState(() => _saving = true);
    try {
      if (deckId == _newDeckId) {
        final deck = await decksProv.createDeck(
          userId: userId,
          name: _newDeckController.text.trim(),
          icon: '✨',
          color: 'violet',
        );
        if (deck == null) throw Exception('To\'plam yaratilmadi');
        deckId = deck.id;
        // If saving the words fails, a retry must reuse this deck instead of
        // creating a second one.
        if (mounted) setState(() => _deckId = deck.id);
      }

      final count = await cardsProv.bulkImportCards(
        userId: userId,
        deckId: deckId,
        items: selected.map((e) => e.word.toImportMap()).toList(),
      );
      if (count == 0) throw Exception('So\'zlar serverga saqlanmadi');
      decksProv.updateCardCount(deckId, count);

      if (!mounted) return;
      final messenger = ScaffoldMessenger.of(context);
      Navigator.pop(context);
      messenger.showSnackBar(
        SnackBar(
          content: Text('$count ta so\'z to\'plamga qo\'shildi'),
          backgroundColor: AppColors.success,
          behavior: SnackBarBehavior.floating,
        ),
      );
    } catch (e) {
      _toast('Saqlashda xatolik: $e', error: true);
      if (mounted) setState(() => _saving = false);
    }
  }

  // ------------------------------------------------------------------ UI

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final muted = isDark ? AppColors.darkTextMuted : AppColors.lightTextMuted;
    final decks = context.watch<DecksProvider>().decks;
    // Decks may finish loading after this screen opened.
    if (!_deckTouched && _deckId == _newDeckId && decks.isNotEmpty) {
      _deckId = decks.first.id;
    }
    final deckValue =
        (_deckId == _newDeckId || decks.any((d) => d.id == _deckId))
        ? _deckId
        : null;

    return Scaffold(
      appBar: AppBar(title: const Text('AI bilan so\'z qo\'shish')),
      bottomNavigationBar: _results.isEmpty ? null : _buildSaveBar(isDark),
      body: _keysLoading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              children: [
                if (_keys.isEmpty)
                  _buildNoKeyCard(isDark, muted)
                else ...[
                  if (_keys.length > 1) _buildProviderSwitch(),
                  _section(
                    'To\'plam',
                    isDark,
                    child: Column(
                      children: [
                        DropdownButtonFormField<String>(
                          initialValue: deckValue,
                          isExpanded: true,
                          decoration: const InputDecoration(
                            prefixIcon: Icon(Icons.auto_stories_rounded),
                          ),
                          hint: const Text('To\'plamni tanlang'),
                          items: [
                            for (final d in decks)
                              DropdownMenuItem(
                                value: d.id,
                                child: Text(
                                  '${d.icon}  ${d.name}',
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            const DropdownMenuItem(
                              value: _newDeckId,
                              child: Text('+ Yangi to\'plam yaratish'),
                            ),
                          ],
                          onChanged: _saving
                              ? null
                              : (v) => setState(() {
                                  _deckTouched = true;
                                  _deckId = v;
                                }),
                        ),
                        if (_deckId == _newDeckId) ...[
                          const SizedBox(height: 12),
                          TextField(
                            controller: _newDeckController,
                            textCapitalization: TextCapitalization.sentences,
                            decoration: const InputDecoration(
                              labelText: 'Yangi to\'plam nomi',
                              prefixIcon: Icon(Icons.edit_outlined),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  _section(
                    'Rasm (ixtiyoriy)',
                    isDark,
                    child: _image == null
                        ? _buildImagePicker(isDark, muted)
                        : _buildImagePreview(isDark),
                  ),
                  _section(
                    'So\'rov',
                    isDark,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        TextField(
                          controller: _promptController,
                          minLines: 2,
                          maxLines: 5,
                          textCapitalization: TextCapitalization.sentences,
                          decoration: InputDecoration(
                            hintText: _image != null
                                ? 'Masalan: rasmdagi qalin (bold) so\'zlarni qo\'sh'
                                : 'Masalan: IELTS uchun 15 ta academic so\'z',
                          ),
                        ),
                        const SizedBox(height: 10),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            for (final s in (_image != null
                                ? _imageSuggestions
                                : _textSuggestions))
                              ActionChip(
                                label: Text(
                                  s,
                                  style: const TextStyle(fontSize: 12),
                                ),
                                onPressed: () => setState(
                                  () => _promptController.text = s,
                                ),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  ElevatedButton.icon(
                    onPressed: _generating || _saving ? null : _generate,
                    icon: _generating
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : const Icon(Icons.auto_awesome_rounded, size: 20),
                    label: Text(
                      _generating
                          ? 'AI ishlamoqda...'
                          : (_results.isEmpty
                                ? 'So\'zlarni aniqlash'
                                : 'Qayta aniqlash'),
                    ),
                    style: ElevatedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 16),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(Icons.info_outline_rounded, size: 14, color: muted),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          'Rasm va so\'rov matni tanlangan AI xizmatiga '
                          '(${_provider?.label ?? 'Groq / Gemini'}) yuboriladi.',
                          style: TextStyle(fontSize: 11.5, color: muted),
                        ),
                      ),
                    ],
                  ),
                  if (_error != null) _buildError(),
                  if (_results.isNotEmpty) _buildResults(isDark, muted),
                ],
              ],
            ),
    );
  }

  Widget _section(String title, bool isDark, {required Widget child}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: isDark ? AppColors.darkCard : Colors.white,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: isDark ? AppColors.darkBorder : AppColors.lightBorder,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: const TextStyle(fontSize: 14, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 12),
            child,
          ],
        ),
      ),
    );
  }

  Widget _buildProviderSwitch() {
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: SizedBox(
        width: double.infinity,
        child: SegmentedButton<AiProvider>(
          showSelectedIcon: false,
          segments: [
            for (final p in _keys.keys)
              ButtonSegment(value: p, label: Text(p.label)),
          ],
          selected: {?_provider},
          onSelectionChanged: (s) => setState(() => _provider = s.first),
        ),
      ),
    );
  }

  Widget _buildNoKeyCard(bool isDark, Color muted) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: isDark ? AppColors.darkCard : Colors.white,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(
          color: isDark ? AppColors.darkBorder : AppColors.lightBorder,
        ),
      ),
      child: Column(
        children: [
          Container(
            width: 56,
            height: 56,
            decoration: BoxDecoration(
              color: const Color(0xFF4285F4).withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(18),
            ),
            child: const Icon(
              Icons.key_rounded,
              color: Color(0xFF4285F4),
              size: 28,
            ),
          ),
          const SizedBox(height: 14),
          const Text(
            'API kalit kerak',
            style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 6),
          Text(
            'AI orqali so\'z qo\'shish uchun Groq yoki Gemini API kalitini kiriting.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 13, height: 1.45, color: muted),
          ),
          const SizedBox(height: 16),
          ElevatedButton.icon(
            onPressed: _openKeys,
            icon: const Icon(Icons.settings_rounded, size: 18),
            label: const Text('Kalitlarni sozlash'),
          ),
        ],
      ),
    );
  }

  Widget _buildImagePicker(bool isDark, Color muted) {
    Widget tile(IconData icon, String label, ImageSource source) {
      return Expanded(
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: () => _pickImage(source),
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 20),
            decoration: BoxDecoration(
              color: isDark ? AppColors.darkSecondary : AppColors.brandLight,
              borderRadius: BorderRadius.circular(16),
            ),
            child: Column(
              children: [
                Icon(
                  icon,
                  size: 28,
                  color: isDark ? AppColors.brandDark : AppColors.brand,
                ),
                const SizedBox(height: 8),
                Text(
                  label,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            tile(Icons.photo_camera_rounded, 'Kamera', ImageSource.camera),
            const SizedBox(width: 12),
            tile(Icons.photo_library_rounded, 'Galereya', ImageSource.gallery),
          ],
        ),
        const SizedBox(height: 10),
        Text(
          'Kitob sahifasi, lug\'at daftari yoki ro\'yxat rasmini yuklang.',
          style: TextStyle(fontSize: 12, color: muted),
        ),
      ],
    );
  }

  Widget _buildImagePreview(bool isDark) {
    return Column(
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(14),
          child: Stack(
            children: [
              Container(
                width: double.infinity,
                constraints: const BoxConstraints(maxHeight: 260),
                color: isDark ? AppColors.darkSecondary : AppColors.lightSecondary,
                child: Image.memory(
                  _image!.bytes,
                  fit: BoxFit.contain,
                  cacheWidth: 900,
                  gaplessPlayback: true,
                ),
              ),
              Positioned(
                top: 8,
                right: 8,
                child: Material(
                  color: Colors.black54,
                  shape: const CircleBorder(),
                  child: InkWell(
                    customBorder: const CircleBorder(),
                    onTap: _generating
                        ? null
                        : () => setState(() {
                            _image = null;
                            _error = null;
                          }),
                    child: const Padding(
                      padding: EdgeInsets.all(6),
                      child: Icon(
                        Icons.close_rounded,
                        color: Colors.white,
                        size: 20,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: _generating ? null : _showImageSourceSheet,
            icon: const Icon(Icons.refresh_rounded, size: 18),
            label: const Text('Rasmni almashtirish'),
          ),
        ),
      ],
    );
  }

  Widget _buildError() {
    return Container(
      margin: const EdgeInsets.only(top: 16),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.destructive.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(
            Icons.error_outline_rounded,
            color: AppColors.destructive,
            size: 20,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              _error!,
              style: const TextStyle(fontSize: 13, height: 1.4),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildResults(bool isDark, Color muted) {
    final allSelected = _results.every((e) => e.selected);
    final existing = _existing;
    return Padding(
      padding: const EdgeInsets.only(top: 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Topilgan so\'zlar (${_results.length})',
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              TextButton(
                onPressed: () => setState(() {
                  for (final e in _results) {
                    e.selected = !allSelected;
                  }
                }),
                child: Text(allSelected ? 'Tanlovni bekor qilish' : 'Hammasini tanlash'),
              ),
            ],
          ),
          const SizedBox(height: 4),
          for (var i = 0; i < _results.length; i++)
            _buildWordTile(i, isDark, muted, existing),
        ],
      ),
    );
  }

  Widget _buildWordTile(
    int index,
    bool isDark,
    Color muted,
    Set<String> existing,
  ) {
    final entry = _results[index];
    final w = entry.word;
    final duplicate = existing.contains(w.word.trim().toLowerCase());

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: isDark ? AppColors.darkCard : Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: entry.selected
              ? (isDark ? AppColors.brandDark : AppColors.brand)
              : (isDark ? AppColors.darkBorder : AppColors.lightBorder),
          width: entry.selected ? 1.5 : 1,
        ),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () => setState(() => entry.selected = !entry.selected),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(4, 8, 4, 8),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Checkbox(
                value: entry.selected,
                onChanged: (v) => setState(() => entry.selected = v ?? false),
              ),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: 8,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            w.word,
                            style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          if (w.pronunciation != null)
                            Text(
                              w.pronunciation!,
                              style: TextStyle(fontSize: 12, color: muted),
                            ),
                          if (duplicate)
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: AppColors.warning.withValues(alpha: 0.14),
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: const Text(
                                'To\'plamda bor',
                                style: TextStyle(
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w700,
                                  color: AppColors.warning,
                                ),
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(w.translation, style: const TextStyle(fontSize: 14)),
                      if (w.example != null) ...[
                        const SizedBox(height: 4),
                        Text(
                          w.example!,
                          style: TextStyle(
                            fontSize: 12,
                            fontStyle: FontStyle.italic,
                            color: muted,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              IconButton(
                tooltip: 'Olib tashlash',
                icon: Icon(Icons.close_rounded, size: 20, color: muted),
                onPressed: () => setState(() => _results.removeAt(index)),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSaveBar(bool isDark) {
    final count = _selectedCount;
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
      decoration: BoxDecoration(
        color: isDark ? AppColors.darkCard : Colors.white,
        border: Border(
          top: BorderSide(
            color: isDark ? AppColors.darkBorder : AppColors.lightBorder,
          ),
        ),
      ),
      child: SafeArea(
        child: SizedBox(
          width: double.infinity,
          child: ElevatedButton.icon(
            onPressed: (_saving || count == 0) ? null : _save,
            icon: _saving
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.white,
                    ),
                  )
                : const Icon(Icons.playlist_add_check_rounded),
            label: Text(
              _saving ? 'Saqlanmoqda...' : '$count ta so\'zni to\'plamga qo\'shish',
            ),
            style: ElevatedButton.styleFrom(
              padding: const EdgeInsets.symmetric(vertical: 16),
            ),
          ),
        ),
      ),
    );
  }
}
