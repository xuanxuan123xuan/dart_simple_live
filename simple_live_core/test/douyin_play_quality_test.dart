import 'dart:convert';

import 'package:simple_live_core/simple_live_core.dart';
import 'package:test/test.dart';

const _tiers = [
  {'name': '原画', 'level': 2, 'sdk_key': 'origin'},
  {'name': '超清', 'level': 1, 'sdk_key': 'hd'},
];

LiveRoomDetail _detail(Map<String, dynamic> data) => LiveRoomDetail(
      roomId: 'room',
      title: '',
      cover: '',
      userName: '',
      userAvatar: '',
      online: 0,
      status: true,
      url: '',
      data: data,
    );

Future<List<LivePlayQuality>> _qualities(
    Map<String, String> origin, Map<String, String> hd) {
  return DouyinSite().getPlayQualites(
      detail: _detail({
    'live_core_sdk_data': {
      'pull_data': {
        'options': {'qualities': _tiers},
        'stream_data': jsonEncode({
          'data': {
            'origin': {'main': origin},
            'hd': {'main': hd},
          },
        }),
      },
    },
  }));
}

void main() {
  const hd = 'https://cdn.example/live.flv?unique_id=stream-1_flv_hd';

  test('same stream ID under different signatures keeps the lower label',
      () async {
    final result =
        await _qualities({'flv': '$hd&sign=a'}, {'flv': '$hd&sign=b'});
    expect(result.single.quality, '超清');
    expect(result.single.data, ['$hd&sign=b']);
  });

  test('separate stream IDs sharing a tier suffix keep both labels', () async {
    final result = await _qualities(
        {'flv': hd.replaceFirst('stream-1', 'stream-2')}, {'flv': hd});
    expect(result.map((q) => q.quality), ['原画', '超清']);
  });

  test('distinct HLS streams retain both labels even if FLV is shared',
      () async {
    final result = await _qualities(
        {'flv': hd, 'hls': 'https://cdn.example/top.m3u8'},
        {'flv': hd, 'hls': 'https://cdn.example/hd.m3u8'});
    expect(result.map((q) => q.quality), ['原画', '超清']);
  });

  test('query-selected variants without a stream ID stay distinct', () async {
    const url = 'https://cdn.example/index.m3u8';
    final result =
        await _qualities({'hls': '$url?variant=4'}, {'hls': '$url?variant=2'});
    expect(result.map((q) => q.quality), ['原画', '超清']);
  });

  test('legacy URL maps also collapse identical HLS-only streams', () async {
    const url = 'https://cdn.example/room.m3u8';
    final result = await DouyinSite().getPlayQualites(
        detail: _detail({
      'live_core_sdk_data': {
        'pull_data': {
          'options': {'qualities': _tiers},
        },
      },
      'flv_pull_url': {},
      'hls_pull_url_map': {'origin': url, 'hd': url},
    }));
    expect(result.single.quality, '超清');
    expect(result.single.data, [url]);
  });
}
