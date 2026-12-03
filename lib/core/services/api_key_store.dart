import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum AiProvider {
  groq('Groq', 'console.groq.com/keys', 'https://console.groq.com/keys'),
  gemini(
    'Gemini',
    'aistudio.google.com/apikey',
    'https://aistudio.google.com/apikey',
  );

  const AiProvider(this.label, this.keyHost, this.keyUrl);

  final String label;
  final String keyHost;
  final String keyUrl;
}

/// Stores the user's own AI API keys in the platform keystore/keychain.
class ApiKeyStore {
  ApiKeyStore._();
  static final ApiKeyStore instance = ApiKeyStore._();

  static const _storage = FlutterSecureStorage();
  static const _preferredKey = 'ai_preferred_provider';

  String _storageKey(AiProvider p) => 'ai_api_key_${p.name}';

  /// Removes whitespace, quotes and a pasted "Bearer " prefix so a key copied
  /// from a console or curl example still works.
  static String sanitizeKey(String raw) {
    var key = raw.trim().replaceAll(RegExp(r'''^["']+|["']+$'''), '');
    key = key.replaceFirst(RegExp(r'^bearer\s+', caseSensitive: false), '');
    return key.replaceAll(RegExp(r'\s+'), '');
  }

  Future<String?> read(AiProvider provider) async {
    try {
      final value = await _storage.read(key: _storageKey(provider));
      if (value == null || value.trim().isEmpty) return null;
      return value.trim();
    } catch (_) {
      return null;
    }
  }

  Future<void> write(AiProvider provider, String key) =>
      _storage.write(key: _storageKey(provider), value: sanitizeKey(key));

  Future<void> delete(AiProvider provider) =>
      _storage.delete(key: _storageKey(provider));

  Future<Map<AiProvider, String>> readAll() async {
    final result = <AiProvider, String>{};
    for (final p in AiProvider.values) {
      final key = await read(p);
      if (key != null) result[p] = key;
    }
    return result;
  }

  Future<AiProvider?> preferredProvider() async {
    final prefs = await SharedPreferences.getInstance();
    final name = prefs.getString(_preferredKey);
    for (final p in AiProvider.values) {
      if (p.name == name) return p;
    }
    return null;
  }

  Future<void> setPreferredProvider(AiProvider provider) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_preferredKey, provider.name);
  }
}
