import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../core/constants/app_colors.dart';
import '../core/services/widget_service.dart';
import '../providers/auth_provider.dart';
import '../providers/decks_provider.dart';
import '../providers/cards_provider.dart';
import '../providers/stats_provider.dart';
import '../providers/study_provider.dart';
import '../providers/quiz_provider.dart';
import 'home/home_screen.dart';
import 'decks/decks_screen.dart';
import 'stats/stats_screen.dart';
import 'profile/profile_screen.dart';
import 'study/study_screen.dart';

class MainNavigationScreen extends StatefulWidget {
  final int initialIndex;
  const MainNavigationScreen({super.key, this.initialIndex = 0});

  @override
  State<MainNavigationScreen> createState() => _MainNavigationScreenState();
}

class _MainNavigationScreenState extends State<MainNavigationScreen> {
  late int _currentIndex;
  final List<Widget?> _screens = List<Widget?>.filled(4, null);
  late final AuthProvider _auth;
  StreamSubscription<Uri?>? _widgetClicks;

  @override
  void initState() {
    super.initState();
    _currentIndex = widget.initialIndex.clamp(0, _screens.length - 1);
    _screens[_currentIndex] = _buildScreen(_currentIndex);
    _auth = context.read<AuthProvider>();
    _auth.addListener(_handleAuthChanged);
    _widgetClicks = WidgetService.clicks.listen(_handleWidgetUri);
    WidgetService.getLaunchUri().then(_handleWidgetUri);

    WidgetsBinding.instance.addPostFrameCallback((_) {
      final user = context.read<AuthProvider>().user;
      if (user != null) {
        context.read<DecksProvider>().loadDecks(user.id);
        context.read<CardsProvider>().loadAllCards(user.id);
        context.read<StatsProvider>().loadStats(user.id);
      }
    });
  }

  /// Drops in-memory data when the session ends for any reason (manual
  /// sign-out, expired session, account deletion).
  void _handleAuthChanged() {
    if (_auth.isLoading || _auth.isAuthenticated || !mounted) return;
    context.read<DecksProvider>().clear();
    context.read<CardsProvider>().clear();
    context.read<StatsProvider>().clear();
    context.read<StudyProvider>().clear();
    context.read<QuizProvider>().clear();
  }

  /// Opens the study session when the Home Screen widget (`vocabify://study`)
  /// is tapped.
  void _handleWidgetUri(Uri? uri) {
    if (uri == null || !mounted) return;
    if (uri.scheme == 'vocabify' && uri.host == 'study') {
      Navigator.of(
        context,
      ).push(MaterialPageRoute(builder: (_) => const StudyScreen()));
    }
  }

  @override
  void dispose() {
    _widgetClicks?.cancel();
    _auth.removeListener(_handleAuthChanged);
    super.dispose();
  }

  void _onTabSelected(int index) {
    if (_currentIndex == index) return;
    HapticFeedback.selectionClick();
    setState(() {
      _currentIndex = index;
      _screens[index] ??= _buildScreen(index);
    });
  }

