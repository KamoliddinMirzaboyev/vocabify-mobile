import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../core/constants/app_constants.dart';
import '../core/services/supabase_service.dart';
import '../core/services/offline_queue_service.dart';
import '../core/services/cache_service.dart';
import '../models/profile_model.dart';

class AuthProvider extends ChangeNotifier {
  final Future<void> _coreInitialization;
  User? _user;
  Session? _session;
  ProfileModel? _profile;
  bool _isLoading = true;
  bool _isPasswordRecovery = false;
  bool _isDisposed = false;
  StreamSubscription<AuthState>? _authSubscription;
  int _authGeneration = 0;

  User? get user => _user;
  Session? get session => _session;
  ProfileModel? get profile => _profile;
  bool get isLoading => _isLoading;
  bool get isPasswordRecovery => _isPasswordRecovery;
  bool get isAuthenticated => _user != null && _session != null;

  AuthProvider({Future<void>? coreInitialization})
    : _coreInitialization = coreInitialization ?? Future<void>.value() {
    unawaited(_init());
  }

  Future<void> _init() async {
    try {
      await _coreInitialization;
    } catch (error) {
      debugPrint('Auth initialization unavailable: $error');
      if (!_isDisposed) {
        _isLoading = false;
        notifyListeners();
      }
      return;
    }
    if (_isDisposed) return;
    _session = SupabaseService.currentSession;
    _user = SupabaseService.currentUser;
    CacheService.instance.activateUser(_user?.id);
    await OfflineQueueService.instance.activateUser(_user?.id);

    if (_user != null) {
      // Instant display from local cache
      final cached = await CacheService.instance.getCachedProfile();
      if (cached != null) {
        _profile = cached;
      }
      _isLoading = false;
      notifyListeners();
      loadProfile();
    } else {
      _isLoading = false;
      notifyListeners();
    }

    _authSubscription = SupabaseService.client.auth.onAuthStateChange.listen((
      data,
    ) async {
      final generation = ++_authGeneration;
      if (data.event == AuthChangeEvent.passwordRecovery) {
        _isPasswordRecovery = true;
      } else if (data.event == AuthChangeEvent.signedOut) {
        _isPasswordRecovery = false;
      }
      final session = data.session;
      _session = session;
      _user = session?.user;
      CacheService.instance.activateUser(_user?.id);
      await OfflineQueueService.instance.activateUser(_user?.id);
      if (generation != _authGeneration) return;

      if (_user != null) {
        final cached = await CacheService.instance.getCachedProfile();
        if (generation != _authGeneration) return;
        _profile = cached;
        _isLoading = false;
        notifyListeners();
        loadProfile();
      } else {
        _profile = null;
        _isLoading = false;
        notifyListeners();
      }
    });
  }

  Future<void> loadProfile() async {
    final userId = _user?.id;
    if (userId == null) return;
    final generation = _authGeneration;
    try {
      final res = await SupabaseService.client
          .from('profiles')
          .select(ProfileModel.databaseColumns)
          .eq('id', userId)
          .maybeSingle()
          .timeout(const Duration(seconds: 4));

      if (generation != _authGeneration || _user?.id != userId) return;
      if (res != null) {
        _profile = ProfileModel.fromJson(res);
        await CacheService.instance.cacheProfile(_profile!);
      }
    } catch (e) {
      if (generation != _authGeneration || _user?.id != userId) return;
      debugPrint('Error loading profile: $e');
      // If network fails, try to load from cache if not already loaded
      _profile ??= await CacheService.instance.getCachedProfile();
    } finally {
      if (generation == _authGeneration && _user?.id == userId) {
        _isLoading = false;
        notifyListeners();
      }
    }
  }

  String _formatAuthError(AuthException error, {required bool isSignUp}) {
    final msg = error.message.toLowerCase();
    if (msg.contains('invalid login credentials') ||
        msg.contains('invalid_credentials')) {
      return 'Email yoki parol noto\'g\'ri';
    }
    if (msg.contains('email not confirmed')) {
      return 'Email manzilingiz tasdiqlanmagan. Pochtani tekshiring';
    }
    if (msg.contains('already registered') ||
        msg.contains('already been registered')) {
      return 'Bu email allaqachon ro\'yxatdan o\'tgan';
    }
    if (msg.contains('password should be at least') ||
        msg.contains('weak password')) {
      return 'Parol kamida 8 ta belgidan iborat bo\'lishi kerak';
    }
    if (msg.contains('email address not authorized')) {
      return 'Bu email Supabase test rejimida ruxsat etilmagan (Custom SMTP kerak)';
    }
    if (msg.contains('different from the old password') ||
        msg.contains('same_password')) {
      return 'Yangi parol avvalgi paroldan farqli bo\'lishi kerak';
    }
    if (msg.contains('too many requests') ||
        msg.contains('rate limit') ||
        msg.contains('for security purposes')) {
      return 'Juda ko\'p urinish bo\'ldi. Birozdan so\'ng qayta urinib ko\'ring';
    }
    if (msg.contains('network') ||
        msg.contains('socketexception') ||
        msg.contains('failed host lookup')) {
      return 'Internet aloqasini tekshiring';
    }
    if (error.message.trim().isNotEmpty) {
      return error.message;
    }
    return isSignUp
        ? 'Ro\'yxatdan o\'tishda xatolik yuz berdi'
        : 'Tizimga kirishda xatolik yuz berdi';
  }

  Future<String?> resetPasswordForEmail(String email) async {
    try {
      await SupabaseService.client.auth.resetPasswordForEmail(
        email.trim(),
        redirectTo: AppConstants.passwordResetRedirectUrl,
      );
      return null;
    } on AuthException catch (e) {
      return _formatAuthError(e, isSignUp: false);
    } catch (e) {
      return 'Tiklash havolasini yuborishda xatolik yuz berdi';
    }
  }

