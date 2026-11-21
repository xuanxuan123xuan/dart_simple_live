import 'package:dio/dio.dart';
import 'package:simple_live_core/simple_live_core.dart';
import 'package:simple_live_core/src/common/http_client.dart';
import 'package:test/test.dart';

void main() {
  for (final searchRooms in [true, false]) {
    final responseKey = searchRooms ? '3' : '1';
    final type = searchRooms ? 'rooms' : 'anchors';
    test('Huya $type use raw totals to paginate deduplicated results', () async {
      final requests = <RequestOptions>[];
      final interceptor = InterceptorsWrapper(
        onRequest: (options, handler) {
          requests.add(options);
          handler.resolve(Response(
            requestOptions: options,
            data: {
              'response': {
                responseKey: {
                  'numFound': '200',
                  'docs': [
                    {'room_id': 101, 'game_nick': 'first'},
                    {'room_id': ' 101 ', 'game_nick': 'duplicate'},
                    {'room_id': 102, 'game_nick': 'second'},
                  ],
                },
              },
            },
          ));
        },
      );
      final interceptors = HttpClient.instance.dio.interceptors;
      interceptors.add(interceptor);
      addTearDown(() => interceptors.remove(interceptor));

      final site = HuyaSite();
      for (final page in [1, 2]) {
        final expected =
            page == 1 ? SearchContinuation.more : SearchContinuation.done;
        if (searchRooms) {
          final result = await site.searchRooms('keyword', page: page);
          expect(result.items.map((item) => item.roomId), ['101', '102']);
          expect(result.items.first.userName, 'first');
          expect(result.metadata.continuation, expected);
          expect(result.hasMore, page == 1);
        } else {
          final result = await site.searchAnchors('keyword', page: page);
          expect(result.items.map((item) => item.roomId), ['101', '102']);
          expect(result.items.first.userName, 'first');
          expect(result.metadata.continuation, expected);
          expect(result.hasMore, page == 1);
        }
      }

      expect(requests.map((request) => request.uri.host),
          everyElement('search.cdn.huya.com'));
      expect(requests.map((request) => request.queryParameters['v']),
          everyElement(searchRooms ? 4 : 1));
      expect(
          requests.map((request) => request.queryParameters['rows']), [100, 100]);
      expect(requests.map((request) => request.queryParameters['start']), [0, 100]);
    });
  }
}
