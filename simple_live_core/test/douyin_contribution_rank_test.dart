import 'package:dio/dio.dart';
import 'package:simple_live_core/simple_live_core.dart';
import 'package:simple_live_core/src/common/http_client.dart';
import 'package:test/test.dart';

Future<List<LiveContributionRankItem>> _loadRanks(
  List<Map<String, dynamic>> scores,
) {
  final interceptor = InterceptorsWrapper(onRequest: (options, handler) {
    final data = switch (options.uri.path) {
      '/webcast/room/web/enter/' => {
          'data': [
            {
              'id_str': '123',
              'owner': {'id_str': '456', 'sec_uid': 'anchor'},
            },
          ],
        },
      '/webcast/ranklist/audience/' => {
          'ranks': [
            for (final score in scores)
              {
                'user': {'nickname': '观众'},
                ...score,
              },
          ],
        },
      _ => throw StateError('Unexpected path: ${options.uri.path}'),
    };
    handler.resolve(Response<dynamic>(
      requestOptions: options,
      statusCode: 200,
      data: {'status_code': 0, 'data': data},
    ));
  });
  final interceptors = HttpClient.instance.dio.interceptors;
  interceptors.add(interceptor);
  addTearDown(() => interceptors.remove(interceptor));
  return DouyinSite(abogusSigner: (url, _) => url).getContributionRank(
    roomId: '123',
    detail: LiveRoomDetail(
      roomId: '123',
      title: '',
      cover: '',
      userName: '',
      userAvatar: '',
      online: 0,
      status: true,
      url: '',
    ),
  );
}

void main() {
  test('zero placeholders do not mask exact, raw or formatted scores',
      () async {
    final ranks = await _loadRanks([
      {'exactly_score': ' 12345 ', 'score': 12000, 'score_description': '1.2万'},
      {'exactly_score': 0, 'score': 11000, 'score_description': '0'},
      {'exactly_score': '0', 'score': 0, 'score_description': '1万'},
      {'score': 0},
      {'delta': 20, 'gap_description': '距上一名20'},
    ]);
    expect(ranks.map((r) => r.scoreText), ['12345', '11000', '1万', '0', '']);
    expect(
        ranks.map((r) => r.scoreDetail), ['1.2万', null, null, null, '距上一名20']);
  });

  test('guest response keeps rank order without inventing scores', () async {
    final ranks = await _loadRanks([
      {'score': 0, 'score_description': '', 'exactly_score': '', 'delta': 0},
      {'score': '0', 'score_description': '0.0', 'exactly_score': '0'},
      {},
    ]);
    expect(ranks.map((r) => r.rank), [1, 2, 3]);
    expect(ranks.map((r) => r.scoreText), everyElement(isEmpty));
    expect(ranks.map((r) => r.scoreDetail), everyElement(isNull));
  });
}
