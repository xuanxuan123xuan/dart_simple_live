import 'package:simple_live_core/simple_live_core.dart';
import 'package:test/test.dart';

void main() {
  test('room online excludes category totals and prefers stream count', () {
    expect(
      KuaishouSite.resolveRoomOnline({
        'gameInfo': {'watchingCount': '1万+'},
      }),
      -1,
    );
    expect(
      KuaishouSite.resolveRoomOnline({
        'watchingCount': 20,
        'liveStream': {'watchingCount': '1.2万+'},
      }),
      12000,
    );
    expect(KuaishouSite.resolveRoomOnline({'watchingCount': '123'}), 123);
  });
}
