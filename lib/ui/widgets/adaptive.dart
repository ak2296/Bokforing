import 'package:flutter/material.dart';

import '../theme.dart';

/// A tablet: 600 dp or more on the shortest side. A phone is never one, also turned
/// sideways, so the phone layout stays exactly as it is.
bool isTablet(BuildContext context) => MediaQuery.sizeOf(context).shortestSide >= 600;

/// A page's list. On a phone it is the one list it always was: [left] then [right].
/// On a tablet with room (900 dp wide or more) the two parts stand side by side and
/// scroll on their own; with less room, or with nothing in [right], one centred column.
class AdaptiveList extends StatelessWidget {
  final List<Widget> left;
  final List<Widget> right;
  final double leftWidth;
  final EdgeInsets phonePadding;
  const AdaptiveList(
      {super.key,
      required this.left,
      this.right = const [],
      this.leftWidth = 440,
      this.phonePadding = const EdgeInsets.fromLTRB(16, 4, 16, 112)});

  static const _tabletPadding = EdgeInsets.fromLTRB(24, 8, 24, 24);

  @override
  Widget build(BuildContext context) {
    if (!isTablet(context)) return ListView(padding: phonePadding, children: [...left, ...right]);
    return LayoutBuilder(builder: (context, box) {
      if (right.isEmpty || box.maxWidth < 900) {
        return Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 760),
            child: ListView(padding: _tabletPadding, children: [...left, ...right]),
          ),
        );
      }
      return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        SizedBox(width: leftWidth + 48, child: ListView(padding: _tabletPadding.copyWith(right: 12), children: left)),
        Expanded(child: ListView(padding: _tabletPadding.copyWith(left: 12), children: right)),
      ]);
    });
  }
}

/// Keeps a page that is not a list (Rapporter) to a readable width on a tablet.
class TabletWidth extends StatelessWidget {
  final double maxWidth;
  final Widget child;
  const TabletWidth({super.key, required this.child, this.maxWidth = 960});

  @override
  Widget build(BuildContext context) => isTablet(context)
      ? Align(alignment: Alignment.topCenter, child: ConstrainedBox(constraints: BoxConstraints(maxWidth: maxWidth), child: child))
      : child;
}

/// Pages opened on top of the shell (settings, review, details) are centred at a
/// readable width on a tablet. The shell itself and every phone are left alone.
class TabletPageTransitions extends PageTransitionsBuilder {
  const TabletPageTransitions();

  static const _base = PredictiveBackPageTransitionsBuilder(); // the Android default

  @override
  Widget buildTransitions<T>(PageRoute<T> route, BuildContext context, Animation<double> animation,
      Animation<double> secondaryAnimation, Widget child) {
    if (route.isFirst || !isTablet(context)) {
      return _base.buildTransitions<T>(route, context, animation, secondaryAnimation, child);
    }
    return _base.buildTransitions<T>(
      route,
      context,
      animation,
      secondaryAnimation,
      ColoredBox(
        color: AppTheme.background,
        child: Align(alignment: Alignment.topCenter, child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 840), child: child)),
      ),
    );
  }
}
