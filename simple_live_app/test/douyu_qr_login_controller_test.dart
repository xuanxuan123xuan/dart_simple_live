import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:simple_live_app/modules/mine/account/douyu/qr_login_controller.dart';
import 'package:simple_live_core/simple_live_core.dart';

class _Passport extends DouyuPassport {
  Future<DouyuQrStatus> Function() next = () async => DouyuQrStatus.waiting;
  int polls = 0;
  int closed = 0;

  @override
  Future<String> generateQrCode() async => 'https://m.douyu.com/scan/fixture';

  @override
  Future<DouyuQrStatus> poll() {
    polls++;
    return next();
  }

  @override
  void close() => closed++;
}

void main() {
  late _Passport passport;
  late DouyuQRLoginController controller;
  late int revision;
  late List<int> savedRevisions;
  late List<String> messages;
  late int completed;

  setUp(() {
    passport = _Passport();
    revision = 3;
    savedRevisions = [];
    messages = [];
    completed = 0;
    controller = DouyuQRLoginController(
      passport: passport,
      accountRevision: () => revision,
      applyCredentials: (session, expected) async {
        expect(session, same(passport));
        savedRevisions.add(expected);
        return true;
      },
      onSaved: () => completed++,
      showMessage: messages.add,
    );
    addTearDown(controller.onClose);
  });

  test('shows waiting and scanned states and saves authorized credentials once',
      () async {
    await controller.loadQrCode();
    expect(controller.qrStatus.value, DouyuQRStatus.unscanned);
    await controller.pollQrStatus();
    passport.next = () async => DouyuQrStatus.scanned;
    await controller.pollQrStatus();
    expect(controller.qrStatus.value, DouyuQRStatus.scanned);

    passport.next = () async => DouyuQrStatus.authorized;
    await controller.pollQrStatus();
    await controller.pollQrStatus();
    expect(controller.qrStatus.value, DouyuQRStatus.authorized);
    expect(savedRevisions, [3]);
    expect(completed, 1);
  });

  test('expired QR stops polling until the user refreshes', () async {
    await controller.loadQrCode();
    passport.next = () async => DouyuQrStatus.expired;
    await controller.pollQrStatus();
    await controller.pollQrStatus();
    expect(passport.polls, 1);
    expect(controller.qrStatus.value, DouyuQRStatus.expired);
    expect(controller.qrcodeUrl.value, isEmpty);
    expect(savedRevisions, isEmpty);
    await controller.loadQrCode();
    expect(controller.qrStatus.value, DouyuQRStatus.unscanned);
  });

  test('does not accept authorization after the login route closes', () async {
    await controller.loadQrCode();
    final response = Completer<DouyuQrStatus>();
    passport.next = () => response.future;
    final poll = controller.pollQrStatus();
    controller.onClose();
    response.complete(DouyuQrStatus.authorized);
    await poll;
    expect(savedRevisions, isEmpty);
    expect(completed, 0);
    expect(passport.closed, greaterThan(1));
  });

  test('late QR authorization cannot overwrite a changed account', () async {
    await controller.loadQrCode();
    final response = Completer<DouyuQrStatus>();
    passport.next = () => response.future;
    final poll = controller.pollQrStatus();
    revision++;
    response.complete(DouyuQrStatus.authorized);
    await poll;
    expect(savedRevisions, isEmpty);
    expect(controller.qrStatus.value, DouyuQRStatus.failed);
  });
}