  Future<String?> updatePassword(String newPassword) async {
    try {
      final res = await SupabaseService.client.auth.updateUser(
        UserAttributes(password: newPassword.trim()),
      );
      _user = res.user ?? _user;
      _session = SupabaseService.currentSession ?? _session;
      _isPasswordRecovery = false;
      notifyListeners();
      return null;
    } on AuthSessionMissingException {
      return 'Tiklash sessiyasi eskirgan. Parolni tiklashni qaytadan boshlang';
    } on AuthException catch (e) {
      return _formatAuthError(e, isSignUp: false);
    } catch (e) {
      return 'Parolni yangilashda xatolik yuz berdi';
    }
  }

  Future<void> cancelPasswordRecovery() async {
    _isPasswordRecovery = false;
    await signOut();
  }

  Future<String?> signIn(String email, String password) async {
    try {
      final res = await SupabaseService.client.auth.signInWithPassword(
        email: email.trim(),
        password: password.trim(),
      );

      _session = res.session;
      _user = res.user;
      CacheService.instance.activateUser(_user?.id);
      await OfflineQueueService.instance.activateUser(_user?.id);
      await loadProfile();
      return null;
    } on AuthException catch (e) {
      return _formatAuthError(e, isSignUp: false);
    } catch (e) {
      return 'Tizimga kirishda xatolik yuz berdi';
    }
  }

  Future<String?> signUp(String email, String password, String name) async {
    try {
      final res = await SupabaseService.client.auth.signUp(
        email: email.trim(),
        password: password.trim(),
        data: {
          'display_name': name.trim().isEmpty
              ? email.split('@')[0]
              : name.trim(),
        },
      );

      if (res.session == null) {
        return 'Tasdiqlash xati emailingizga yuborildi. Pochtani tasdiqlab qayta kiring';
      }

      _session = res.session;
      _user = res.user;
      CacheService.instance.activateUser(_user?.id);
      await OfflineQueueService.instance.activateUser(_user?.id);

      // Ensure profile exists or is created
      if (_user != null) {
        await loadProfile();
      }

      return null;
    } on AuthException catch (e) {
      return _formatAuthError(e, isSignUp: true);
    } catch (e) {
      return 'Ro\'yxatdan o\'tishda xatolik yuz berdi';
    }
  }

  Future<void> signOut() async {
    _isLoading = true;
    notifyListeners();
    final signingOutUserId = _user?.id;
    ++_authGeneration;
    try {
      await SupabaseService.client.auth.signOut();
    } finally {
      await CacheService.instance.clearUserCache(userId: signingOutUserId);
      _user = null;
      _session = null;
      _profile = null;
      _isPasswordRecovery = false;
      CacheService.instance.activateUser(null);
      await OfflineQueueService.instance.activateUser(null);
      _isLoading = false;
      notifyListeners();
    }
  }

  /// Permanently deletes the account on the server. Returns `null` on success
  /// or a user-facing error message. The user stays signed in on failure so
  /// nothing is reported as deleted when it was not.
  Future<String?> deleteAccount() async {
    final deletingUserId = _user?.id;
    if (deletingUserId == null) return 'Avval tizimga kiring';

    _isLoading = true;
    notifyListeners();
    try {
      await SupabaseService.client.rpc('delete_user_account');
    } catch (e) {
      debugPrint('delete_user_account rpc error: $e');
      _isLoading = false;
      notifyListeners();
      return 'Hisobni o\'chirib bo\'lmadi. Internetni tekshirib, qayta urinib ko\'ring';
    }

    ++_authGeneration;
    try {
      await SupabaseService.client.auth.signOut();
    } catch (_) {}
    await CacheService.instance.clearUserCache(userId: deletingUserId);
    _user = null;
    _session = null;
    _profile = null;
    _isPasswordRecovery = false;
    CacheService.instance.activateUser(null);
    await OfflineQueueService.instance.activateUser(null);
    _isLoading = false;
    notifyListeners();
    return null;
  }

  Future<bool> updateProfile({
    required String displayName,
    required int dailyGoal,
  }) async {
    if (_user == null) return false;
    if (dailyGoal < 1 || dailyGoal > 500) return false;

    final previousProfile = _profile;

    // Optimistic local update
    if (_profile != null) {
      _profile = _profile!.copyWith(
        displayName: displayName,
        dailyGoal: dailyGoal,
      );
      await CacheService.instance.cacheProfile(_profile!);
      notifyListeners();
    }

    try {
      final ok = await OfflineQueueService.instance.queuedWrite(
        QueuedOp(
          kind: OpKind.update,
          table: 'profiles',
          match: {'id': _user!.id},
          values: {
            'display_name': displayName,
            'daily_goal': dailyGoal,
            'updated_at': DateTime.now().toIso8601String(),
          },
        ),
      );
      if (!ok) {
        await _restoreProfile(previousProfile);
        return false;
      }
      OfflineQueueService.instance.flushQueue();
      return true;
    } catch (e) {
      debugPrint('Error updating profile: $e');
      await _restoreProfile(previousProfile);
      return false;
    }
  }

  Future<void> _restoreProfile(ProfileModel? previous) async {
    if (previous == null) return;
    _profile = previous;
    await CacheService.instance.cacheProfile(previous);
    notifyListeners();
  }

  void updateLocalProfile(ProfileModel updatedProfile) {
    if (_profile?.id == updatedProfile.id || _user?.id == updatedProfile.id) {
      _profile = updatedProfile;
      CacheService.instance.cacheProfile(updatedProfile);
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _isDisposed = true;
    _authSubscription?.cancel();
    super.dispose();
  }
}
