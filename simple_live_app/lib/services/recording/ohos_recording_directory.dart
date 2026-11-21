import 'dart:io';

import 'package:path_provider/path_provider.dart';

Future<Directory> getOhosRecordingDirectory() async {
  final support = await getApplicationSupportDirectory();
  return Directory.fromUri(support.uri.resolve('live_recordings/'));
}
