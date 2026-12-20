import 'package:flutter/material.dart';
import 'package:simple_live_app/app/app_style.dart';
import 'package:lottie/lottie.dart';

class AppErrorWidget extends StatelessWidget {
  static const double _animationWidth = 260;

  final Function()? onRefresh;
  final String? actionLabel;
  final Function()? onAction;
  final String errorMsg;
  const AppErrorWidget({
    this.errorMsg = "",
    this.onRefresh,
    this.actionLabel,
    this.onAction,
    Key? key,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return Center(
      child: GestureDetector(
        onTap: () {
          onRefresh?.call();
        },
        child: Padding(
          padding: AppStyle.edgeInsetsA12,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              LottieBuilder.asset(
                'assets/lotties/error.json',
                // Keep the asset's 1080 × 900 ratio during sliver intrinsic
                // measurement, which can supply the full viewport width.
                width: _animationWidth,
                height: _animationWidth * 900 / 1080,
                repeat: false,
              ),
              Text(
                "$errorMsg\r\n点击刷新",
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 12, color: Colors.grey),
              ),
              if (actionLabel != null && onAction != null)
                TextButton(
                  onPressed: onAction,
                  child: Text(actionLabel!),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
