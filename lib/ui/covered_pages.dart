import 'package:material_ui/material_ui.dart';

/// Marks the pages of a nested navigator, such as the one of the tabs, as covered while a route of an outer navigator, such as the player, lies over them.
///
/// A page counts as current within its own navigator even while the player covers it. From Android 16 the predictive back gesture goes to every page that counts as current, so the page under the player would close instead of the player. A covered page refuses to pop: the gesture then reaches the router, which closes the player. The scope rebuilds only when the player opens or closes.
class CoveredScope extends StatelessWidget {
  const CoveredScope({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => _Covered(
    covered: !(ModalRoute.isCurrentOf(context) ?? true),
    child: child,
  );
}

class _Covered extends InheritedWidget {
  const _Covered({required this.covered, required super.child});

  final bool covered;

  @override
  bool updateShouldNotify(_Covered oldWidget) => covered != oldWidget.covered;
}

/// The page transitions of [theme], each around a page that refuses to pop while a [CoveredScope] above it is covered.
PageTransitionsTheme coveredPageTransitions(PageTransitionsTheme theme) =>
    PageTransitionsTheme(
      builders: {
        for (final MapEntry(:key, :value) in theme.builders.entries)
          key: _CoveredPageTransitionsBuilder(value),
      },
    );

class _CoveredPageTransitionsBuilder extends PageTransitionsBuilder {
  const _CoveredPageTransitionsBuilder(this.inner);

  final PageTransitionsBuilder inner;

  @override
  Duration get transitionDuration => inner.transitionDuration;

  @override
  Duration get reverseTransitionDuration => inner.reverseTransitionDuration;

  @override
  DelegatedTransitionBuilder? get delegatedTransition =>
      inner.delegatedTransition;

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) => inner.buildTransitions(
    route,
    context,
    animation,
    secondaryAnimation,
    _RefuseWhenCovered(child: child),
  );
}

class _RefuseWhenCovered extends StatelessWidget {
  const _RefuseWhenCovered({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => PopScope(
    canPop:
        !(context.dependOnInheritedWidgetOfExactType<_Covered>()?.covered ??
            false),
    child: child,
  );
}
