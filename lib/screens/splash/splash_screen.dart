import 'dart:async';

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';

import '../../core/constants/app_colors.dart';
import '../../core/constants/app_constants.dart';
import '../../providers/auth_provider.dart';
import '../../providers/decks_provider.dart';
import '../../providers/cards_provider.dart';
import '../../providers/stats_provider.dart';
import '../../main.dart';

class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key});

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _animController;
  late final Animation<double> _logoScaleAnimation;
  late final Animation<double> _glowOpacityAnimation;
  late final Animation<double> _titleFadeAnimation;
  late final Animation<double> _titleSlideAnimation;
  late final Animation<double> _footerFadeAnimation;
  Timer? _bootTimer;

  @override
  void initState() {
    super.initState();

    _animController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 950),
    );

    // Logo starts visible to hand off seamlessly from the native Android
    // splash screen, then settles with a crisp spring-like bounce.
    _logoScaleAnimation = TweenSequence<double>([
      TweenSequenceItem(
        tween: Tween<double>(
          begin: 0.92,
          end: 1.04,
        ).chain(CurveTween(curve: Curves.easeOutCubic)),
        weight: 55,
      ),
      TweenSequenceItem(
        tween: Tween<double>(
          begin: 1.04,
          end: 1.0,
        ).chain(CurveTween(curve: Curves.easeOutCubic)),
        weight: 45,
      ),
    ]).animate(_animController);

    _glowOpacityAnimation = CurvedAnimation(
      parent: _animController,
      curve: const Interval(0.0, 0.7, curve: Curves.easeOut),
    );

    _titleFadeAnimation = CurvedAnimation(
      parent: _animController,
      curve: const Interval(0.18, 0.78, curve: Curves.easeOutCubic),
    );

    _titleSlideAnimation = Tween<double>(begin: 16.0, end: 0.0).animate(
      CurvedAnimation(
        parent: _animController,
        curve: const Interval(0.18, 0.78, curve: Curves.easeOutCubic),
      ),
    );

    _footerFadeAnimation = CurvedAnimation(
      parent: _animController,
      curve: const Interval(0.45, 1.0, curve: Curves.easeOut),
    );

    _animController.forward();
    _startBootSequence();
  }

  @override
  void dispose() {
    _bootTimer?.cancel();
    _animController.dispose();
    super.dispose();
  }

  Future<void> _startBootSequence() async {
    final startTime = DateTime.now();

    final auth = context.read<AuthProvider>();
    final decksProv = context.read<DecksProvider>();
    final cardsProv = context.read<CardsProvider>();
    final statsProv = context.read<StatsProvider>();

    try {
      // 1. Wait until auth initialization check completes (max 1.5s)
      int waited = 0;
      while (auth.isLoading && waited < 1500) {
        await Future.delayed(const Duration(milliseconds: 50));
        waited += 50;
      }

      final user = auth.user;
      if (user != null) {
        // Start cache hydration and network refresh while the splash animation
        // is still running. Home renders from cache without waiting on network.
        unawaited(
          Future.wait([
            decksProv.loadDecks(user.id),
            cardsProv.loadAllCards(user.id),
            statsProv.loadStats(user.id),
          ]),
        );
      }
    } catch (e) {
      debugPrint('Boot sequence warmup notice: $e');
    }

    // Load the Inter weights while the splash is visible so text never swaps
    // from the fallback font to Inter after the first screen is shown.
    try {
      await GoogleFonts.pendingFonts([
        GoogleFonts.inter(),
        GoogleFonts.inter(fontWeight: FontWeight.w500),
        GoogleFonts.inter(fontWeight: FontWeight.w600),
        GoogleFonts.inter(fontWeight: FontWeight.bold),
      ]).timeout(const Duration(seconds: 2));
    } catch (_) {}

    final elapsed = DateTime.now().difference(startTime).inMilliseconds;
    const minDisplayMs = 1150;
    if (elapsed < minDisplayMs && mounted) {
      final completer = Completer<void>();
      _bootTimer = Timer(Duration(milliseconds: minDisplayMs - elapsed), () {
        if (!completer.isCompleted) completer.complete();
      });
      await completer.future;
    }

    if (!mounted) return;

    // Smooth fade + gentle scale handoff to reactive AuthGate
    Navigator.of(context).pushReplacement(
      PageRouteBuilder(
        pageBuilder: (context, animation, secondaryAnimation) =>
            const AuthGate(),
        transitionsBuilder: (context, animation, secondaryAnimation, child) {
          final curve = CurvedAnimation(
            parent: animation,
            curve: Curves.easeOutCubic,
          );
          return FadeTransition(
            opacity: curve,
            child: ScaleTransition(
              scale: Tween<double>(begin: 0.985, end: 1.0).animate(curve),
              child: child,
            ),
          );
        },
        transitionDuration: const Duration(milliseconds: 360),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bgColor = isDark ? AppColors.darkBg : AppColors.lightBg;

    return Scaffold(
      backgroundColor: bgColor,
      body: Container(
        width: double.infinity,
        height: double.infinity,
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: isDark
                ? [AppColors.darkBg, const Color(0xFF0E172B)]
                : [AppColors.lightBg, const Color(0xFFEDF2FA)],
          ),
        ),
        child: SafeArea(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Spacer(flex: 2),

              // Animated Logo Card (matches native Android splash card 1:1)
              AnimatedBuilder(
                animation: _animController,
                builder: (context, child) {
                  return Transform.scale(
                    scale: _logoScaleAnimation.value,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(28),
                        boxShadow: [
                          BoxShadow(
                            color: (isDark
                                    ? AppColors.brandDark
                                    : AppColors.brand)
                                .withValues(
                                  alpha:
                                      (isDark ? 0.28 : 0.16) *
                                      _glowOpacityAnimation.value,
                                ),
                            blurRadius: 28,
                            spreadRadius: 2,
                            offset: const Offset(0, 10),
                          ),
                        ],
                      ),
                      child: child,
                    ),
                  );
                },
                child: Container(
                  width: 104,
                  height: 104,
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF8FAFC),
                    borderRadius: BorderRadius.circular(28),
                  ),
                  child: Image.asset(
                    'assets/images/app_icon_foreground.png',
                    fit: BoxFit.contain,
                    cacheWidth: 384,
                    errorBuilder: (context, error, stackTrace) => Image.asset(
                      'assets/images/app_icon.png',
                      fit: BoxFit.contain,
                      cacheWidth: 384,
                      errorBuilder: (context, error, stackTrace) => const Icon(
                        Icons.menu_book_rounded,
                        size: 56,
                        color: AppColors.brand,
                      ),
                    ),
                  ),
                ),
              ),

              const SizedBox(height: 26),

              // Animated Title & Tagline
              AnimatedBuilder(
                animation: _animController,
                builder: (context, child) {
                  return Opacity(
                    opacity: _titleFadeAnimation.value,
                    child: Transform.translate(
                      offset: Offset(0, _titleSlideAnimation.value),
                      child: child,
                    ),
                  );
                },
                child: Column(
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          'Vocabify',
                          style: TextStyle(
                            fontSize: 32,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -0.5,
                            color: isDark ? Colors.white : AppColors.brand,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            gradient: const LinearGradient(
                              colors: [AppColors.brand, AppColors.brandDark],
                            ),
                            borderRadius: BorderRadius.circular(7),
                          ),
                          child: const Text(
                            'PRO',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 10,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 0.6,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'So\'zlarni oson va samarali yodlang',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w500,
                        color: isDark
                            ? AppColors.darkTextMuted
                            : AppColors.lightTextMuted,
                        letterSpacing: 0.2,
                      ),
                    ),
                  ],
                ),
              ),

              const Spacer(flex: 2),

              // Subtle Loading Indicator & Version
              FadeTransition(
                opacity: _footerFadeAnimation,
                child: Padding(
                  padding: const EdgeInsets.only(bottom: 24),
                  child: Column(
                    children: [
                      SizedBox(
                        width: 22,
                        height: 22,
                        child: CircularProgressIndicator(
                          strokeWidth: 2.2,
                          valueColor: AlwaysStoppedAnimation<Color>(
                            isDark ? AppColors.brandDark : AppColors.brand,
                          ),
                        ),
                      ),
                      const SizedBox(height: 14),
                      Text(
                        'v${AppConstants.appVersion} • Offline Ready',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w500,
                          color: isDark
                              ? const Color(0xFF64748B)
                              : const Color(0xFF94A3B8),
                          letterSpacing: 0.4,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
