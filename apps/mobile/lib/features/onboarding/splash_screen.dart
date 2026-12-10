import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../core/theme/jadugar_theme.dart';

/// 🪄 Magical Splash Screen
///
/// Shows the Nimmy mascot and brand identity on app launch.
/// After a brief animated delay, navigates to onboarding or home.
class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key});

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _fade;
  late final Animation<double> _scale;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 2),
    );
    _fade = Tween<double>(begin: 0.0, end: 1.0).animate(
      CurvedAnimation(parent: _controller, curve: Curves.easeIn),
    );
    _scale = Tween<double>(begin: 0.8, end: 1.0).animate(
      CurvedAnimation(parent: _controller, curve: Curves.easeOutBack),
    );
    _controller.forward();

    // Navigate after splash delay
    Timer(const Duration(seconds: 3), () {
      if (mounted) {
        context.go('/onboarding');
      }
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: JadugarColors.midnightPurple,
      body: Center(
        child: AnimatedBuilder(
          animation: _controller,
          builder: (context, child) {
            return FadeTransition(
              opacity: _fade,
              child: Transform.scale(
                scale: _scale.value,
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    // Wand glow behind mascot
                    WandGlow(
                      active: true,
                      glowColor: JadugarColors.purpleGlow,
                    ),
                    // Nimmy Mascot
                    const NimmyMascot(
                      expression: JadugarMascotExpression.magicalSuccess,
                      pose: JadugarMascotPose.holdingWand,
                      size: 140,
                      animating: true,
                    ),
                    const SizedBox(height: 32),
                    // Brand name
                    Text(
                      'Jadugar Nimmy',
                      style: JadugarTypography.brandLarge.copyWith(
                        color: JadugarColors.softWhite,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Magic Begins With Nimmy!',
                      style: JadugarTypography.incantation.copyWith(
                        color: JadugarColors.lavender,
                        fontSize: 14,
                      ),
                    ),
                    const SizedBox(height: 40),
                    // Loading sparkles
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: List.generate(5, (index) {
                        return AnimatedBuilder(
                          animation: _controller,
                          builder: (context, child) {
                            final delay = index * 0.2;
                            final time = (_controller.value + delay) % 1.0;
                            return Transform.translate(
                              offset: Offset(0, -4 * time),
                              child: Opacity(
                                opacity: 1.0 - time,
                                child: const Icon(
                                  Icons.star_rounded,
                                  color: JadugarColors.goldenAccent,
                                  size: 12,
                                ),
                              ),
                            );
                          },
                        );
                      }),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

/// 📜 Onboarding Screens
///
/// Multi-page introduction to Jadugar Nimmy AI features.
class OnboardingScreen extends StatefulWidget {
  const OnboardingScreen({super.key});

  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends State<OnboardingScreen> {
  final PageController _pageController = PageController();
  int _currentPage = 0;

  static const _pages = [
    _OnboardingPage(
      title: 'Welcome to Jadugar Nimmy',
      subtitle: 'Your magical AI companion',
      expression: JadugarMascotExpression.happy,
      description:
          'Use voice or text to save memories, manage tasks, and review reminders.',
      icon: Icons.auto_fix_high_rounded,
      color: JadugarColors.magicalPurple,
    ),
    _OnboardingPage(
      title: 'Speak Your Mind',
      subtitle: 'Voice-first AI interactions',
      expression: JadugarMascotExpression.thinking,
      description:
          'Tap the microphone to speak. Hands-free wake activation is not available in this build.',
      icon: Icons.mic_rounded,
      color: JadugarColors.lavender,
    ),
    _OnboardingPage(
      title: 'Create Magic',
      subtitle: 'Tasks and reminders at your fingertips',
      expression: JadugarMascotExpression.excited,
      description:
          'Review proposed actions before saving changes, then check your action history for the result.',
      icon: Icons.auto_awesome_rounded,
      color: JadugarColors.goldenAccent,
    ),
    _OnboardingPage(
      title: 'Your Magical Library',
      subtitle: 'Keep what matters to you',
      expression: JadugarMascotExpression.magicalSuccess,
      description:
          'Save the notes and memories you choose, then find them in your library.',
      icon: Icons.library_books_rounded,
      color: JadugarColors.softPink,
    ),
  ];

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: JadugarColors.midnightPurple,
      body: Column(
        children: [
          Expanded(
            child: PageView.builder(
              controller: _pageController,
              itemCount: _pages.length,
              onPageChanged: (index) => setState(() => _currentPage = index),
              itemBuilder: (context, index) {
                return _OnboardingPageWidget(page: _pages[index]);
              },
            ),
          ),
          // Page indicators
          Padding(
            padding: const EdgeInsets.all(JadugarSpacing.lg),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: List.generate(_pages.length, (index) {
                return AnimatedContainer(
                  duration: JadugarDurations.fast,
                  width: _currentPage == index ? 24 : 8,
                  height: 8,
                  decoration: BoxDecoration(
                    color: _currentPage == index
                        ? JadugarColors.magicalPurple
                        : JadugarColors.magicalPurple.withValues(alpha: 0.3),
                    borderRadius: BorderRadius.circular(JadugarRadius.pill),
                  ),
                );
              }),
            ),
          ),
          // Action button
          Padding(
            padding: const EdgeInsets.all(JadugarSpacing.lg),
            child: MagicalButton(
              label: _currentPage == _pages.length - 1
                  ? 'Start Magic'
                  : 'Next',
              icon: Icons.arrow_forward_rounded,
              isPrimary: true,
              onPressed: () {
                if (_currentPage == _pages.length - 1) {
                  context.go('/home');
                } else {
                  _pageController.nextPage(
                    duration: JadugarDurations.medium,
                    curve: Curves.easeInOut,
                  );
                }
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _OnboardingPage {
  final String title;
  final String subtitle;
  final JadugarMascotExpression expression;
  final String description;
  final IconData icon;
  final Color color;

  const _OnboardingPage({
    required this.title,
    required this.subtitle,
    required this.expression,
    required this.description,
    required this.icon,
    required this.color,
  });
}

class _OnboardingPageWidget extends StatelessWidget {
  final _OnboardingPage page;

  const _OnboardingPageWidget({required this.page});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(JadugarSpacing.lg),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          // Magical icon background
          Container(
            width: 100,
            height: 100,
            decoration: BoxDecoration(
              color: page.color.withValues(alpha: 0.15),
              shape: BoxShape.circle,
              border: Border.all(
                color: page.color.withValues(alpha: 0.4),
                width: 2,
              ),
            ),
            child: Icon(page.icon, color: page.color, size: 40),
          ),
          const SizedBox(height: 32),
          // Mascot
          NimmyMascot(
            expression: page.expression,
            pose: JadugarMascotPose.holdingWand,
            size: 130,
            animating: true,
          ),
          const SizedBox(height: 32),
          // Title
          Text(
            page.title,
            style: JadugarTypography.brandLarge.copyWith(
              color: JadugarColors.softWhite,
            ),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 8),
          // Subtitle
          Text(
            page.subtitle,
            style: JadugarTypography.incantation.copyWith(
              color: page.color,
              fontSize: 14,
            ),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 24),
          // Description
          Text(
            page.description,
            style: JadugarTypography.spellText.copyWith(
              fontSize: 15,
              color: JadugarColors.parchmentInk,
            ),
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }
}

/// 🪄 Magic Tools Screen
///
/// Grid of magical AI tools with folded paper cards.
class MagicToolsScreen extends StatelessWidget {
  const MagicToolsScreen({super.key});

  static const _tools = [
    _Tool(
      title: 'AI Chat Assistant',
      subtitle: 'Talk to Nimmy',
      icon: Icons.chat_bubble_rounded,
      color: JadugarColors.magicalPurple,
      route: '/voice',
    ),
    _Tool(
      title: 'AI Image Generator',
      subtitle: 'Create visual magic',
      icon: Icons.auto_awesome_rounded,
      color: JadugarColors.lavender,
      route: '/image-generator',
    ),
    _Tool(
      title: 'AI Content Writer',
      subtitle: 'Write with magic',
      icon: Icons.edit_rounded,
      color: JadugarColors.goldenAccent,
      route: '/content-writer',
    ),
    _Tool(
      title: 'AI Code Helper',
      subtitle: 'Code like a wizard',
      icon: Icons.code_rounded,
      color: JadugarColors.lavender,
      route: '/code-helper',
    ),
    _Tool(
      title: 'AI Study Buddy',
      subtitle: 'Learn anything',
      icon: Icons.school_rounded,
      color: JadugarColors.softPink,
      route: '/study-buddy',
    ),
    _Tool(
      title: 'AI Translator',
      subtitle: 'Speak every language',
      icon: Icons.translate_rounded,
      color: JadugarColors.lavender,
      route: '/translator',
    ),
    _Tool(
      title: 'AI Story Generator',
      subtitle: 'Weave tales',
      icon: Icons.book_rounded,
      color: JadugarColors.magicalPurple,
      route: '/story-generator',
    ),
    _Tool(
      title: 'AI Summarizer',
      subtitle: 'Condense magic',
      icon: Icons.summarize_rounded,
      color: JadugarColors.goldenAccent,
      route: '/summarizer',
    ),
  ];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: JadugarColors.midnightPurple,
      appBar: AppBar(
        title: const Text('Magic Tools'),
        centerTitle: true,
        backgroundColor: Colors.transparent,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_rounded),
          onPressed: () => context.pop(),
        ),
      ),
      body: Padding(
        padding: const EdgeInsets.all(JadugarSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const MagicalStatusBadge(
              label: '8 Magical Tools',
              color: JadugarColors.goldenAccent,
              icon: Icons.star_rounded,
            ),
            const SizedBox(height: JadugarSpacing.lg),
            Expanded(
              child: GridView.builder(
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 2,
                  childAspectRatio: 0.85,
                  crossAxisSpacing: JadugarSpacing.md,
                  mainAxisSpacing: JadugarSpacing.md,
                ),
                itemCount: _tools.length,
                itemBuilder: (context, index) {
                  final tool = _tools[index];
                  return _ToolCard(tool: tool);
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Tool {
  final String title;
  final String subtitle;
  final IconData icon;
  final Color color;
  final String route;

  const _Tool({
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.color,
    required this.route,
  });
}

class _ToolCard extends StatelessWidget {
  final _Tool tool;

  const _ToolCard({required this.tool});

  @override
  Widget build(BuildContext context) {
    return FoldedPaperCard(
      padding: const EdgeInsets.all(JadugarSpacing.md),
      surfaceColor: JadugarColors.creamPaper,
      border: Border.all(
        color: tool.color.withValues(alpha: 0.3),
        width: 1.5,
      ),
      onTap: () {
        // Navigate to tool route
        // Note: Actual tool screens need to be implemented
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('${tool.title} coming soon in next phase'),
            backgroundColor: JadugarColors.midnightPurple,
          ),
        );
      },
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Container(
            width: 56,
            height: 56,
            decoration: BoxDecoration(
              color: tool.color.withValues(alpha: 0.15),
              shape: BoxShape.circle,
              border: Border.all(
                color: tool.color.withValues(alpha: 0.4),
                width: 2,
              ),
            ),
            child: Icon(tool.icon, color: tool.color, size: 28),
          ),
          const SizedBox(height: 16),
          Text(
            tool.title,
            style: const TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              color: JadugarColors.midnightPurple,
            ),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 6),
          Text(
            tool.subtitle,
            style: TextStyle(
              fontSize: 12,
              color: JadugarColors.parchmentMuted,
            ),
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }
}
