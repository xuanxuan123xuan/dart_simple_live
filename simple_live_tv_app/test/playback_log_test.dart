import 'package:flutter_test/flutter_test.dart';
import 'package:simple_live_tv_app/app/log.dart';

void main() {
  test('native playback logs retain counts but omit signed URLs and headers',
      () {
    const raw = 'retry 1/3 HTTPS://cdn.example/stream.m3u8?auth=fixture\r\n'
        'Cookie: session=fixture; other=fixture\n'
        'Authorization: Bearer fixture\n'
        'http://cdn.example/stream.flv?key=fixture\nline=2';
    final safe = Log.redact(raw);
    expect(safe, contains('retry 1/3'));
    expect(safe, contains('line=2'));
    expect(safe, isNot(contains('fixture')));
    expect(safe, isNot(contains('cdn.example')));
  });
}