  Widget _buildScreen(int index) => switch (index) {
    0 => const HomeScreen(),
    1 => const DecksScreen(),
    2 => const StatsScreen(),
    _ => const ProfileScreen(),
  };

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Scaffold(
      body: SmoothIndexedStack(
        index: _currentIndex,
        children: _screens
            .map((screen) => screen ?? const SizedBox.shrink())
            .toList(growable: false),
      ),
      bottomNavigationBar: Container(
        decoration: BoxDecoration(
          color: isDark ? AppColors.darkCard : Colors.white,
          border: Border(
            top: BorderSide(
              color: isDark ? AppColors.darkBorder : AppColors.lightBorder,
              width: 1,
            ),
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: isDark ? 0.2 : 0.04),
              blurRadius: 10,
              offset: const Offset(0, -3),
            ),
          ],
        ),
        child: SafeArea(
          child: SizedBox(
            height: 64,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceAround,
              children: [
                _buildNavItem(0, Icons.home_rounded, 'Bosh sahifa'),
                _buildNavItem(1, Icons.auto_stories_rounded, 'To\'plam'),
                _buildNavItem(2, Icons.bar_chart_rounded, 'Statistika'),
                _buildNavItem(3, Icons.person_rounded, 'Profil'),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildNavItem(int index, IconData icon, String label) {
    final isSelected = _currentIndex == index;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final activeColor = isDark ? AppColors.brandDark : AppColors.brand;
    final inactiveColor = isDark
        ? AppColors.darkTextMuted
        : AppColors.lightTextMuted;

    return InkWell(
      onTap: () => _onTabSelected(index),
      borderRadius: BorderRadius.circular(16),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 5),
        decoration: BoxDecoration(
          color: isSelected
              ? activeColor.withValues(alpha: isDark ? 0.18 : 0.10)
              : Colors.transparent,
          borderRadius: BorderRadius.circular(16),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            AnimatedScale(
              scale: isSelected ? 1.08 : 1.0,
              duration: const Duration(milliseconds: 200),
              curve: Curves.easeOutBack,
              child: Icon(
                icon,
                size: 22,
                color: isSelected ? activeColor : inactiveColor,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              label,
              style: TextStyle(
                fontSize: 10.5,
                fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
                color: isSelected ? activeColor : inactiveColor,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A smooth IndexedStack that crossfades the incoming tab over the outgoing tab
/// without flashing the empty scaffold background, while preserving tab state.
class SmoothIndexedStack extends StatefulWidget {
  final int index;
  final List<Widget> children;
  final Duration duration;

  const SmoothIndexedStack({
    super.key,
    required this.index,
    required this.children,
    this.duration = const Duration(milliseconds: 240),
  });

  @override
  State<SmoothIndexedStack> createState() => _SmoothIndexedStackState();
}

class _SmoothIndexedStackState extends State<SmoothIndexedStack>
    with SingleTickerProviderStateMixin {
  late AnimationController _controller;
  late Animation<double> _fadeAnimation;
  late int _currentIndex;
  int? _previousIndex;
  int _direction = 1;

  @override
  void initState() {
    super.initState();
    _currentIndex = widget.index;
    _controller = AnimationController(
      vsync: this,
      duration: widget.duration,
      value: 1.0,
    );
    _controller.addStatusListener((status) {
      if (status == AnimationStatus.completed && _previousIndex != null) {
        setState(() => _previousIndex = null);
      }
    });
    _fadeAnimation = CurvedAnimation(
      parent: _controller,
      curve: Curves.easeOutCubic,
    );
  }

  @override
  void didUpdateWidget(SmoothIndexedStack oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.index != _currentIndex) {
      _direction = widget.index > _currentIndex ? 1 : -1;
      _previousIndex = _currentIndex;
      _currentIndex = widget.index;
      _controller.forward(from: 0.0);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final orderedIndices = <int>[
      for (int i = 0; i < widget.children.length; i++)
        if (i != _currentIndex && i != _previousIndex) i,
      if (_previousIndex != null && _previousIndex != _currentIndex)
        _previousIndex!,
      _currentIndex,
    ];

    return Stack(
      fit: StackFit.expand,
      children: [
        for (final i in orderedIndices) _buildChild(i),
      ],
    );
  }

  Widget _buildChild(int i) {
    final isCurrent = i == _currentIndex;
    final isPrevious = i == _previousIndex;
    final visible = isCurrent || isPrevious;

    Widget child = RepaintBoundary(
      child: TickerMode(
        enabled: isCurrent,
        child: IgnorePointer(
          ignoring: !isCurrent,
          child: widget.children[i],
        ),
      ),
    );

    if (isCurrent && _previousIndex != null) {
      final slideIn = Tween<Offset>(
        begin: Offset(0.025 * _direction, 0),
        end: Offset.zero,
      ).animate(_fadeAnimation);
      child = FadeTransition(
        opacity: _fadeAnimation,
        child: SlideTransition(position: slideIn, child: child),
      );
    }

    return Offstage(
      key: ValueKey<int>(i),
      offstage: !visible,
      child: child,
    );
  }
}
