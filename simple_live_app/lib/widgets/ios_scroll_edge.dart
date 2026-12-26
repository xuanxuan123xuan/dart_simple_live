import 'package:flutter/material.dart';
import 'package:simple_live_app/modules/indexed/ios_native_tabs.dart';

/// For Scaffold bodies that extend behind UIKit bars. Scaffold supplies the
/// actual laid-out bar height (including the status area) as the top padding.
class IosScrollEdge extends StatelessWidget {
  const IosScrollEdge({required this.child, super.key});

  final Widget child;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<String?>(
        valueListenable: IosNativeTabs.session,
        child: child,
        builder: (context, session, content) => Stack(
          fit: StackFit.expand,
          children: [
            content!,
            if (session != null)
              const Positioned(
                top: 0,
                left: 0,
                right: 0,
                child: IgnorePointer(child: IosTopFade()),
              ),
          ],
        ),
      );
}

class IosTopFade extends StatelessWidget {
  const IosTopFade({super.key});

  @override
  Widget build(BuildContext context) {
    final height = MediaQuery.paddingOf(context).top;
    final surface = Theme.of(context).scaffoldBackgroundColor.withAlpha(255);
    // Opaque under the entire title, including in Reduce Transparency mode.
    // Only the lower edge fades, without sampling or blurring the list.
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
