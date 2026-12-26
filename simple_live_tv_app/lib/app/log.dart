import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:logger/logger.dart';

class Log {
  // mpv may echo the entire signed media URL in a progress or error message,
  // including after the user has switched away from the original room.
  static final _mediaUrl = RegExp(r'https?://[^\s]+', caseSensitive: false);
  static final _sessionHeader = RegExp(
    r'\b(?:set-cookie|cookie|authorization)\s*[:=][^\r\n]*',
    caseSensitive: false,
  );

  static String redact(String message) => message
      .replaceAll(_sessionHeader, '<redacted header>')
      .replaceAll(_mediaUrl, '<redacted URL>');

  static RxList<DebugLogModel> debugLogs = <DebugLogModel>[].obs;

  static Logger logger = Logger(
    printer: PrettyPrinter(
      methodCount: 0,
      errorMethodCount: 8,
      lineLength: 120,
      colors: true,
      printEmojis: true,
      dateTimeFormat: DateTimeFormat.none,
    ),
  );

  static void d(String message) {
    logger.d("${DateTime.now().toString()}\n${redact(message)}");
  }

  static void i(String message) {
    logger.i("${DateTime.now().toString()}\n${redact(message)}");
  }

  static void e(String message, StackTrace stackTrace) {
    logger.e("${DateTime.now().toString()}\n${redact(message)}",
        stackTrace: stackTrace);
  }

  static void w(String message) {
    logger.w("${DateTime.now().toString()}\n${redact(message)}");
  }

  static void logPrint(dynamic obj) {
    //logger.e(obj.toString(), obj, obj?.stackTrace);
    if (kDebugMode) {
      debugPrint(redact(obj.toString()));
    }
  }
}

class DebugLogModel {
  final String content;
  final DateTime datetime;
  final Color? color;
  DebugLogModel(this.datetime, this.content, {this.color});
}
