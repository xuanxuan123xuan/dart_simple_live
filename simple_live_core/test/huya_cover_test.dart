import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:simple_live_core/simple_live_core.dart';
import 'package:simple_live_core/src/common/http_client.dart';
import 'package:test/test.dart';

void main() {
  const query = 'sign=a+b%2fc%3D&k=1&k=2';
  const resize = '?x-oss-process=style/w338_h190&';
  const covers = <String?, String>{
    'http://live-cover.msstatic.com/cover.jpg?$query':
        'https://live-cover.msstatic.com/cover.jpg?$query',
    'HTTP://tx-live-cover.msstatic.com/cover.jpg?$query':
        'https://tx-live-cover.msstatic.com/cover.jpg?$query',
    '//hs-live-cover.msstatic.com/cover.jpg?$query':
        'https://hs-live-cover.msstatic.com/cover.jpg?$query',
    'http://anchorpost.msstatic.com/cover.jpg':
        'https://anchorpost.msstatic.com/cover.jpg$resize',
    'http://live-cover.msstatic.com/cover.jpg#preview':
        'https://live-cover.msstatic.com/cover.jpg$resize#preview',
    'https://tx-live-cover.msstatic.com/cover.jpg?$query':
        'https://tx-live-cover.msstatic.com/cover.jpg?$query',
    'http://live-cover.msstatic.com.example.org/cover.jpg?$query':
        'http://live-cover.msstatic.com.example.org/cover.jpg?$query',
    'http://other.example.org/cover.jpg?$query':
        'http://other.example.org/cover.jpg?$query',
    null: '',
    '': '',
    '   ': '',
    'null': '',
  };

  final category = LiveSubCategory(id: '2168', name: '颜值', parentId: '8');
  final site = HuyaSite();
  final sources = <String, Future<List<LiveRoomItem>> Function()>{
    'recommendation': () async => (await site.getRecommendRooms()).items,
    'category': () async => (await site.getCategoryRooms(category)).items,
    'room search': () async => (await site.searchRooms('keyword')).items,
  };

  for (final entry in sources.entries) {
    test('normalizes Huya covers returned by ${entry.key}', () async {
      final interceptor = InterceptorsWrapper(
        onRequest: (options, handler) {
          final isSearch = options.uri.host == 'search.cdn.huya.com';
          if (options.uri.path == '/cache.php' || isSearch) {
            final items = [
              for (final (index, cover) in covers.keys.indexed)
                isSearch
                    ? {'room_id': index + 1, 'game_screenshot': cover}
                    : {'profileRoom': index + 1, 'screenshot': cover},
              isSearch
                  ? {'room_id': covers.length + 1}
                  : {'profileRoom': covers.length + 1},
            ];
            handler.resolve(Response(
              requestOptions: options,
              data: isSearch
                  ? {
                      'response': {
                        '3': {'numFound': items.length, 'docs': items},
                      },
                    }
                  : jsonEncode({
                      'data': {'page': 1, 'totalPage': 1, 'datas': items},
                    }),
            ));
            return;
          }
          handler.reject(DioException(
            requestOptions: options,
            error: 'Unexpected Huya endpoint in cover test',
          ));
        },
      );
      final interceptors = HttpClient.instance.dio.interceptors;
      interceptors.add(interceptor);
      addTearDown(() => interceptors.remove(interceptor));

      final items = await entry.value();
      expect(items.map((item) => item.cover), [...covers.values, '']);
    });
  }
}
