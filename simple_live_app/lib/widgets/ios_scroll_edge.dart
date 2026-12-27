import 'package:flutter/material.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart'
    show ProgressiveBlur;
import 'package:simple_live_app/modules/indexed/ios_native_tabs.dart';

enum _Edge { search, title, sites }

/// For Scaffold bodies that extend behind UIKit bars. Scaffold supplies the
/// actual laid-out bar height (including the status area) as the top padding.
class IosScrollEdge extends StatelessWidget {
  const IosScrollEdge({required this.child, super.key})
      : _style = _Edge.search,
        _statusBarHeight = 0;

  const IosScrollEdge.title({required this.child, super.key})
      : _style = _Edge.title,
        _statusBarHeight = 0;

  // Scaffold removes the original top inset from its body MediaQuery.
  const IosScrollEdge.sites({
    required double statusBarHeight,
    required this.child,
    super.key,
  })  : _style = _Edge.sites,
        _statusBarHeight = statusBarHeight;

  final Widget child;
  final _Edge _style;
  final double _statusBarHeight;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Listenable.merge([
          IosNativeTabs.session,
          IosNativeTabs.reduceTransparency,
        ]),
        child: child,
        builder: (context, content) => Stack(
          fit: StackFit.expand,
          children: [
            content!,
            if (IosNativeTabs.session.value != null)
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                child: IgnorePointer(child: _edge(context)),
              ),
          ],
        ),
      );

  Widget _edge(BuildContext context) {
    if (_style == _Edge.search ||
        IosNativeTabs.reduceTransparency.value ||
        MediaQuery.highContrastOf(context)) {
      return const IosTopFade();
    }
    // A plain title needs separation from the scrolling text. The site
    // selector supplies its own glass, so stop at the system inset there.
    final title = _style == _Edge.title;
    final height =
        title ? MediaQuery.paddingOf(context).top + 10 : _statusBarHeight;
    if (height <= 0) return const SizedBox.shrink();
    final surface = Theme.of(context).scaffoldBackgroundColor;
    return SizedBox(
      height: height,
      child: ClipRect(
        child: Stack(
          fit: StackFit.expand,
          children: [
            const ProgressiveBlur(maxSigma: 8),
            DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    surface.withAlpha(200),
                    surface.withAlpha(title ? 140 : 100),
                    surface.withAlpha(0),
                  ],
                  stops: const [0, .64, 1],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class IosTopFade extends StatelessWidget {
  const IosTopFade({super.key});

  @override
  Widget build(BuildContext context) {
    final height = MediaQuery.paddingOf(context).top;
    final surface = Theme.of(context).scaffoldBackgroundColor.withAlpha(255);
    // Keep search fields and accessibility modes free of background detail.
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ColoredBox(color: surface, child: SizedBox(height: height)),
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [surface, surface.withAlpha(148), surface.withAlpha(0)],
              stops: const [0, .32, 1],
            ),
          ),
          child: const SizedBox(height: 26),
        ),
      ],
    );
  }
}
