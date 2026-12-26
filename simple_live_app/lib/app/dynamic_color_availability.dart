import 'package:flutter/widgets.dart';

/// Shares the result of the app's DynamicColorBuilder with settings routes.
class DynamicColorAvailability extends InheritedWidget {
  const DynamicColorAvailability({
    super.key,
    required this.available,
    required super.child,
  });

  final bool available;

  static bool of(BuildContext context) =>
      context
          .dependOnInheritedWidgetOfExactType<DynamicColorAvailability>()
          ?.available ??
      false;

  @override
  bool updateShouldNotify(DynamicColorAvailability oldWidget) =>
      available != oldWidget.available;
}
