import 'package:flutter/material.dart';

class AppAnimations {
  /// Modern, buttery-smooth Fade + Micro-Slide Transition
  static Route createRoute(Widget page) {
    return PageRouteBuilder(
      pageBuilder: (context, animation, secondaryAnimation) => page,
      transitionsBuilder: (context, animation, secondaryAnimation, child) {
        final curve = CurvedAnimation(
          parent: animation,
          curve: Curves.easeOutQuart,
          reverseCurve: Curves.easeInCubic,
        );
        return FadeTransition(
          opacity: curve,
          child: SlideTransition(
            position: Tween<Offset>(
              begin: const Offset(0.02, 0),
              end: Offset.zero,
            ).animate(curve),
            child: child,
          ),
        );
      },
      transitionDuration: const Duration(milliseconds: 260),
      reverseTransitionDuration: const Duration(milliseconds: 220),
    );
  }

  /// Reusable Scale-on-Tap effect for buttons
  static Widget scaleOnTap({
    required Widget child,
    required VoidCallback? onTap,
    double scale = 0.96,
  }) {
    return _ScaleOnTapWrapper(
      onTap: onTap,
      scale: scale,
      child: child,
    );
  }
}

class _ScaleOnTapWrapper extends StatefulWidget {
  final Widget child;
  final VoidCallback? onTap;
  final double scale;

  const _ScaleOnTapWrapper({required this.child, this.onTap, required this.scale});

  @override
  State<_ScaleOnTapWrapper> createState() => _ScaleOnTapWrapperState();
}

class _ScaleOnTapWrapperState extends State<_ScaleOnTapWrapper> with SingleTickerProviderStateMixin {
  late AnimationController _controller;
  late Animation<double> _scaleAnimation;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 90),
      reverseDuration: const Duration(milliseconds: 140),
    );
    _scaleAnimation = Tween<double>(begin: 1.0, end: widget.scale).animate(
      CurvedAnimation(
        parent: _controller,
        curve: Curves.easeOutCubic,
        reverseCurve: Curves.easeOutBack,
      ),
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTapDown: (_) => widget.onTap != null ? _controller.forward() : null,
      onTapUp: (_) {
        if (widget.onTap != null) {
          _controller.reverse();
          widget.onTap!();
        }
      },
      onTapCancel: () => _controller.reverse(),
      child: ScaleTransition(
        scale: _scaleAnimation,
        child: widget.child,
      ),
    );
  }
}
