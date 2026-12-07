import 'package:flutter/material.dart';
import '../main.dart';
import '../services/auth_service.dart';
import '../utils/app_colors.dart';

class OnboardingScreen extends StatefulWidget {
  const OnboardingScreen({super.key});

  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends State<OnboardingScreen> {
  final PageController _pageController = PageController();
  int _currentPage = 0;

  final List<OnboardingSlide> _slides = const [
    OnboardingSlide(
      title: 'Study smarter,\nnot longer.',
      subtitle:
          'Ask the AI tutor anything from your syllabus and get step-by-step explanations in English or Urdu.',
    ),
    OnboardingSlide(
      title: 'Know exactly what\nto revise.',
      subtitle:
          'Quizzes from your own notes. Learnozi tracks your accuracy and answer time, then flags your weak topics.',
    ),
    OnboardingSlide(
      title: 'Build a habit\nthat sticks.',
      subtitle: 'Spaced-repetition flashcards, a focus timer and a study planner keep you on track until exam day.',
    ),
  ];

  void _finishOnboarding() {
    Navigator.of(context).pushReplacement(
      PageRouteBuilder(
        transitionDuration: const Duration(milliseconds: 500),
        pageBuilder: (context, animation, secondaryAnimation) => const AuthWrapper(),
        transitionsBuilder: (context, animation, secondaryAnimation, child) {
          return FadeTransition(opacity: animation, child: child);
        },
      ),
    );
  }

  void _onNext() {
    if (_currentPage < _slides.length - 1) {
      _pageController.nextPage(
        duration: const Duration(milliseconds: 400),
        curve: Curves.easeInOutCubic,
      );
    } else {
      _finishOnboarding();
    }
  }

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  // ---------------------------------------------------------------------------
  // Illustrations: floating product cards on an emerald panel
  // ---------------------------------------------------------------------------
  Widget _floatingCard({required Widget child, required Color color, double? width}) {
    return Container(
      width: width,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(20)),
      child: child,
    );
  }

