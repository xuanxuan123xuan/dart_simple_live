import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart' hide Response;
import 'package:hive/hive.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:simple_live_app/app/controller/app_settings_controller.dart';
import 'package:simple_live_app/app/log.dart';
import 'package:simple_live_app/app/utils.dart';
import 'package:simple_live_app/models/sync_account_type.dart';
import 'package:simple_live_app/models/sync_client_info_model.dart';
import 'package:simple_live_app/modules/sync/remote_sync/room/remote_sync_room_controller.dart';
import 'package:simple_live_app/modules/sync/remote_sync/webdav/remote_sync_webdav_controller.dart';
import 'package:simple_live_app/requests/http_client.dart' as app_http;
import 'package:simple_live_app/requests/sync_client_request.dart';
import 'package:simple_live_app/services/bilibili_account_service.dart';
import 'package:simple_live_app/services/douyin_account_service.dart';
import 'package:simple_live_app/services/huya_account_service.dart';
import 'package:simple_live_app/services/douyu_account_service.dart';
import 'package:simple_live_app/services/kuaishou_account_service.dart';
import 'package:simple_live_app/services/local_storage_service.dart';
import 'package:simple_live_app/services/profile_backup_service.dart';
import 'package:simple_live_app/services/signalr_service.dart';
import 'package:simple_live_app/services/sync_service.dart';
import 'package:simple_live_app/services/xiaohongshu_account_service.dart';

const _profileName = 'SimpleLive_Profile_v4.json';
const _localBili = 'SESSDATA=mock-local-bili';
const _localDouyin = 'ttwid=mock-local-douyin';
const _localDouyu = 'acf_auth=mock-local-douyu; acf_uid=1000';
const _localXhs = 'web_session=mock-local-xhs';
const _primary = 'uid=100001; passToken=mock-local-primary';
const _secondary = 'uid=100002; passToken=mock-local-secondary';

Map<String, Object> _accountMessage(
  Object? credentials, {
  String event = 'biliAccountReceived',
  Object? type,
}) =>
    {
      'type': event,
      'payload': {
        'overlay': true,
        'content': jsonEncode(credentials),
        if (type != null) 'accountType': type,
      },
    };

ArchiveFile _jsonFile(String name, Object value) =>
    ArchiveFile.string(name, jsonEncode(value));

Map _readArchiveJson(Archive archive, String name) =>
    jsonDecode(utf8.decode(archive.firstWhere((f) => f.name == name).content))
        as Map;

Set<Object?> _accountIds(Map payload) {
  final accounts = payload['accounts'] as Map?;
  final items = accounts?['items'] as List? ?? const [];
  return items.map((item) => item['siteId']).toSet();
}

SyncClinet _client(int port) => SyncClinet(
      id: 'test',
      name: 'test',
      address: '127.0.0.1',
      port: port,
      type: 'ohos',
    );

class _TestRoomController extends RemoteSyncRoomController {
  _TestRoomController() : super('123456');
  bool accept = true;
  @override
  Future<bool> confirmAccountTransfer(String message,
          {required String title}) async =>
      accept;
}

class _LoopbackSyncService extends SyncService {
  bool accept = true;
  @override
  Future<bool> confirmAccountImport(String message) async => accept;

  @override
  Future<String> getDeviceName() async => 'Mock HarmonyOS';

  @override
  Future<String> getLocalIP() async => '127.0.0.1';
}

