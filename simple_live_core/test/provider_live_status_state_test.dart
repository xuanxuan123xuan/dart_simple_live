import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:simple_live_core/simple_live_core.dart';
import 'package:simple_live_core/src/common/http_client.dart';
import 'package:test/test.dart';

class _StatusResponses extends Interceptor {
  Object? status;
  int apiCode = 0;
  Object? reflowStatus;
  bool overrideReflowStatus = false;
  int reflowRequests = 0;
  DioExceptionType? networkError;

  @override
  void onRequest(RequestOptions options, RequestInterceptorHandler handler) {
    final error = networkError;
    if (error != null) {
      handler.reject(DioException(requestOptions: options, type: error));
      return;
    }

    final room = {
      if (status != null) 'status': status,
      'id_str': '7376429659866598196',
      'title': '直播间',
    };
    const user = {
      'nickname': '主播',
      'avatar_thumb': {
        'url_list': ['https://example.com/avatar.png'],
      },
    };
    room['owner'] = {'web_rid': '123456789', ...user};
    final Object response;
    if (options.uri.host == 'm.huya.com') {
      final roomInfo = {if (status != null) 'eLiveStatus': status};
      response = 'window.HNF_GLOBAL_INIT = '
          '${jsonEncode({'roomInfo': roomInfo})}</script>';
    } else if (options.uri.host == 'api.live.bilibili.com') {
      response = {
        'code': apiCode,
        'data': {if (status != null) 'live_status': status},
      };
    } else if (options.uri.path == '/webcast/room/web/enter/') {
      response = {
        'status_code': apiCode,
        'data': {
          'data': [room],
          'user': user,
        },
      };
    } else if (options.uri.path == '/webcast/room/reflow/info/') {
      reflowRequests++;
      if (overrideReflowStatus) {
        room.remove('status');
        if (reflowStatus != null) room['status'] = reflowStatus!;
      }
      response = {
        'status_code': apiCode,
        'data': {'room': room},
      };
    } else {
      response = '';
    }
    handler.resolve(
      Response(requestOptions: options, statusCode: 200, data: response),
    );
  }
}

void main() {
  late _StatusResponses responses;
  setUp(() {
    responses = _StatusResponses();
    HttpClient.instance.dio.interceptors.add(responses);
  });
  tearDown(() => HttpClient.instance.dio.interceptors.remove(responses));

  final providers = <String, (LiveSite Function(), int, List<int>)>{
    'Bilibili': (
      () => BiliBiliSite()..buvid3 = 'test-buvid3',
      1,
      [0, 2],
    ),
    'Huya': (HuyaSite.new, 2, [0, 1]),
    'Douyin': (() => DouyinSite(abogusSigner: (url, _) => url), 2, [4]),
  };
  for (final entry in providers.entries) {
    final (createSite, live, offline) = entry.value;

    test('${entry.key} distinguishes live, offline and unknown', () async {
      final site = createSite();
      Future<LiveStatusState> check() =>
          site.getLiveStatusState(roomId: '123456789');

      responses.status = '$live';
      expect(await check(), LiveStatusState.live);
      for (final status in offline) {
        responses.status = status;
        expect(await check(), LiveStatusState.offline);
      }
      for (final status in [null, 99, 'invalid']) {
        responses.status = status;
        expect(await check(), LiveStatusState.unknown);
      }
      responses.networkError = DioExceptionType.connectionTimeout;
      expect(await check(), LiveStatusState.unknown);
    });

    test('${entry.key} propagates request cancellation', () async {
      responses.networkError = DioExceptionType.cancel;
      await expectLater(
        createSite().getLiveStatusState(roomId: '123456789'),
        throwsA(isA<CoreCancelledError>()),
      );
    });
  }

  test('Bilibili and Douyin ignore statuses in failed API responses', () async {
    responses.status = 0;
    responses.apiCode = -1;
    expect(
      await providers['Bilibili']!.$1().getLiveStatusState(roomId: '123456789'),
      LiveStatusState.unknown,
    );
    responses.status = 4;
    responses.apiCode = 444;
    expect(
      await providers['Douyin']!.$1().getLiveStatusState(roomId: '123456789'),
      LiveStatusState.unknown,
    );
  });

  test('Douyin tries the alternate endpoint when status is unknown', () async {
    responses.status = 99;
    responses.overrideReflowStatus = true;
    responses.reflowStatus = 2;
    final site = providers['Douyin']!.$1();
    expect(await site.getLiveStatusState(roomId: '123456789'),
        LiveStatusState.live);
    expect(responses.reflowRequests, greaterThan(0));
  });

  test('Douyin treats fractional and unknown statuses as unknown', () async {
    final site = providers['Douyin']!.$1();
    for (final status in [2.5, 0, 99]) {
      responses.status = status;
      expect(await site.getLiveStatusState(roomId: '123456789'),
          LiveStatusState.unknown);
    }
  });

  test('Douyin reflow resolves a stale room ID through its fixed room ID',
      () async {
    final site = providers['Douyin']!.$1();
    responses.status = 4;
    expect(
      await site.getLiveStatusState(roomId: '7376429659866598196'),
      LiveStatusState.offline,
    );
    responses.status = 2.5;
    expect(
      await site.getLiveStatusState(roomId: '7376429659866598196'),
      LiveStatusState.unknown,
    );
  });
}