  Widget _illustration(int index) {
    final List<Widget> layers;
    switch (index) {
      case 0:
        layers = [
          Positioned(
            left: 22,
            right: 52,
            top: 28,
            child: _floatingCard(
              color: Colors.white,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 32,
                    height: 32,
                    decoration: BoxDecoration(color: AppColors.ink, borderRadius: BorderRadius.circular(10)),
                    child: const Icon(Icons.chat_bubble_outline_rounded, color: AppColors.lime, size: 17),
                  ),
                  const SizedBox(width: 10),
                  const Expanded(
                    child: Text.rich(
                      TextSpan(
                        children: [
                          TextSpan(
                            text: 'AI Tutor\n',
                            style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.primary),
                          ),
                          TextSpan(
                            text: 'Recursion is a function calling itself on a smaller problem until it hits a base case.',
                          ),
                        ],
                      ),
                      style: TextStyle(fontSize: 13, height: 1.4, color: AppColors.ink),
                    ),
                  ),
                ],
              ),
            ),
          ),
          Positioned(
            right: 22,
            bottom: 28,
            child: _floatingCard(
              color: AppColors.lime,
              width: 180,
              child: const Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('ENGLISH · اردو',
                      style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.limeDeep)),
                  SizedBox(height: 4),
                  Text('Explain it in Urdu',
                      style: TextStyle(fontFamily: 'SpaceGrotesk', fontSize: 18, color: AppColors.ink)),
                ],
              ),
            ),
          ),
        ];
        break;
      case 1:
        layers = [
          Positioned(
            right: 22,
            top: 28,
            child: _floatingCard(
              color: AppColors.lime,
              width: 180,
              child: const Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('QUIZ SCORE',
                      style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.limeDeep)),
                  SizedBox(height: 4),
                  Text('8 / 10',
                      style: TextStyle(fontFamily: 'SpaceGrotesk', fontSize: 32, color: AppColors.ink)),
                  Text('Data Structures · MCQ', style: TextStyle(fontSize: 12, color: AppColors.limeDeep)),
                ],
              ),
            ),
          ),
          Positioned(
            left: 22,
            bottom: 28,
            child: _floatingCard(
              color: Colors.white,
              width: 210,
              child: const Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('NEEDS ATTENTION',
                      style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.ember)),
                  SizedBox(height: 4),
                  Text('Normalization',
                      style: TextStyle(fontFamily: 'SpaceGrotesk', fontSize: 17, color: AppColors.ink)),
                  Text('48% accuracy', style: TextStyle(fontSize: 12, color: AppColors.textSecondary)),
                ],
              ),
            ),
          ),
        ];
        break;
      default:
        layers = [
          Positioned(
            left: 22,
            top: 28,
            child: _floatingCard(
              color: AppColors.ink,
              width: 200,
              child: const Row(
                children: [
                  Icon(Icons.local_fire_department_rounded, color: Color(0xFFFFB48A), size: 26),
                  SizedBox(width: 12),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('12 days',
                          style: TextStyle(fontFamily: 'SpaceGrotesk', fontSize: 18, color: Colors.white)),
                      Text('study streak', style: TextStyle(fontSize: 12, color: Color(0xFFB7C2BD))),
                    ],
                  ),
                ],
              ),
            ),
          ),
          Positioned(
            right: 22,
            bottom: 28,
            child: _floatingCard(
              color: Colors.white,
              width: 190,
              child: const Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('FOCUS TIMER',
                      style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.primary)),
                  SizedBox(height: 4),
                  Text('25:00', style: TextStyle(fontFamily: 'SpaceGrotesk', fontSize: 30, color: AppColors.ink)),
                ],
              ),
            ),
          ),
        ];
    }
    return Container(
      decoration: BoxDecoration(color: AppColors.primary, borderRadius: BorderRadius.circular(32)),
      clipBehavior: Clip.antiAlias,
      child: Stack(children: layers),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isLastPage = _currentPage == _slides.length - 1;

    return Scaffold(
      backgroundColor: AppColors.background,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  onPressed: _finishOnboarding,
                  style: TextButton.styleFrom(foregroundColor: AppColors.textSecondary, minimumSize: const Size(44, 44)),
                  child: const Text('Skip', style: TextStyle(fontWeight: FontWeight.w600)),
                ),
              ),
              Expanded(
                child: PageView.builder(
                  controller: _pageController,
                  itemCount: _slides.length,
                  onPageChanged: (i) => setState(() => _currentPage = i),
                  itemBuilder: (context, index) {
                    final slide = _slides[index];
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(child: _illustration(index)),
                        const SizedBox(height: 24),
                        Text(
                          slide.title,
                          style: const TextStyle(
                            fontFamily: 'SpaceGrotesk',
                            fontSize: 32,
                            height: 1.1,
                            letterSpacing: -0.8,
                            fontWeight: FontWeight.w500,
                            color: AppColors.ink,
                          ),
                        ),
                        const SizedBox(height: 12),
                        Text(
                          slide.subtitle,
                          style: const TextStyle(fontSize: 15, height: 1.5, color: AppColors.textSecondary),
                        ),
                      ],
                    );
                  },
                ),
              ),
              const SizedBox(height: 20),
              Row(
                children: List.generate(_slides.length, (i) {
                  final active = i == _currentPage;
                  return AnimatedContainer(
                    duration: const Duration(milliseconds: 250),
                    margin: const EdgeInsets.only(right: 6),
                    width: active ? 24 : 6,
                    height: 6,
                    decoration: BoxDecoration(
                      color: active ? AppColors.ink : const Color(0xFFC9CEC7),
                      borderRadius: BorderRadius.circular(3),
                    ),
                  );
                }),
              ),
              const SizedBox(height: 20),
              SizedBox(
                height: 56,
                child: ElevatedButton(
                  onPressed: _onNext,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.ink,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(isLastPage ? 'Get started' : 'Next',
                          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
                      const SizedBox(width: 8),
                      const Icon(Icons.arrow_forward_rounded, size: 18),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 6),
              TextButton(
                onPressed: () {
                  AuthService().loginAsDemoStudent();
                  _finishOnboarding();
                },
                style: TextButton.styleFrom(foregroundColor: AppColors.ink, minimumSize: const Size(44, 48)),
                child: const Text('Explore as a demo student',
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class OnboardingSlide {
  final String title;
  final String subtitle;

  const OnboardingSlide({
    required this.title,
    required this.subtitle,
  });
}