RemoteSyncWebDAVController _webdav() => RemoteSyncWebDAVController()
  ..isSyncFollows.value = false
  ..isSyncHistories.value = false
  ..isSyncBlockWord.value = false;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final originalOverrides = HttpOverrides.current;
  setUpAll(() => HttpOverrides.global = null);
  tearDownAll(() => HttpOverrides.global = originalOverrides);

  test('LAN capability absence, explicit empty, and unknown types differ', () {
    final info = {
      'type': 'ohos',
      'name': 'receiver',
      'address': '127.0.0.1',
      'port': 23234,
      'version': 'mock',
    };
    SyncClientInfoModel parse(Map<String, dynamic> json) =>
        SyncClientInfoModel.fromJson(json);
    expect(parse(info).accountSiteIdsForProfile, SyncAccountType.legacy);
    expect(parse(info).toJson().containsKey('supportedAccountTypes'), isFalse);
    for (final raw in [
      [],
      ['future-provider'],
      'bad-declaration',
      null
    ]) {
      expect(
        parse({...info, 'supportedAccountTypes': raw}).accountSiteIdsForProfile,
        isEmpty,
      );
    }
    expect(
      parse({
        ...info,
        'supportedAccountTypes': [' DOuYu ', 'douyu', 'future-provider', 1],
      }).accountSiteIdsForProfile,
      {SyncAccountType.douyu},
    );
  });

  test('room dispatch decodes legacy, dedicated and relayed events', () {
    String? type(Map<String, Object> message) =>
        RoomSyncPayload.fromAccountMessage(message)?.accountType;
    expect(type(_accountMessage({'cookie': _localBili})),
        SyncAccountType.bilibili);
    expect(
      type(
          _accountMessage({'accountType': ' Douyin ', 'cookie': _localDouyin})),
      SyncAccountType.douyin,
    );
    expect(
      type(_accountMessage({}, event: 'kuaishouAccountReceived')),
      SyncAccountType.kuaishou,
    );
    expect(
      type(_accountMessage({}, event: 'douyuAccountReceived')),
      SyncAccountType.douyu,
    );
    expect(
      type(_accountMessage(
        SyncAccountType.credentialsEnvelope(
            SyncAccountType.xiaohongshu, _localXhs),
      )),
      SyncAccountType.xiaohongshu,
    );
    for (final message in [
      _accountMessage({'cookie': _localBili}, type: 'future-provider'),
      _accountMessage({'accountType': 'future-provider', 'cookie': _localBili}),
      _accountMessage({'accountType': 'douyin'}, type: 'bilibili'),
      _accountMessage({'accountType': 'douyu'}, event: 'douyinAccountReceived'),
      _accountMessage([]),
      _accountMessage({}, type: 123),
      {
        'type': 'biliAccountReceived',
        'payload': {'content': '{'}
      },
    ]) {
      expect(RoomSyncPayload.fromAccountMessage(message), isNull);
    }
  });

  group('account sync with mock credentials', () {
    late Directory directory;
    late ProfileBackupService backup;
    late LocalStorageService storage;
    late BiliBiliAccountService bili;
    late DouyinAccountService douyin;
    late DouyuAccountService douyu;
    late XiaohongshuAccountService xhs;
    late KuaishouAccountService kuaishou;
    late Interceptor mockBili;

    setUp(() async {
      directory = await Directory.systemTemp.createTemp('ohos_account_sync_');
      Hive.init(directory.path);
      storage = Get.put(LocalStorageService());
      await storage.init();
      Get.put(AppSettingsController());
      Utils.packageInfo = PackageInfo(
        appName: 'Simple Live',
        packageName: 'com.simplelive.app',
        version: '1.0.0',
        buildNumber: '1',
      );
      backup = Get.put(ProfileBackupService());
      bili = Get.put(BiliBiliAccountService());
      douyin = Get.put(DouyinAccountService());
      Get.put(HuyaAccountService()).setCookie('yyuid=mock-huya');
      douyu = Get.put(DouyuAccountService());
      xhs = Get.put(XiaohongshuAccountService());
      kuaishou = Get.put(KuaishouAccountService());
      bili.setCookie(_localBili);
      douyin.setCookie(_localDouyin);
      await douyu.setCookie(_localDouyu);
      await xhs.setCookie(_localXhs);
      kuaishou.setCookieForSlot(KuaishouAccountSlot.primary, _primary);
      kuaishou.setCookieForSlot(KuaishouAccountSlot.secondary, _secondary);
      mockBili = InterceptorsWrapper(
        onRequest: (request, handler) {
          if (request.uri.host != 'api.bilibili.com') {
            handler.next(request);
            return;
          }
          final accepted = {
            _localBili,
            'SESSDATA=mock-accepted',
            'SESSDATA=mock-profile',
          }.contains(request.headers['Cookie']);
          handler.resolve(Response(
            requestOptions: request,
            statusCode: 200,
            data: accepted
                ? {
                    'code': 0,
                    'data': {'mid': 21, 'uname': 'mock'}
                  }
                : {'code': -101, 'message': 'SESSDATA=mock-rejected'},
          ));
        },
      );
      app_http.HttpClient.instance.dio.interceptors.add(mockBili);
    });

    tearDown(() async {
      app_http.HttpClient.instance.dio.interceptors.remove(mockBili);
      await Future<void>.delayed(Duration.zero);
      Get.reset();
      await Hive.close();
      await directory.delete(recursive: true);
    });

    testWidgets(
        'room sends all six through legacy relay and imports nested accounts',
        (tester) async {
      await _pumpDialogs(tester);
      await tester.runAsync(() async {
        final controller = _TestRoomController();
        addTearDown(() async {
          await controller.signalR.disconnect();
          controller.onClose();
        });
        final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        addTearDown(() => server.close(force: true));
        final peer = Completer<WebSocket>();
        final sent = <Map<String, dynamic>>[];
        server.listen((request) async {
          final socket = await WebSocketTransformer.upgrade(request);
          peer.complete(socket);
          socket.listen((event) {
            final message = jsonDecode(event) as Map<String, dynamic>;
            sent.add(message);
            socket.add(
                jsonEncode({'type': 'ack', 'requestId': message['requestId']}));
          });
        });
        await SignalRService.setConfiguredUrl(
            'ws://127.0.0.1:${server.port}/sync');
        await SignalRService.setConfiguredProxyUrl(
            SignalRService.kDirectProxyValue);
        controller.listenSignalR();
        await controller.signalR.connect();
        controller.roomUsers.add(RoomUser(
          connectionId: 'older-peer',
          shortId: 'peer',
          platform: 'ohos',
          app: 'Simple Live',
          version: 'old',
          isSelf: false,
        ));
        controller.accept = false;
        await controller.syncAllAccounts();
        expect(sent, isEmpty);
        controller.accept = true;
        await controller.syncAllAccounts();
        expect(sent.length, 6);
        expect(
            sent.every((event) => event['type'] == 'sendBiliAccount'), isTrue);
        final envelopes = {
          for (final event in sent)
            event['payload']['accountType'] ?? SyncAccountType.bilibili:
                jsonDecode(event['payload']['content']) as Map,
        };
        expect(envelopes.keys.toSet(), SyncAccountType.values);
        for (final provider in [
          SyncAccountType.huya,
          SyncAccountType.douyu,
          SyncAccountType.xiaohongshu
        ]) {
          expect(envelopes[provider]!.containsKey('cookie'), isFalse);
          expect(
              SyncAccountType.readCookie(envelopes[provider]!['credentials']) !=
                  null,
              isTrue);
        }
        expect(envelopes[SyncAccountType.kuaishou]!['slots'] is Map, isTrue);
        expect(
            SyncAccountType.readCookie(envelopes[SyncAccountType.bilibili]) !=
                null,
            isTrue);

        final socket = await peer.future;
        addTearDown(socket.close);
        final changes = storage.settingsBox
            .watch(key: LocalStorageService.kXiaohongshuCookie)
            .first
            .timeout(const Duration(seconds: 3));
        socket.add(jsonEncode(_accountMessage({
          'accountType': 'future-provider',
          'cookie': 'SESSDATA=mock-future',
        })));
        socket.add(jsonEncode(_accountMessage(
          SyncAccountType.credentialsEnvelope(
            SyncAccountType.xiaohongshu,
            'web_session=mock-room-xhs',
          ),
        )));
        socket.add(jsonEncode(_accountMessage(
          SyncAccountType.credentialsEnvelope(
            SyncAccountType.douyu,
            'acf_auth=mock-room-douyu; acf_uid=2000',
          ),
          event: 'douyuAccountReceived',
        )));
        await changes;
        await _waitUntil(() => xhs.cookie == 'web_session=mock-room-xhs');
        expect(bili.cookie == _localBili, isTrue);

        for (final incoming in [
          _accountMessage({
            'credentials': {'cookie': 'acf_auth=mock-other; acf_uid=3000'},
          }, event: 'douyuAccountReceived'),
          _accountMessage({
            'credentials': {'cookie': 'web_session=mock-wrong'},
          }, type: 'xiaohongshu'),
          _accountMessage({
            'accountType': 'xiaohongshu',
            'credentials': {'cookie': '  '},
          }),
          _accountMessage({'cookie': '  '}),
          _accountMessage({'cookie': 'SESSDATA=mock-rejected'}),
          _accountMessage({'cookie': 12}, event: 'douyinAccountReceived'),
          _accountMessage({'slots': {}}, event: 'kuaishouAccountReceived'),
          _accountMessage(
            {'accountType': 'douyu', 'cookie': 'acf_auth=mock-wrong-envelope'},
          ),
        ]) {
          await controller
              .onReceiveAccount(RoomSyncPayload.fromAccountMessage(incoming)!);
        }
        expect(bili.cookie == _localBili, isTrue);
        expect(douyin.cookie == _localDouyin, isTrue);
        expect(xhs.cookie == 'web_session=mock-room-xhs', isTrue);
        await _waitUntil(
          () => douyu.cookie == 'acf_auth=mock-room-douyu; acf_uid=2000',
        );
        expect(kuaishou.primary.cookie == _primary, isTrue);

        await controller.onReceiveAccount(RoomSyncPayload.fromAccountMessage(
          _accountMessage({'cookie': 'SESSDATA=mock-accepted'}),
        )!);
        expect(bili.uid, 21);
      });
      await tester.pumpAndSettle(const Duration(seconds: 1));
    });

    testWidgets(
        'LAN new and legacy info drive actual profile export and import',
        (tester) async {
      await _pumpDialogs(tester);
      await tester.runAsync(() async {
        final receiver = _LoopbackSyncService()..initServer();
        await _waitUntil(() => receiver.httpRunning.value);
        addTearDown(receiver.onClose);
        final request = SyncClientRequest();
        final client = _client(receiver.server!.port);
        receiver.accept = false;
        await expectLater(
            request.syncHuyaAccount(client, 'yyuid=denied'), throwsA(anything));
        expect(HuyaAccountService.instance.cookie, 'yyuid=mock-huya');
        receiver.accept = true;
        expect(await request.syncHuyaAccount(client, 'yyuid=accepted'), isTrue);
        expect(HuyaAccountService.instance.cookie, 'yyuid=accepted');
        final modern = await request.getClientInfo(client);
        expect(modern.accountSiteIdsForProfile, SyncAccountType.values);
        final oldServer =
            await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        addTearDown(() => oldServer.close(force: true));
        final oldReceived = Completer<Map>();
        oldServer.listen((req) async {
          req.response.headers.contentType = ContentType.json;
          if (req.uri.path == '/info') {
            req.response.write(jsonEncode(
              modern.toJson()..remove('supportedAccountTypes'),
            ));
          } else {
            oldReceived.complete(
                jsonDecode(await utf8.decoder.bind(req).join()) as Map);
            req.response.write('{"status":true}');
          }
          await req.response.close();
        });
        final oldClient = _client(oldServer.port);
        final old = await request.getClientInfo(oldClient);
        const options = ProfileExportOptions(
          settings: false,
          follows: false,
          histories: false,
          shields: false,
          shieldPresets: false,
        );
        Future<void> send(SyncClinet target, SyncClientInfoModel info) async {
          final package = await backup.createTemporaryProfilePackage(
            options: options,
            accountSiteIds: info.accountSiteIdsForProfile,
          );
          try {
            await request.syncProfile(target, await package.readAsString(),
                overlay: true);
          } finally {
            await package.delete();
          }
        }

        await send(oldClient, old);
        expect(_accountIds(await oldReceived.future), SyncAccountType.legacy);

        await xhs.clearCookie();
        final schema4 = backup.exportProfileMap(
          options: options,
          accountSiteIds: modern.accountSiteIdsForProfile,
        );
        (schema4['accounts']['items'] as List).firstWhere((item) =>
                item['siteId'] == SyncAccountType.xiaohongshu)['cookie'] =
            _localXhs;
        await request.syncProfile(client, jsonEncode(schema4), overlay: true);
        expect(xhs.cookie == _localXhs, isTrue);
        expect(
            await request.syncDouyuAccount(client, '   ').then(
                  (_) => false,
                  onError: (Object _) => true,
                ),
            isTrue);
        expect(douyu.cookie == _localDouyu, isTrue);
        expect(
            await request.syncXiaohongshuAccount(
                client, 'web_session=mock-lan'),
            isTrue);
        expect(xhs.cookie == 'web_session=mock-lan', isTrue);

        await request.syncProfile(
          client,
          jsonEncode({
            'schema': ProfileBackupService.schema,
            'schemaVersion': 3,
            'settings': {
              LocalStorageService.kDouyinCookie: 'ttwid=mock-old-lan',
            },
          }),
        );
        expect(douyin.cookie == 'ttwid=mock-old-lan', isTrue);
        await request.syncProfile(
          client,
          jsonEncode({
            'schema': ProfileBackupService.schema,
            'schemaVersion': 4,
            'included': {'accounts': false},
            'accounts': {
              'items': [
                {'siteId': 'douyin', 'cookie': 'ttwid=mock-unselected'},
              ]
            },
          }),
        );
        expect(douyin.cookie == 'ttwid=mock-old-lan', isTrue);
      });
      await tester.pumpAndSettle(const Duration(seconds: 1));
    });

    test('Huya WebDAV restores selected cookies and rejects expired ones',
        () async {
      final service = HuyaAccountService.instance;
      final webdav = _webdav()..isSyncHuyaAccount.value = true;
      final validUntil = DateTime.now().add(const Duration(days: 1));
      service.setCookie('yyuid=cloud', expiresAt: validUntil);
      final archive = webdav.buildBackupArchive();
      expect(_accountIds(_readArchiveJson(archive, _profileName)),
          {SyncAccountType.huya});
      service.clearCookie();
      await webdav.restoreBackupArchive(archive);
      expect(service.cookie, 'yyuid=cloud');
      expect(
          service.cookieExpiresAtMs.value, validUntil.millisecondsSinceEpoch);
      expect(
          await backup.importAccount(SyncAccountType.huya, {
            'cookie': 'yyuid=expired',
            'cookieExpiresAt': 1,
          }),
          isFalse);
      expect(service.cookie, 'yyuid=cloud');
    });

    test('WebDAV Schema 4 exports and restores only selected account types',
        () async {
      final webdav = _webdav();
      final initial = webdav.buildBackupArchive();
      expect(_accountIds(_readArchiveJson(initial, _profileName)), isEmpty);
      webdav.isSyncBilibiliAccount.value = false;
      webdav.isSyncDouyinAccount.value = false;
      webdav.isSyncKuaishouAccount.value = true;
      webdav.isSyncDouyuAccount.value = true;
      webdav.isSyncXiaohongshuAccount.value = true;
      final zip = ZipEncoder().encode(webdav.buildBackupArchive())!;
      final archive = ZipDecoder().decodeBytes(zip);
      final profile = _readArchiveJson(archive, _profileName);
      expect(profile['schemaVersion'], 4);
      expect(_accountIds(profile), {
        SyncAccountType.kuaishou,
        SyncAccountType.douyu,
        SyncAccountType.xiaohongshu,
      });
      expect(
          archive.any((file) => file.name.contains('_account.json')), isFalse);
      expect(archive.any((file) => file.name == 'SimpleLive_histories.json'),
          isFalse);
      final settings =
          _readArchiveJson(archive, 'SimpleLive_Settings.json')['data'] as Map;
      expect(settings.keys.any((key) => key.toString().contains('Cookie')),
          isFalse);
      expect(settings.containsKey(LocalStorageService.kKuaishouKww), isFalse);

      await douyu.clearCookie();
      await xhs.setCookie('web_session=mock-keep-xhs');
      await webdav.restoreBackupArchive(archive);
      expect(douyu.cookie == _localDouyu, isTrue);
      expect(xhs.cookie == _localXhs, isTrue);
      expect(kuaishou.secondary.cookie == _secondary, isTrue);

      webdav.isSyncXiaohongshuAccount.value = false;
      await xhs.setCookie('web_session=mock-keep-xhs');
      await webdav.restoreBackupArchive(archive);
      expect(xhs.cookie == 'web_session=mock-keep-xhs', isTrue);
      expect(bili.cookie == _localBili, isTrue);
      expect(douyin.cookie == _localDouyin, isTrue);
    });

    test(
        'old WebDAV keeps credentials and device settings when omitted or empty',
        () async {
      await storage.settingsBox.putAll({
        LocalStorageService.kWebDAVUri: 'https://local.invalid',
        LocalStorageService.kImportedMpvConfPath: 'local.conf',
        LocalStorageService.kAudioOutputDriver: 'local-driver',
      });
      final webdav = _webdav()..isSyncXiaohongshuAccount.value = true;
      final archive = Archive()
        ..addFile(_jsonFile('SimpleLive_Settings.json', {
          'data': {
            LocalStorageService.kWebDAVUri: 'https://foreign.invalid',
            LocalStorageService.kImportedMpvConfPath: 'foreign.conf',
            LocalStorageService.kAudioOutputDriver: 'foreign-driver',
            LocalStorageService.kPlayerScaleMode: 2,
            LocalStorageService.kDouyuCookie: 'acf_auth=mock-unselected',
            LocalStorageService.kXiaohongshuCookie: 'web_session=mock-legacy',
          }
        }))
        ..addFile(_jsonFile('SimpleLive_bilibili_account.json', {'data': {}}))
        ..addFile(_jsonFile('SimpleLive_douyin_account.json', {
          'data': {'cookie': '   '}
        }));
      await webdav.restoreBackupArchive(archive);
      expect(bili.cookie == _localBili, isTrue);
      expect(douyin.cookie == _localDouyin, isTrue);
      expect(douyu.cookie == _localDouyu, isTrue);
      expect(xhs.cookie == 'web_session=mock-legacy', isTrue);
      expect(kuaishou.secondary.cookie == _secondary, isTrue);
      expect(storage.settingsBox.get(LocalStorageService.kWebDAVUri),
          'https://local.invalid');
      expect(storage.settingsBox.get(LocalStorageService.kImportedMpvConfPath),
          'local.conf');
      expect(storage.settingsBox.get(LocalStorageService.kAudioOutputDriver),
          'local-driver');
      expect(storage.settingsBox.get(LocalStorageService.kPlayerScaleMode), 2);
    });

    test(
        'WebDAV prefers newest profile and falls back for missing old accounts',
        () async {
      final webdav = _webdav()
        ..isSyncBilibiliAccount.value = true
        ..isSyncDouyinAccount.value = true
        ..isSyncDouyuAccount.value = true;
      final archive = Archive()
        ..addFile(_jsonFile('SimpleLive_Profile_v2.json', {
          'schema': ProfileBackupService.schema,
          'schemaVersion': 2,
          'settings': {LocalStorageService.kPlayerScaleMode: 2},
        }))
        ..addFile(_jsonFile('SimpleLive_Profile_v3.json', {
          'schema': ProfileBackupService.schema,
          'schemaVersion': 3,
          'settings': {
            LocalStorageService.kPlayerScaleMode: 3,
            LocalStorageService.kDouyuCookie:
                'acf_auth=mock-legacy; acf_uid=2000',
          },
          'accounts': {
            'items': [
              {'siteId': 'bilibili', 'cookie': 'SESSDATA=mock-profile'},
            ]
          },
        }))
        ..addFile(_jsonFile('SimpleLive_bilibili_account.json', {
          'data': {'cookie': 'SESSDATA=mock-split'}
        }))
        ..addFile(_jsonFile('SimpleLive_douyin_account.json', {
          'data': {'cookie': 'ttwid=mock-split'}
        }));
      await webdav.restoreBackupArchive(archive);
      expect(storage.settingsBox.get(LocalStorageService.kPlayerScaleMode), 3);
      expect(douyu.cookie == 'acf_auth=mock-legacy; acf_uid=2000', isTrue);
      expect(bili.cookie == 'SESSDATA=mock-profile', isTrue);
      expect(douyin.cookie == 'ttwid=mock-split', isTrue);
    });

    test('WebDAV respects a profile that explicitly omitted accounts',
        () async {
      final archive = Archive()
        ..addFile(_jsonFile(_profileName, {
          'schema': ProfileBackupService.schema,
          'schemaVersion': 4,
          'included': {'accounts': false},
        }))
        ..addFile(_jsonFile('SimpleLive_douyin_account.json', {
          'data': {'cookie': 'ttwid=mock-unselected-split'},
        }));
      await _webdav().restoreBackupArchive(archive);
      expect(douyin.cookie == _localDouyin, isTrue);
    });

    test('invalid, expired, unknown and missing credentials keep local logins',
        () async {
      final jwtPayload = base64Url.encode(utf8.encode('{"exp":1}'));
      final payload = {
        'schema': ProfileBackupService.schema,
        'schemaVersion': 4,
        'settings': {LocalStorageService.kDouyuCookie: 'acf_auth=mock-schema4'},
        'accounts': {
          'items': [
            {'siteId': 'future-provider', 'cookie': 'SESSDATA=mock-future'},
            {'siteId': 'bilibili'},
            {'siteId': 'douyin', 'cookie': false},
            {'siteId': 'douyu', 'cookie': 'acf_jwt_token=x.$jwtPayload.y'},
            {'siteId': 'xiaohongshu', 'cookie': 'invalid-format'},
            {
              'siteId': 'kuaishou',
              'slots': {
                'primary': {'cookie': 'uid=300001', 'cookieExpiresAt': 1},
                'secondary': {
                  'cookie': 'uid=300002',
                  'state': {'credentialState': 'invalid'}
                },
              }
            },
          ]
        },
      };
      final summary = await backup.importProfileJson(
        jsonEncode(payload),
        overwrite: true,
        options: const ProfileImportOptions(
          settings: false,
          follows: false,
          histories: false,
          shields: false,
          shieldPresets: false,
        ),
      );
      expect(summary.accounts, 0);
      expect(summary.skipped, 6);
      expect(bili.cookie == _localBili, isTrue);
      expect(douyin.cookie == _localDouyin, isTrue);
      expect(douyu.cookie == _localDouyu, isTrue);
      expect(xhs.cookie == _localXhs, isTrue);
      expect(kuaishou.primary.cookie == _primary, isTrue);
      expect(kuaishou.secondary.cookie == _secondary, isTrue);

      expect(
          await backup.importAccount(SyncAccountType.kuaishou, {
            'slots': {
              'primary': {'cookie': 'uid=100002; passToken=mock-duplicate'},
              'secondary': {'cookie': ' '},
            }
          }),
          isFalse);
      expect(
          await backup.importAccount(SyncAccountType.kuaishou, {
            'slots': {
              'primary': {'cookie': 'uid=100003; passToken=mock-partial'},
              'secondary': {'cookie': ' '},
            }
          }),
          isTrue);
      expect(kuaishou.secondary.cookie == _secondary, isTrue);
      expect(
        Log.debugLogs.any((entry) =>
            entry.content.contains('mock-local-') ||
            entry.content.contains('mock-rejected')),
        isFalse,
      );
    });
  });
}

Future<void> _waitUntil(bool Function() ready) async {
  final deadline = DateTime.now().add(const Duration(seconds: 4));
  while (!ready() && DateTime.now().isBefore(deadline)) {
    await Future<void>.delayed(const Duration(milliseconds: 5));
  }
  expect(ready(), isTrue);
}

Future<void> _pumpDialogs(WidgetTester tester) => tester.pumpWidget(
      MaterialApp(
        builder: FlutterSmartDialog.init(),
        navigatorObservers: [FlutterSmartDialog.observer],
        home: const Scaffold(),
      ),
    );
