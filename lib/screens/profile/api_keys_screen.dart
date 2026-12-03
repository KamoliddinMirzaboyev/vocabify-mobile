import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/constants/app_colors.dart';
import '../../core/services/ai_service.dart';
import '../../core/services/api_key_store.dart';

class ApiKeysScreen extends StatefulWidget {
  const ApiKeysScreen({super.key});

  @override
  State<ApiKeysScreen> createState() => _ApiKeysScreenState();
}

class _ApiKeysScreenState extends State<ApiKeysScreen> {
  Map<AiProvider, String> _saved = {};
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  Future<void> _reload() async {
    final keys = await ApiKeyStore.instance.readAll();
    if (!mounted) return;
    setState(() {
      _saved = keys;
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final muted = isDark ? AppColors.darkTextMuted : AppColors.lightTextMuted;

    return Scaffold(
      appBar: AppBar(title: const Text('AI kalitlari')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
              children: [
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: isDark
                        ? AppColors.darkSecondary
                        : AppColors.brandLight,
                    borderRadius: BorderRadius.circular(18),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                        Icons.lock_outline_rounded,
                        size: 22,
                        color: isDark ? AppColors.brandDark : AppColors.brand,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          'Kalitlar faqat shu qurilmada, shifrlangan xotirada saqlanadi '
                          'va faqat tanlangan AI xizmatiga yuboriladi. Kamida bitta '
                          'kalit kiriting, shunda AI orqali so\'z qo\'shish ishlaydi.',
                          style: TextStyle(
                            fontSize: 13,
                            height: 1.45,
                            color: muted,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                for (final provider in AiProvider.values) ...[
                  _ProviderKeyCard(
                    key: ValueKey('${provider.name}-${_saved[provider]}'),
                    provider: provider,
                    savedKey: _saved[provider],
                    onChanged: _reload,
                  ),
                  const SizedBox(height: 14),
                ],
              ],
            ),
    );
  }
}

class _ProviderKeyCard extends StatefulWidget {
  final AiProvider provider;
  final String? savedKey;
  final Future<void> Function() onChanged;

  const _ProviderKeyCard({
    super.key,
    required this.provider,
    required this.savedKey,
    required this.onChanged,
  });

  @override
  State<_ProviderKeyCard> createState() => _ProviderKeyCardState();
}

class _ProviderKeyCardState extends State<_ProviderKeyCard> {
  late final TextEditingController _controller;
  bool _obscure = true;
  bool _busy = false;

  AiProvider get _p => widget.provider;
  bool get _hasSaved => widget.savedKey != null;

  Color get _accent => switch (_p) {
    AiProvider.groq => const Color(0xFFF55036),
    AiProvider.gemini => const Color(0xFF4285F4),
  };

  IconData get _icon => switch (_p) {
    AiProvider.groq => Icons.bolt_rounded,
    AiProvider.gemini => Icons.auto_awesome_rounded,
  };

  String get _hint => switch (_p) {
    AiProvider.groq => 'Rasm va matn bo\'yicha tez ishlaydi (Llama 4 Vision).',
    AiProvider.gemini => 'Rasmni yaxshi o\'qiydi, bepul limiti bor.',
  };

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.savedKey ?? '');
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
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

  Future<void> _paste() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text?.trim();
    if (text == null || text.isEmpty) return;
    setState(() => _controller.text = text);
  }

  Future<void> _save({bool verify = true}) async {
    final key = _controller.text.trim();
    if (key.isEmpty) {
      _toast('Avval API kalitni kiriting', error: true);
      return;
    }
    setState(() => _busy = true);
    try {
      if (verify) await AiService.testKey(_p, key);
      await ApiKeyStore.instance.write(_p, key);
      _toast('${_p.label} kaliti saqlandi');
      await widget.onChanged();
    } on AiException catch (e) {
      _toast(e.message, error: true);
    } catch (_) {
      _toast('Kalitni saqlab bo\'lmadi', error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _delete() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('${_p.label} kalitini o\'chirish'),
        content: const Text('Kalit qurilmadan o\'chiriladi.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Bekor qilish'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.destructive,
            ),
            child: const Text('O\'chirish'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await ApiKeyStore.instance.delete(_p);
    _toast('${_p.label} kaliti o\'chirildi');
    await widget.onChanged();
  }

  Future<void> _openKeyPage() async {
    final ok = await launchUrl(
      Uri.parse(_p.keyUrl),
      mode: LaunchMode.externalApplication,
    );
    if (!ok) {
      await Clipboard.setData(ClipboardData(text: _p.keyUrl));
      _toast('Havola nusxalandi: ${_p.keyHost}');
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final muted = isDark ? AppColors.darkTextMuted : AppColors.lightTextMuted;

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: isDark ? AppColors.darkCard : Colors.white,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(
          color: isDark ? AppColors.darkBorder : AppColors.lightBorder,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: _accent.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Icon(_icon, color: _accent, size: 24),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _p.label,
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      _hint,
                      style: TextStyle(fontSize: 12, color: muted),
                    ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 5,
                ),
                decoration: BoxDecoration(
                  color: (_hasSaved ? AppColors.success : muted).withValues(
                    alpha: 0.14,
                  ),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  _hasSaved ? 'Ulangan' : 'Kiritilmagan',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: _hasSaved ? AppColors.success : muted,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _controller,
            obscureText: _obscure,
            enableSuggestions: false,
            autocorrect: false,
            enabled: !_busy,
            decoration: InputDecoration(
              labelText: 'API kalit',
              prefixIcon: const Icon(Icons.key_rounded),
              suffixIcon: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    tooltip: 'Qo\'yish',
                    icon: const Icon(Icons.content_paste_rounded, size: 20),
                    onPressed: _paste,
                  ),
                  IconButton(
                    tooltip: _obscure ? 'Ko\'rsatish' : 'Yashirish',
                    icon: Icon(
                      _obscure
                          ? Icons.visibility_outlined
                          : Icons.visibility_off_outlined,
                      size: 20,
                    ),
                    onPressed: () => setState(() => _obscure = !_obscure),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: _openKeyPage,
              icon: const Icon(Icons.open_in_new_rounded, size: 16),
              label: Text('Kalit olish: ${_p.keyHost}'),
              style: TextButton.styleFrom(
                foregroundColor: _accent,
                padding: const EdgeInsets.symmetric(horizontal: 4),
                textStyle: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              if (_hasSaved) ...[
                IconButton(
                  tooltip: 'Kalitni o\'chirish',
                  onPressed: _busy ? null : _delete,
                  icon: const Icon(
                    Icons.delete_outline_rounded,
                    color: AppColors.destructive,
                  ),
                ),
                const SizedBox(width: 4),
              ],
              Expanded(
                child: ElevatedButton.icon(
                  onPressed: _busy ? null : _save,
                  icon: _busy
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : const Icon(Icons.check_circle_outline_rounded, size: 18),
                  label: Text(_busy ? 'Tekshirilmoqda...' : 'Tekshirib saqlash'),
                  style: ElevatedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(vertical: 14),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
