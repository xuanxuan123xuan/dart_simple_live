import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:simple_live_app/app/utils.dart';
import 'package:simple_live_app/widgets/ios_native_list.dart';
import 'package:simple_live_app/widgets/ios_panel.dart';
import 'package:simple_live_app/modules/mine/account/douyin_cookie_display.dart';
import 'package:simple_live_app/routes/account_route_target.dart';
import 'package:simple_live_app/routes/route_path.dart';
import 'package:simple_live_app/services/bilibili_account_service.dart';
import 'package:simple_live_app/services/douyin_account_service.dart';
import 'package:simple_live_app/services/douyu_account_service.dart';
import 'package:simple_live_app/services/huya_account_service.dart';
import 'package:simple_live_app/services/kuaishou_account_service.dart';
import 'package:simple_live_app/services/kuaishou_private_browser_launcher.dart';
import 'package:simple_live_app/services/xiaohongshu_account_service.dart';
import 'package:simple_live_core/simple_live_core.dart';
import 'package:url_launcher/url_launcher_string.dart';

class AccountController extends GetxController {
  static const _douyinHomeUrl = "https://www.douyin.com/";
  static const _douyuLoginUrl =
      "https://passport.douyu.com/member/login?client_id=1&lang=cn";
  static const _kuaishouHomeUrl = "https://live.kuaishou.com/";

  final douyinCookieCountdownTick = 0.obs;
  Timer? _douyinCookieCountdownTimer;

  @override
  void onInit() {
    super.onInit();
    _douyinCookieCountdownTimer = Timer.periodic(
      const Duration(minutes: 1),
      (_) => douyinCookieCountdownTick.value++,
    );
  }

  @override
  void onReady() {
    super.onReady();
    if (Get.arguments == AccountRouteTarget.douyinCookieConfig) {
      doDouyinCookieConfig();
    }
  }

  @override
  void onClose() {
    _douyinCookieCountdownTimer?.cancel();
    super.onClose();
  }

  void bilibiliTap() async {
    if (BiliBiliAccountService.instance.logined.value) {
      var result = await Utils.showAlertDialog("确定要退出哔哩哔哩账号吗？", title: "退出登录");
      if (result) {
        BiliBiliAccountService.instance.logout();
      }
    } else {
      //AppNavigator.toBiliBiliLogin();
      bilibiliLogin();
    }
  }

  Future<void> bilibiliLogin() async {
    final native = await IosPanel.show(title: '登录哔哩哔哩', items: [
      if (Platform.isAndroid || Platform.isIOS)
        {'id': 'web', 'label': 'Web登录', 'subtitle': '填写用户名密码登录'},
      {'id': 'qr', 'label': '扫码登录', 'subtitle': '使用哔哩哔哩APP扫描二维码登录'},
      {'id': 'cookie', 'label': 'Cookie登录', 'subtitle': '手动输入Cookie登录'},
    ]);
    if (native.handled) {
      switch (native.action) {
        case 'web':
          Get.toNamed(RoutePath.kBiliBiliWebLogin);
        case 'qr':
          Get.toNamed(RoutePath.kBiliBiliQRLogin);
        case 'cookie':
          doBiliBiliCookieLogin();
      }
      return;
    }
    Utils.showBottomSheet(
      title: "登录哔哩哔哩",
      child: ListView(
        shrinkWrap: true,
        padding: EdgeInsets.zero,
        children: [
          Visibility(
            visible: Platform.isAndroid || Platform.isIOS,
            child: ListTile(
              leading: const Icon(Icons.account_circle_outlined),
              title: const Text("Web登录"),
              subtitle: const Text("填写用户名密码登录"),
              trailing: const Icon(Icons.chevron_right),
              onTap: () {
                Get.back();
                Get.toNamed(RoutePath.kBiliBiliWebLogin);
              },
            ),
          ),
          ListTile(
            leading: const Icon(Icons.qr_code),
            title: const Text("扫码登录"),
            subtitle: const Text("使用哔哩哔哩APP扫描二维码登录"),
            trailing: const Icon(Icons.chevron_right),
            onTap: () {
              Get.back();
              Get.toNamed(RoutePath.kBiliBiliQRLogin);
            },
          ),
          ListTile(
            leading: const Icon(Icons.edit_outlined),
            title: const Text("Cookie登录"),
            subtitle: const Text("手动输入Cookie登录"),
            trailing: const Icon(Icons.chevron_right),
            onTap: () {
              Get.back();
              doBiliBiliCookieLogin();
            },
          ),
        ],
      ),
    );
  }

  void doBiliBiliCookieLogin() async {
    var cookie = await Utils.showEditTextDialog(
      "",
      title: "请输入Cookie",
      hintText: "请输入Cookie",
    );
    if (cookie == null || cookie.isEmpty) {
      return;
    }
    BiliBiliAccountService.instance.setCookie(cookie);
    await BiliBiliAccountService.instance.loadUserInfo();
  }

  void douyinTap() async {
    douyinLogin();
  }

  void douyuTap() {
    douyuLogin();
  }

  String getHuyaCookieSummaryText() =>
      HuyaAccountService.instance.hasCookie.value ? '已配置账号' : '未登录';

  Future<void> huyaTap() async {
    final account = HuyaAccountService.instance;
    final native = await IosPanel.show(title: '虎牙账号', items: [
      {'id': 'qr', 'label': '扫码登录'},
      if (Platform.isAndroid ||
          Platform.isIOS ||
          Platform.isWindows ||
          Platform.isMacOS)
        {'id': 'web', 'label': '网页登录'},
      {'id': 'cookie', 'label': '手动粘贴 Cookie'},
      if (account.hasCookie.value) {'id': 'clear', 'label': '清除 Cookie'},
    ]);
    if (native.handled) {
      switch (native.action) {
        case 'qr':
          Get.toNamed(RoutePath.kHuyaQRLogin);
        case 'web':
          Get.toNamed(RoutePath.kHuyaWebLogin);
        case 'cookie':
          final cookie = await Utils.showEditTextDialog('',
              title: '虎牙 Cookie', hintText: '粘贴完整 Cookie');
          if (cookie != null && cookie.trim().isNotEmpty) {
            account.setCookie(cookie);
          }
        case 'clear':
          if (await Utils.showAlertDialog('确定清除虎牙账号 Cookie 吗？',
              title: '清除配置')) {
            account.clearCookie();
          }
      }
      return;
    }
    Utils.showBottomSheet(
        title: '虎牙账号',
        child: ListView(shrinkWrap: true, children: [
          ListTile(
              leading: const Icon(Icons.qr_code),
              title: const Text('扫码登录'),
              onTap: () {
                Get.back();
                Get.toNamed(RoutePath.kHuyaQRLogin);
              }),
          if (Platform.isAndroid ||
              Platform.isIOS ||
              Platform.isWindows ||
              Platform.isMacOS)
            ListTile(
                leading: const Icon(Icons.login),
                title: const Text('网页登录'),
                onTap: () {
                  Get.back();
                  Get.toNamed(RoutePath.kHuyaWebLogin);
                }),
          ListTile(
              leading: const Icon(Icons.edit),
              title: const Text('手动粘贴 Cookie'),
              onTap: () async {
                Get.back();
                final cookie = await Utils.showEditTextDialog('',
                    title: '虎牙 Cookie', hintText: '粘贴完整 Cookie');
                if (cookie != null && cookie.trim().isNotEmpty) {
                  account.setCookie(cookie);
                }
              }),
          if (account.hasCookie.value)
            ListTile(
                leading: const Icon(Icons.delete_outline),
                title: const Text('清除 Cookie'),
                onTap: () async {
                  Get.back();
                  if (await Utils.showAlertDialog('确定清除虎牙账号 Cookie 吗？',
                      title: '清除配置')) {
                    account.clearCookie();
                  }
                }),
        ]));
  }

  Future<void> douyuLogin() async {
    final account = DouyuAccountService.instance;
    final hasCookie = account.hasCookie.value;
    final supportsInAppLogin = douyuInAppLoginAvailable(defaultTargetPlatform);
    final native = await IosPanel.show(title: '斗鱼账号', items: [
      if (supportsInAppLogin)
        {'id': 'web', 'label': '网页登录', 'subtitle': '在应用内登录斗鱼并自动保存 Cookie'},
      if (supportsInAppLogin)
        {'id': 'qr', 'label': '扫码登录', 'subtitle': '使用斗鱼手机客户端扫码确认'},
      if (!supportsInAppLogin)
        {
          'id': 'browser',
          'label': '浏览器登录后粘贴 Cookie',
          'subtitle': '系统浏览器登录斗鱼，再粘贴同一会话的完整 Cookie'
        },
      {
        'id': 'edit',
        'label': '手动粘贴 Cookie',
        'subtitle': '在同一输入框粘贴 www 与 passport 域的 Cookie'
      },
      if (hasCookie)
        {'id': 'view', 'label': '查看当前 Cookie', 'subtitle': '查看已保存的完整 Cookie'},
      if (hasCookie)
        {'id': 'copy', 'label': '复制当前 Cookie', 'subtitle': '复制到剪贴板'},
      if (supportsInAppLogin)
        {
          'id': 'import',
          'label': '从文件导入 Cookie',
          'subtitle': '选择电脑传到手机上的 Cookie 文件'
        },
      if (hasCookie)
        {'id': 'clear', 'label': '清除 Cookie', 'subtitle': '清除已保存的斗鱼 Cookie'},
    ]);
    if (native.handled) {
      switch (native.action) {
        case 'web':
          Get.toNamed(RoutePath.kDouyuWebLogin);
        case 'qr':
          Get.toNamed(RoutePath.kDouyuQRLogin);
        case 'browser':
          await openDouyuInBrowserThenConfigCookie();
        case 'edit':
          await doDouyuCookieConfig();
        case 'view':
          showCurrentDouyuCookie();
        case 'copy':
          exportDouyuCookieToClipboard();
        case 'import':
          await importDouyuCookieFromFile();
        case 'clear':
          await clearDouyuCookie();
      }
      return;
    }
    Utils.showBottomSheet(
      title: "斗鱼账号",
      child: ListView(
        shrinkWrap: true,
        padding: EdgeInsets.zero,
        children: [
          if (supportsInAppLogin)
            ListTile(
              leading: const Icon(Icons.login),
              title: const Text("网页登录"),
              subtitle: const Text("在应用内登录斗鱼并自动保存 Cookie"),
              trailing: const Icon(Icons.chevron_right),
              onTap: () {
                Get.back();
                Get.toNamed(RoutePath.kDouyuWebLogin);
              },
            ),
          if (supportsInAppLogin)
            ListTile(
              leading: const Icon(Icons.qr_code_2),
              title: const Text("扫码登录"),
              subtitle: const Text("使用斗鱼手机客户端扫码确认"),
              trailing: const Icon(Icons.chevron_right),
              onTap: () {
                Get.back();
                Get.toNamed(RoutePath.kDouyuQRLogin);
              },
            ),
          if (!supportsInAppLogin)
            ListTile(
              leading: const Icon(Icons.open_in_browser),
              title: const Text("浏览器登录后粘贴 Cookie"),
              subtitle: const Text("系统浏览器登录斗鱼，再粘贴同一会话的完整 Cookie"),
              trailing: const Icon(Icons.chevron_right),
              onTap: () {
                Get.back();
                openDouyuInBrowserThenConfigCookie();
              },
            ),
          ListTile(
            leading: const Icon(Icons.edit_outlined),
            title: const Text("手动粘贴 Cookie"),
            subtitle: const Text("在同一输入框粘贴 www 与 passport 域的 Cookie"),
            trailing: const Icon(Icons.chevron_right),
            onTap: () {
              Get.back();
              doDouyuCookieConfig();
            },
          ),
          if (hasCookie)
            ListTile(
              leading: const Icon(Icons.visibility_outlined),
              title: const Text("查看当前 Cookie"),
              subtitle: const Text("查看已保存的完整 Cookie"),
              trailing: const Icon(Icons.chevron_right),
              onTap: () {
                Get.back();
                showCurrentDouyuCookie();
              },
            ),
          if (hasCookie)
            ListTile(
              leading: const Icon(Icons.copy_all_outlined),
              title: const Text("复制当前 Cookie"),
              subtitle: const Text("复制到剪贴板"),
              trailing: const Icon(Icons.chevron_right),
              onTap: () {
                Get.back();
                exportDouyuCookieToClipboard();
              },
            ),
          if (supportsInAppLogin)
            ListTile(
              leading: const Icon(Icons.file_open_outlined),
              title: const Text("从文件导入 Cookie"),
              subtitle: const Text("选择电脑传到手机上的 Cookie 文件"),
              trailing: const Icon(Icons.chevron_right),
              onTap: () {
                Get.back();
                importDouyuCookieFromFile();
              },
            ),
          if (hasCookie)
            ListTile(
              leading: const Icon(Icons.delete_outline),
              title: const Text("清除 Cookie"),
              subtitle: const Text("清除已保存的斗鱼 Cookie"),
              trailing: const Icon(Icons.chevron_right),
              onTap: () {
                Get.back();
                clearDouyuCookie();
              },
            ),
        ],
      ),
    );
  }

  Future<void> doDouyuCookieConfig() async {
    final account = DouyuAccountService.instance;
    var cookie = account.cookie;
    while (IosPanel.available) {
      final native = await IosPanel.show(
        title: '配置斗鱼 Cookie',
        message:
            '斗鱼登录凭据可能分布在 www.douyu.com 和 passport.douyu.com。请从同一个浏览器会话复制这两个域名的 Cookie，合并粘贴到下面同一输入框；包含 LTP0 和设备 ID 时才支持自动续期。不要单独填写账号密码。',
        kind: 'form',
        items: [
          {
            'id': 'cookie',
            'label': '完整 Cookie',
            'kind': 'text',
            'value': cookie,
            'placeholder': '粘贴 www 与 passport 域的 Cookie 文本',
            'multiline': true
          },
        ],
        actions: [
          {'id': 'save', 'label': '保存'},
        ],
      );
      if (!native.handled) break;
      if (native.action != 'save') return;
      cookie = native.values['cookie'] as String? ?? '';
      try {
        if (!await account.setCookie(cookie)) {
          SmartDialog.showToast('Cookie 格式无效，请粘贴完整 Cookie');
          continue;
        }
        SmartDialog.showToast(
            account.hasCookie.value ? '斗鱼 Cookie 已保存' : '已清除斗鱼 Cookie');
        return;
      } catch (_) {
        SmartDialog.showToast('保存斗鱼 Cookie 失败，请重试');
      }
    }
    final cookieController = TextEditingController(text: cookie);
    Utils.showDialogSafe<dynamic>(
      context: Get.context!,
      builder: (_) => AlertDialog(
        title: const Text("配置斗鱼 Cookie"),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                "斗鱼登录凭据可能分布在 www.douyu.com 和 passport.douyu.com。请从同一个浏览器会话复制这两个域名的 Cookie，合并粘贴到下面同一输入框；包含 LTP0 和设备 ID 时才支持自动续期。不要单独填写账号密码。",
              ),
              const SizedBox(height: 12),
              TextField(
                controller: cookieController,
                maxLines: 6,
                decoration: const InputDecoration(
                  labelText: "完整 Cookie",
                  hintText: "粘贴 www 与 passport 域的 Cookie 文本",
                  border: OutlineInputBorder(),
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Get.back(), child: const Text("取消")),
          TextButton(
            onPressed: () async {
              bool saved;
              try {
                saved = await account.setCookie(cookieController.text);
              } catch (_) {
                SmartDialog.showToast("保存斗鱼 Cookie 失败，请重试");
                return;
              }
              if (!saved) {
                SmartDialog.showToast("Cookie 格式无效，请粘贴完整 Cookie");
                return;
              }
              Get.back();
              SmartDialog.showToast(
                account.hasCookie.value ? "斗鱼 Cookie 已保存" : "已清除斗鱼 Cookie",
              );
            },
            child: const Text("保存"),
          ),
        ],
      ),
    ).whenComplete(cookieController.dispose);
  }

  Future<void> showCurrentDouyuCookie() async {
    final cookie = DouyuAccountService.instance.cookie;
    if (cookie.isEmpty) {
      SmartDialog.showToast("当前没有斗鱼 Cookie");
      return;
    }
    await _showSavedCredential('当前斗鱼 Cookie', cookie);
  }

  void exportDouyuCookieToClipboard() {
    final cookie = DouyuAccountService.instance.cookie;
    if (cookie.isEmpty) {
      SmartDialog.showToast("当前没有斗鱼 Cookie");
      return;
    }
    Utils.copyToClipboard(cookie);
    SmartDialog.showToast("已复制斗鱼 Cookie");
  }

  Future<void> clearDouyuCookie() async {
    if (!DouyuAccountService.instance.hasCookie.value) return;
    final confirmed = await Utils.showAlertDialog(
      "确定要清除斗鱼 Cookie 吗？",
      title: "清除配置",
    );
    if (!confirmed) return;
    try {
      await DouyuAccountService.instance.clearCookie();
      SmartDialog.showToast("已清除斗鱼 Cookie");
    } catch (_) {
      SmartDialog.showToast("清除斗鱼 Cookie 失败，请重试");
    }
  }

  Future<void> openDouyuInBrowserThenConfigCookie() async {
    try {
      final opened = await launchUrlString(
        _douyuLoginUrl,
        mode: LaunchMode.externalApplication,
      );
      if (!opened) {
        SmartDialog.showToast("无法打开系统浏览器，请打开 passport.douyu.com 登录后粘贴 Cookie");
      }
    } catch (_) {
      SmartDialog.showToast("无法打开系统浏览器，请打开 passport.douyu.com 登录后粘贴 Cookie");
    }
    doDouyuCookieConfig();
  }

  Future<void> importDouyuCookieFromFile() async {
    try {
      final picked = await FilePicker.platform.pickFiles(
        allowMultiple: false,
        type: FileType.any,
        withData: true,
      );
      if (picked == null || picked.files.isEmpty) return;
      final file = picked.files.single;
      final content = file.bytes != null
          ? utf8.decode(file.bytes!, allowMalformed: true)
          : file.path != null && file.path!.isNotEmpty
              ? await File(file.path!).readAsString()
              : null;
      if (content == null) {
        SmartDialog.showToast("无法读取所选文件");
        return;
      }
      if (content.trim().isEmpty) {
        SmartDialog.showToast("Cookie 文件内容为空");
        return;
      }
      final saved = await DouyuAccountService.instance.setCookie(content);
      SmartDialog.showToast(
        saved ? "已从文件导入斗鱼 Cookie" : "Cookie 文件中没有有效 Cookie",
      );
    } catch (_) {
      SmartDialog.showToast("导入斗鱼 Cookie 失败，请检查文件后重试");
    }
  }

  String getDouyuCookieSummaryText() {
    douyinCookieCountdownTick.value;
    return DouyuAccountService.instance.summary;
  }

  Future<void> xiaohongshuTap() async {
    final account = XiaohongshuAccountService.instance;
    var cookie = account.cookie;
    while (IosPanel.available) {
      final native = await IosPanel.show(
        title: '配置小红书 Cookie',
        message: '从已登录的小红书网页复制 Cookie，粘贴后保存。',
        kind: 'form',
        items: [
          {
            'id': 'cookie',
            'label': 'Cookie',
            'kind': 'text',
            'value': cookie,
            'placeholder': '粘贴 Cookie 或包含 Cookie 请求头的文本',
            'multiline': true
          },
        ],
        actions: [
          if (account.hasCookie.value)
            {'id': 'clear', 'label': '清除', 'destructive': true},
          {'id': 'save', 'label': '保存'},
        ],
      );
      if (!native.handled) break;
      if (native.action == 'clear') {
        await account.clearCookie();
        SmartDialog.showToast('已清除小红书 Cookie');
        return;
      }
      if (native.action != 'save') return;
      cookie = native.values['cookie'] as String? ?? '';
      if (!await account.setCookie(cookie)) {
        SmartDialog.showToast('没有识别到有效 Cookie，请检查粘贴内容');
        continue;
      }
      SmartDialog.showToast(
          account.hasCookie.value ? '小红书 Cookie 已保存' : '已清除小红书 Cookie');
      return;
    }
    final cookieController = TextEditingController(text: cookie);
    Utils.showDialogSafe<dynamic>(
      context: Get.context!,
      builder: (_) => AlertDialog(
        title: const Text("配置小红书 Cookie"),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text("从已登录的小红书网页复制 Cookie，粘贴后保存。"),
            const SizedBox(height: 12),
            TextField(
              controller: cookieController,
              minLines: 3,
              maxLines: 6,
              decoration: const InputDecoration(
                labelText: "Cookie",
                hintText: "粘贴 Cookie 或包含 Cookie 请求头的文本",
                border: OutlineInputBorder(),
              ),
            ),
          ],
        ),
        actions: [
          if (account.hasCookie.value)
            TextButton(
              onPressed: () async {
                await account.clearCookie();
                Get.back();
                SmartDialog.showToast("已清除小红书 Cookie");
              },
              child: const Text("清除"),
            ),
          TextButton(onPressed: () => Get.back(), child: const Text("取消")),
          TextButton(
            onPressed: () async {
              final saved = await account.setCookie(cookieController.text);
              if (!saved) {
                SmartDialog.showToast("没有识别到有效 Cookie，请检查粘贴内容");
                return;
              }
              Get.back();
              SmartDialog.showToast(
                account.hasCookie.value ? "小红书 Cookie 已保存" : "已清除小红书 Cookie",
              );
            },
            child: const Text("保存"),
          ),
        ],
      ),
    ).whenComplete(cookieController.dispose);
  }

  String getXiaohongshuCookieSummaryText() {
    final account = XiaohongshuAccountService.instance;
    account.hasCookie.value;
    return account.hasCookie.value ? "已配置 Cookie" : "可粘贴网页登录 Cookie";
  }

  void kuaishouTap() {
    Get.toNamed(RoutePath.kKuaishouAccount);
  }

  Future<void> douyinLogin() async {
    final hasCookie = DouyinAccountService.instance.hasCookie.value;
    final native = await IosPanel.show(
      title: '抖音账号',
      items: [
        if (Platform.isAndroid || Platform.isIOS)
          {'id': 'web', 'label': '网页登录', 'subtitle': '在应用内登录抖音并自动保存 Cookie'},
        if (!Platform.isAndroid && !Platform.isIOS)
          {
            'id': 'browser',
            'label': '浏览器登录后粘贴 Cookie',
            'subtitle': '使用系统浏览器打开抖音，登录后回到这里粘贴完整 Cookie'
          },
        {
          'id': 'edit',
          'label': 'Cookie登录',
          'subtitle': '手动粘贴自己的 www.douyin.com 完整 Cookie'
        },
        if (hasCookie)
          {'id': 'view', 'label': '查看当前 Cookie', 'subtitle': '可直接查看当前保存内容'},
        if (hasCookie)
          {'id': 'copy', 'label': '导出到剪贴板', 'subtitle': '复制当前 Cookie 文本'},
        if (Platform.isAndroid || Platform.isIOS)
          {
            'id': 'import',
            'label': '从文件导入 Cookie',
            'subtitle': '选择电脑传到手机上的 txt/cookie 文件'
          },
        if (hasCookie)
          {'id': 'clear', 'label': '清除 Cookie', 'subtitle': '清除后恢复默认 ttwid'},
      ],
    );
    if (native.handled) {
      switch (native.action) {
        case 'web':
          await Get.toNamed(RoutePath.kDouyinWebLogin);
        case 'browser':
          await openDouyinInBrowserThenConfigCookie();
        case 'edit':
          doDouyinCookieConfig();
        case 'view':
          showCurrentDouyinCookie();
        case 'copy':
          exportDouyinCookieToClipboard();
        case 'import':
          await importDouyinCookieFromFile();
        case 'clear':
          await clearDouyinCookie();
      }
      return;
    }
    Utils.showBottomSheet(
      title: "抖音账号",
      child: ListView(
        shrinkWrap: true,
        padding: EdgeInsets.zero,
        children: [
          if (Platform.isAndroid || Platform.isIOS)
            ListTile(
              leading: const Icon(Icons.login),
              title: const Text('网页登录'),
              subtitle: const Text('在应用内登录抖音并自动保存 Cookie'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () async {
                Get.back();
                await Get.toNamed(RoutePath.kDouyinWebLogin);
              },
            ),
          if (!Platform.isAndroid && !Platform.isIOS)
            ListTile(
              leading: const Icon(Icons.open_in_browser),
              title: const Text("浏览器登录后粘贴 Cookie"),
              subtitle: const Text("使用系统浏览器打开抖音，登录后回到这里粘贴完整 Cookie"),
              trailing: const Icon(Icons.chevron_right),
              onTap: () async {
                Get.back();
                await openDouyinInBrowserThenConfigCookie();
              },
            ),
          ListTile(
            leading: const Icon(Icons.edit_outlined),
            title: const Text("Cookie登录"),
            subtitle: const Text("手动粘贴自己的 www.douyin.com 完整 Cookie"),
            trailing: const Icon(Icons.chevron_right),
            onTap: () {
              Get.back();
              doDouyinCookieConfig();
            },
          ),
          if (hasCookie)
            ListTile(
              leading: const Icon(Icons.visibility_outlined),
              title: const Text("查看当前 Cookie"),
              subtitle: const Text("可直接查看当前保存内容"),
              trailing: const Icon(Icons.chevron_right),
              onTap: () {
                Get.back();
                showCurrentDouyinCookie();
              },
            ),
          if (hasCookie)
            ListTile(
              leading: const Icon(Icons.copy_all_outlined),
              title: const Text("导出到剪贴板"),
              subtitle: const Text("复制当前 Cookie 文本"),
              trailing: const Icon(Icons.chevron_right),
              onTap: () {
                Get.back();
                exportDouyinCookieToClipboard();
              },
            ),
          if (Platform.isAndroid || Platform.isIOS)
            ListTile(
              leading: const Icon(Icons.file_open_outlined),
              title: const Text("从文件导入 Cookie"),
              subtitle: const Text("选择电脑传到手机上的 txt/cookie 文件"),
              trailing: const Icon(Icons.chevron_right),
              onTap: () async {
                Get.back();
                await importDouyinCookieFromFile();
              },
            ),
          if (DouyinAccountService.instance.hasCookie.value)
            ListTile(
              leading: const Icon(Icons.delete_outline),
              title: const Text("清除 Cookie"),
              subtitle: const Text("清除后恢复默认 ttwid"),
              trailing: const Icon(Icons.chevron_right),
              onTap: () async {
                Get.back();
                await clearDouyinCookie();
              },
            ),
        ],
      ),
    );
  }

  Future<void> clearDouyinCookie() async {
    if (DouyinAccountService.instance.hasCookie.value) {
      var result =
          await Utils.showAlertDialog("确定要清除自定义抖音 Cookie 吗？", title: "清除配置");
      if (result) {
        DouyinAccountService.instance.clearCookie();
        douyinCookieCountdownTick.value++;
        SmartDialog.showToast("已清除自定义 Cookie，将使用默认 ttwid");
      }
    }
  }

  Future<void> kuaishouSlotLogin(KuaishouAccountSlot slot) async {
    final session = KuaishouAccountService.instance.sessionFor(slot);
    final hasCookie = session.isConfigured;
    final native = await IosPanel.show(
      title: '快手${getKuaishouSlotName(slot)}',
      items: [
        {'id': 'qr', 'label': '扫码登录', 'subtitle': '使用快手手机客户端扫码确认'},
        if (Platform.isAndroid || Platform.isIOS)
          {'id': 'web', 'label': 'Web登录', 'subtitle': '登录快手网页后自动读取 Cookie'},
        if (!Platform.isAndroid && !Platform.isIOS)
          {
            'id': 'browser',
            'label': '浏览器登录后粘贴 Cookie',
            'subtitle': slot == KuaishouAccountSlot.secondary
                ? '使用新的无痕浏览器窗口登录备用账号，再回来粘贴完整 Cookie'
                : '使用系统浏览器打开快手直播，登录后回到这里粘贴完整 Cookie'
          },
        {
          'id': 'edit',
          'label': 'Cookie登录',
          'subtitle': '手动粘贴 live.kuaishou.com 完整 Cookie'
        },
        if (hasCookie)
          {'id': 'view', 'label': '查看当前 Cookie', 'subtitle': '可直接查看当前保存内容'},
        if (hasCookie)
          {'id': 'copy', 'label': '导出到剪贴板', 'subtitle': '复制当前 Cookie 文本'},
        if (Platform.isAndroid || Platform.isIOS)
          {
            'id': 'import',
            'label': '从文件导入 Cookie',
            'subtitle': '选择电脑传到手机上的 txt/cookie 文件'
          },
        if (hasCookie)
          {'id': 'clear', 'label': '清除 Cookie', 'subtitle': '清除后快手搜索和弹幕可能受限'},
      ],
    );
    if (native.handled) {
      switch (native.action) {
        case 'qr':
          Get.toNamed(RoutePath.kKuaishouQRLogin, arguments: slot);
        case 'web':
          kuaishouWebLogin(slot);
        case 'browser':
          await openKuaishouInBrowserThenConfigCookie(slot);
        case 'edit':
          await doKuaishouCookieConfig(slot);
        case 'view':
          showCurrentKuaishouCookie(slot);
        case 'copy':
          exportKuaishouCookieToClipboard(slot);
        case 'import':
          await importKuaishouCookieFromFile(slot);
        case 'clear':
          await clearKuaishouCookie(slot);
      }
      return;
    }
    Utils.showBottomSheet(
      title: "快手${getKuaishouSlotName(slot)}",
      child: ListView(
        shrinkWrap: true,
        padding: EdgeInsets.zero,
        children: [
          ListTile(
            leading: const Icon(Icons.qr_code),
            title: const Text("扫码登录"),
            subtitle: const Text("使用快手手机客户端扫码确认"),
            onTap: () {
              Get.back();
              Get.toNamed(RoutePath.kKuaishouQRLogin, arguments: slot);
            },
          ),
          if (Platform.isAndroid || Platform.isIOS)
            ListTile(
              leading: const Icon(Icons.account_circle_outlined),
              title: const Text("Web登录"),
              subtitle: const Text("登录快手网页后自动读取 Cookie"),
              trailing: const Icon(Icons.chevron_right),
              onTap: () {
                Get.back();
                kuaishouWebLogin(slot);
              },
            ),
          if (!Platform.isAndroid && !Platform.isIOS)
            ListTile(
              leading: const Icon(Icons.open_in_browser),
              title: const Text("浏览器登录后粘贴 Cookie"),
              subtitle: Text(
                slot == KuaishouAccountSlot.secondary
                    ? "使用新的无痕浏览器窗口登录备用账号，再回来粘贴完整 Cookie"
                    : "使用系统浏览器打开快手直播，登录后回到这里粘贴完整 Cookie",
              ),
              trailing: const Icon(Icons.chevron_right),
              onTap: () async {
                Get.back();
                await openKuaishouInBrowserThenConfigCookie(slot);
              },
            ),
          ListTile(
            leading: const Icon(Icons.edit_outlined),
            title: const Text("Cookie登录"),
            subtitle: const Text("手动粘贴 live.kuaishou.com 完整 Cookie"),
            trailing: const Icon(Icons.chevron_right),
            onTap: () {
              Get.back();
              doKuaishouCookieConfig(slot);
            },
          ),
          if (hasCookie)
            ListTile(
              leading: const Icon(Icons.visibility_outlined),
              title: const Text("查看当前 Cookie"),
              subtitle: const Text("可直接查看当前保存内容"),
              trailing: const Icon(Icons.chevron_right),
              onTap: () {
                Get.back();
                showCurrentKuaishouCookie(slot);
              },
            ),
          if (hasCookie)
            ListTile(
              leading: const Icon(Icons.copy_all_outlined),
              title: const Text("导出到剪贴板"),
              subtitle: const Text("复制当前 Cookie 文本"),
              trailing: const Icon(Icons.chevron_right),
              onTap: () {
                Get.back();
                exportKuaishouCookieToClipboard(slot);
              },
            ),
          if (Platform.isAndroid || Platform.isIOS)
            ListTile(
              leading: const Icon(Icons.file_open_outlined),
              title: const Text("从文件导入 Cookie"),
              subtitle: const Text("选择电脑传到手机上的 txt/cookie 文件"),
              trailing: const Icon(Icons.chevron_right),
              onTap: () async {
                Get.back();
                await importKuaishouCookieFromFile(slot);
              },
            ),
          if (hasCookie)
            ListTile(
              leading: const Icon(Icons.delete_outline),
              title: const Text("清除 Cookie"),
              subtitle: const Text("清除后快手搜索和弹幕可能受限"),
              trailing: const Icon(Icons.chevron_right),
              onTap: () async {
                Get.back();
                await clearKuaishouCookie(slot);
              },
            ),
        ],
      ),
    );
  }

  void kuaishouWebLogin([
    KuaishouAccountSlot slot = KuaishouAccountSlot.primary,
  ]) {
    Get.toNamed(RoutePath.kKuaishouWebLogin, arguments: slot);
  }

  Future<void> clearKuaishouCookie([
    KuaishouAccountSlot slot = KuaishouAccountSlot.primary,
  ]) async {
    final account = KuaishouAccountService.instance;
    if (account.sessionFor(slot).isConfigured) {
      final result = await Utils.showAlertDialog(
        "确定要清除快手${getKuaishouSlotName(slot)} Cookie 吗？",
        title: "清除配置",
      );
      if (result) {
        account.clearCookieForSlot(slot);
        SmartDialog.showToast("已清除快手${getKuaishouSlotName(slot)} Cookie");
      }
    }
  }

  Future<void> doKuaishouCookieConfig([
    KuaishouAccountSlot slot = KuaishouAccountSlot.primary,
  ]) async {
    final account = KuaishouAccountService.instance;
    final session = account.sessionFor(slot);
    final native = await IosPanel.show(
      title: '配置快手${getKuaishouSlotName(slot)} Cookie',
      message:
          '只需粘贴完整 Cookie 或 Request Headers，不需要填写 Kww。应用会优先使用 Cookie 中的 kwfv1 自动生成弹幕签名。',
      kind: 'form',
      items: [
        {
          'id': 'cookie',
          'label': 'Cookie',
          'kind': 'text',
          'value': session.cookie,
          'placeholder': '粘贴 live.kuaishou.com 的完整 Cookie',
          'multiline': true
        },
      ],
      actions: [
        {'id': 'save', 'label': '确定'},
      ],
    );
    if (native.handled) {
      if (native.action == 'save') {
        _saveKuaishouCookie(slot, native.values['cookie'] as String? ?? '');
      }
      return;
    }
    final cookieController = TextEditingController(text: session.cookie);
    Utils.showDialogSafe<dynamic>(
      context: Get.context!,
      builder: (_) => AlertDialog(
        title: Text("配置快手${getKuaishouSlotName(slot)} Cookie"),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                "只需粘贴完整 Cookie 或 Request Headers，不需要填写 Kww。应用会优先使用 Cookie 中的 kwfv1 自动生成弹幕签名。",
                style: TextStyle(fontSize: 12, color: Colors.grey),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: cookieController,
                maxLines: 6,
                decoration: const InputDecoration(
                  labelText: "Cookie",
                  hintText: "粘贴 live.kuaishou.com 的完整 Cookie",
                  border: OutlineInputBorder(),
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Get.back(), child: const Text("取消")),
          TextButton(
            onPressed: () {
              Get.back();
              _saveKuaishouCookie(slot, cookieController.text);
            },
            child: const Text("确定"),
          ),
        ],
      ),
    ).whenComplete(cookieController.dispose);
  }

  void _saveKuaishouCookie(KuaishouAccountSlot slot, String rawInput) {
    final account = KuaishouAccountService.instance;
    final cookie = _normalizeCookieInput(rawInput);
    final pastedKww = _extractKuaishouKww(rawInput);
    if (cookie.isEmpty) {
      account.clearCookieForSlot(slot);
      SmartDialog.showToast('已清除快手${getKuaishouSlotName(slot)} Cookie');
    } else {
      final saved = account.setCookieForSlot(slot, cookie, kww: pastedKww);
      if (!saved) {
        SmartDialog.showToast('主账号和备用账号不能使用相同 Cookie 或 UID');
        return;
      }
      final hasKwfv1 = _parseCookieMap(cookie).containsKey('kwfv1');
      SmartDialog.showToast(hasKwfv1 || pastedKww.isNotEmpty
          ? '快手 Cookie 已保存'
          : 'Cookie 已保存，但缺少 kwfv1，弹幕可能需要重新网页登录');
    }
  }

  Future<void> showCurrentKuaishouCookie([
    KuaishouAccountSlot slot = KuaishouAccountSlot.primary,
  ]) async {
    final credentials = _currentKuaishouCredentialsText(slot);
    if (credentials.isEmpty) {
      SmartDialog.showToast("当前没有快手弹幕凭证");
      return;
    }
    await _showSavedCredential(
        '快手${getKuaishouSlotName(slot)}弹幕凭证', credentials);
  }

  void exportKuaishouCookieToClipboard([
    KuaishouAccountSlot slot = KuaishouAccountSlot.primary,
  ]) {
    final credentials = _currentKuaishouCredentialsText(slot);
    if (credentials.isEmpty) {
      SmartDialog.showToast("当前没有快手弹幕凭证");
      return;
    }
    Utils.copyToClipboard(credentials);
  }

  Future<void> openKuaishouInBrowserThenConfigCookie([
    KuaishouAccountSlot slot = KuaishouAccountSlot.primary,
  ]) async {
    if (slot == KuaishouAccountSlot.secondary) {
      final opened = await KuaishouPrivateBrowserLauncher.open(
        _kuaishouHomeUrl,
      );
      if (!opened) {
        SmartDialog.showToast("无法创建无痕浏览器窗口，请手动打开新的无痕窗口登录快手备用账号");
      }
      doKuaishouCookieConfig(slot);
      return;
    }
    try {
      final opened = await launchUrlString(
        _kuaishouHomeUrl,
        mode: LaunchMode.externalApplication,
      );
      if (!opened) {
        SmartDialog.showToast("无法打开系统浏览器，请手动打开 live.kuaishou.com 后粘贴 Cookie");
      }
    } catch (_) {
      SmartDialog.showToast("无法打开系统浏览器，请手动打开 live.kuaishou.com 后粘贴 Cookie");
    }
    doKuaishouCookieConfig(slot);
  }

  Future<void> importKuaishouCookieFromFile([
    KuaishouAccountSlot slot = KuaishouAccountSlot.primary,
  ]) async {
    try {
      final picked = await FilePicker.platform.pickFiles(
        allowMultiple: false,
        type: FileType.any,
        withData: true,
      );
      if (picked == null || picked.files.isEmpty) {
        return;
      }
      final file = picked.files.single;
      String content;
      if (file.bytes != null) {
        content = utf8.decode(file.bytes!, allowMalformed: true);
      } else if (file.path != null && file.path!.isNotEmpty) {
        content = await File(file.path!).readAsString();
      } else {
        SmartDialog.showToast("无法读取所选文件");
        return;
      }
      final cookie = _normalizeCookieInput(content);
      if (cookie.isEmpty) {
        SmartDialog.showToast("Cookie 文件内容为空");
        return;
      }
      final kww = _extractKuaishouKww(content);
      final saved = KuaishouAccountService.instance.setCookieForSlot(
        slot,
        cookie,
        kww: kww,
      );
      SmartDialog.showToast(
        saved
            ? "已从文件导入快手${getKuaishouSlotName(slot)} Cookie"
            : "主账号和备用账号不能使用相同 Cookie 或 UID",
      );
    } catch (e) {
      SmartDialog.showToast("导入 Cookie 失败：$e");
    }
  }

  Future<void> showCurrentDouyinCookie() async {
    final cookie = DouyinAccountService.instance.cookie;
    if (cookie.isEmpty) {
      SmartDialog.showToast("当前没有自定义抖音 Cookie");
      return;
    }
    await _showSavedCredential('当前抖音 Cookie', cookie);
  }

  Future<void> _showSavedCredential(String title, String credential) async {
    final result = await IosPanel.show(
      title: title,
      kind: 'form',
      message: credential,
      cancel: '关闭',
      actions: const [
        {'id': 'copy', 'label': '复制'},
      ],
    );
    if (result.handled) {
      if (result.action == 'copy') Utils.copyToClipboard(credential);
      return;
    }
    await Utils.showDialogSafe<dynamic>(
      context: Get.context!,
      builder: (_) => AlertDialog(
        title: Text(title),
        content: SingleChildScrollView(child: SelectableText(credential)),
        actions: [
          TextButton(
            onPressed: () => Get.back(),
            child: const Text("关闭"),
          ),
          TextButton(
            onPressed: () {
              Utils.copyToClipboard(credential);
              Get.back();
            },
            child: const Text("复制"),
          ),
        ],
      ),
    );
  }

  void exportDouyinCookieToClipboard() {
    final cookie = DouyinAccountService.instance.cookie;
    if (cookie.isEmpty) {
      SmartDialog.showToast("当前没有自定义抖音 Cookie");
      return;
    }
    Utils.copyToClipboard(cookie);
  }

  Future<void> openDouyinInBrowserThenConfigCookie() async {
    try {
      final opened = await launchUrlString(
        _douyinHomeUrl,
        mode: LaunchMode.externalApplication,
      );
      if (!opened) {
        SmartDialog.showToast("无法打开系统浏览器，请手动打开 www.douyin.com 后粘贴 Cookie");
      }
    } catch (_) {
      SmartDialog.showToast("无法打开系统浏览器，请手动打开 www.douyin.com 后粘贴 Cookie");
    }
    doDouyinCookieConfig();
  }

  Future<void> importDouyinCookieFromFile() async {
    try {
      final picked = await FilePicker.platform.pickFiles(
        allowMultiple: false,
        type: FileType.any,
        withData: true,
      );
      if (picked == null || picked.files.isEmpty) {
        return;
      }
      final file = picked.files.single;
      String content;
      if (file.bytes != null) {
        content = utf8.decode(file.bytes!, allowMalformed: true);
      } else if (file.path != null && file.path!.isNotEmpty) {
        content = await File(file.path!).readAsString();
      } else {
        SmartDialog.showToast("无法读取所选文件");
        return;
      }
      final input = content.trim();
      if (input.isEmpty) {
        SmartDialog.showToast("Cookie 文件内容为空");
        return;
      }
      final cookie = DouyinCookieHelper.normalizeInput(input);
      DouyinAccountService.instance.setCookie(cookie);
      douyinCookieCountdownTick.value++;
      SmartDialog.showToast(
        DouyinCookieDisplay.savedMessage(cookie, imported: true),
      );
    } catch (e) {
      SmartDialog.showToast("导入 Cookie 失败：$e");
    }
  }

  Future<void> doDouyinCookieConfig() async {
    // 兼容旧版只保存 ttwid 的配置。
    final context = Get.context!;
    final useNative = IosNativeList.available;
    const defaultCookie = DouyinSite.kDefaultCookie;
    final form = _DouyinCookieForm(
      initialText: _douyinEditableCookie(DouyinAccountService.instance.cookie),
      defaultText: defaultCookie.startsWith('ttwid=')
          ? defaultCookie.substring(6)
          : defaultCookie,
      expiryText: _getDouyinCookieExpiryText,
      useNative: useNative,
    );
    final input = useNative
        ? await IosListPanel.show<String>(context, child: form)
        : await Utils.showDialogSafe<String>(
            context: context,
            builder: (_) => form,
          );
    final trimmed = input?.trim();
    if (trimmed == null) return;
    if (trimmed.isEmpty) {
      DouyinAccountService.instance.clearCookie();
      douyinCookieCountdownTick.value++;
      SmartDialog.showToast('已清除自定义 Cookie，将使用默认 ttwid');
    } else {
      final cookie = DouyinCookieHelper.normalizeInput(trimmed);
      DouyinAccountService.instance.setCookie(cookie);
      douyinCookieCountdownTick.value++;
      SmartDialog.showToast(DouyinCookieDisplay.savedMessage(cookie));
    }
  }

  String _douyinEditableCookie(String cookie) =>
      cookie.startsWith('ttwid=') && !cookie.contains(';')
          ? cookie.substring(6)
          : cookie;

  String getDouyinCookieSummaryText() {
    douyinCookieCountdownTick.value;
    DouyinAccountService.instance.hasCookie.value;
    final cookie = DouyinAccountService.instance.cookie;
    return DouyinCookieDisplay.summary(cookie);
  }

  String _getDouyinCookieExpiryText(String input) {
    final cookie =
        (DouyinCookieHelper.extractCookieFromHeaderText(input) ?? input).trim();
    if (cookie.isEmpty) {
      return "当前使用默认 ttwid，无法判断搜索登录态有效期。";
    }
    if (DouyinCookieHelper.isOnlyTtwid(
        DouyinCookieHelper.normalizeInput(cookie))) {
      return "当前仅为 ttwid，无法判断搜索登录态有效期；主播 / 房间搜索仍可能需要完整 Cookie。";
    }

    if (!DouyinCookieHelper.hasLoginSession(cookie)) {
      return "未检测到登录字段；房间 / 主播搜索仍不可用，请重新复制登录后的完整 Cookie。";
    }

    final expiry = DouyinCookieHelper.parseExpiry(cookie);
    if (expiry == null) {
      return "未从 Cookie 中解析到到期时间；Request Headers 不包含标准 Expires，实际有效期以抖音服务端为准。";
    }

    final remain = expiry.difference(DateTime.now());
    final expireAt = _formatDateTimeMinute(expiry);
    if (remain.isNegative) {
      return "可解析到期时间已过：$expireAt；如果搜索失败，请重新获取 Cookie。";
    }
    return "Cookie 预计剩余 ${_formatDurationShort(remain)}，到期时间 $expireAt；退出登录、改密或风控可能提前失效。";
  }

  Map<String, String> _parseCookieMap(String cookie) {
    final result = <String, String>{};
    for (final part in cookie.split(";")) {
      final item = part.trim();
      if (item.isEmpty) {
        continue;
      }
      final separatorIndex = item.indexOf("=");
      if (separatorIndex <= 0) {
        continue;
      }
      final key = item.substring(0, separatorIndex).trim();
      final value = item.substring(separatorIndex + 1).trim();
      if (key.isNotEmpty) {
        result[key] = value;
      }
    }
    return result;
  }

  String getKuaishouCookieSummaryText() {
    douyinCookieCountdownTick.value;
    final account = KuaishouAccountService.instance;
    account.revision.value;
    account.hasCookie.value;
    account.mode.value;
    return "当前模式：${getKuaishouModeName(account.mode.value)}";
  }

  String getKuaishouSlotName(KuaishouAccountSlot slot) =>
      slot == KuaishouAccountSlot.primary ? "主账号" : "备用账号";

  String getKuaishouModeName(KuaishouAccountPoolMode mode) => switch (mode) {
        KuaishouAccountPoolMode.primary => "主账号",
        KuaishouAccountPoolMode.secondary => "备用账号",
        KuaishouAccountPoolMode.anonymous => "未配置 Cookie",
      };

  String getKuaishouSlotSummaryText(KuaishouAccountSlot slot) {
    douyinCookieCountdownTick.value;
    final account = KuaishouAccountService.instance;
    account.revision.value;
    account.mode.value;
    final session = account.sessionFor(slot);
    if (!session.isConfigured) {
      return "未配置";
    }
    final now = DateTime.now();
    if (session.credentialState == KuaishouCredentialState.invalid) {
      return "已失效，请重新登录";
    }
    final suspendedUntil = session.suspendedUntil;
    if (suspendedUntil?.isAfter(now) == true) {
      return "请求频繁，暂停至 ${_formatDateTime(suspendedUntil!)}";
    }
    final cooldownUntil = session.cooldownUntil;
    if (cooldownUntil?.isAfter(now) == true) {
      return "冷却至 ${_formatDateTime(cooldownUntil!)}";
    }

    final state = session.credentialState == KuaishouCredentialState.valid
        ? "有效"
        : "已配置，待验证";
    final expiry = session.cookieExpiresAt;
    if (expiry == null) {
      final loginText = session.loggedInAt == null
          ? ""
          : "，登录于 ${_formatDateTime(session.loggedInAt!)}";
      final validatedText = session.lastValidatedAt == null
          ? ""
          : "，上次验证 ${_formatDateTime(session.lastValidatedAt!)}";
      return "$state，到期时间未知$loginText$validatedText";
    }
    final remain = expiry.difference(now);
    if (remain.isNegative) {
      return "$state，预计已到期";
    }
    return "$state，预计剩余 ${_formatDurationShort(remain)}";
  }

  String _currentKuaishouCredentialsText(KuaishouAccountSlot slot) {
    final cookie = KuaishouAccountService.instance.sessionFor(slot).cookie;
    return cookie.isEmpty ? "" : "Cookie: $cookie";
  }

  String _formatDateTime(DateTime value) {
    final local = value.toLocal();
    String twoDigits(int number) => number.toString().padLeft(2, '0');
    return "${local.year}-${twoDigits(local.month)}-${twoDigits(local.day)} "
        "${twoDigits(local.hour)}:${twoDigits(local.minute)}";
  }

  String _extractKuaishouKww(String input) {
    for (final line in input.trim().split(RegExp(r'\r?\n'))) {
      final item = line.trim();
      final lower = item.toLowerCase();
      for (final name in const ["kww", "kwfv1"]) {
        if (lower.startsWith("$name:") || lower.startsWith("$name=")) {
          return item.substring(name.length + 1).trim();
        }
      }
    }
    return "";
  }

  String _normalizeCookieInput(String input) {
    final text = input.trim();
    if (text.isEmpty) {
      return "";
    }
    final lines = text.split(RegExp(r'\r?\n'));
    for (final line in lines) {
      final item = line.trim();
      final lower = item.toLowerCase();
      if (lower.startsWith("cookie:")) {
        return item.substring(item.indexOf(":") + 1).trim();
      }
    }
    return text;
  }

  String _formatDurationShort(Duration duration) {
    final days = duration.inDays;
    final hours = duration.inHours.remainder(24);
    final minutes = duration.inMinutes.remainder(60);
    if (days > 0) {
      return "$days 天 $hours 小时";
    }
    if (hours > 0) {
      return "$hours 小时 $minutes 分钟";
    }
    return "${duration.inMinutes} 分钟";
  }

  String _formatDateTimeMinute(DateTime dateTime) {
    String twoDigits(int value) => value.toString().padLeft(2, "0");
    return "${dateTime.year}-${twoDigits(dateTime.month)}-${twoDigits(dateTime.day)} "
        "${twoDigits(dateTime.hour)}:${twoDigits(dateTime.minute)}";
  }
}

bool douyuInAppLoginAvailable(TargetPlatform platform) =>
    platform == TargetPlatform.android || platform == TargetPlatform.iOS;

class _DouyinCookieForm extends StatefulWidget {
  const _DouyinCookieForm({
    required this.initialText,
    required this.defaultText,
    required this.expiryText,
    required this.useNative,
  });

  final String initialText;
  final String defaultText;
  final String Function(String) expiryText;
  final bool useNative;

  @override
  State<_DouyinCookieForm> createState() => _DouyinCookieFormState();
}

class _DouyinCookieFormState extends State<_DouyinCookieForm> {
  static const _help =
      '默认内置 ttwid 可用于播放；房间名/主播名搜索被要求登录时，不能只填 ttwid，需要粘贴登录后的完整 www.douyin.com Cookie。';
  static const _instructions =
      '电脑端获取方式：F12 打开开发者工具，在 Network 里点 www.douyin.com 或 live.douyin.com 的请求，复制 Request Headers 里的 Cookie 整行；也可以粘贴请求标头整段，应用会自动提取 Cookie。';
  static const _hint = '搜索请粘贴完整 Cookie；只填 ttwid 只能作为播放兜底';

  late final TextEditingController _controller;
  late final Timer _timer;
  int _textRevision = 0;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initialText);
    _timer =
        Timer.periodic(const Duration(seconds: 30), (_) => setState(() {}));
  }

  @override
  void dispose() {
    _timer.cancel();
    _controller.dispose();
    super.dispose();
  }

  void _restore() {
    setState(() => _textRevision++);
    _controller.text = widget.defaultText;
  }

  void _handleEvent(String id, String event, Object? value) {
    if (id == 'cookie' && event == 'change' && value is String) {
      _controller.text = value;
    } else if (event == 'tap') {
      switch (id) {
        case 'cancel':
          Navigator.of(context).pop();
        case 'save':
          Navigator.of(context).pop(_controller.text);
        case 'restore':
          _restore();
      }
    }
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
        valueListenable: _controller,
        builder: (context, value, _) {
          final expiry = widget.expiryText(value.text);
          final fallback = _buildFallback(expiry);
          if (!widget.useNative) return fallback;
          return IosNativeList(
            title: '配置抖音 Cookie',
            dark: Theme.of(context).brightness == Brightness.dark,
            glass: true,
            items: [
              const {
                'id': 'help',
                'kind': 'info',
                'label': _help,
                'subtitle': _instructions,
              },
              {
                'id': 'cookie',
                'kind': 'text',
                'label': 'Cookie',
                'placeholder': _hint,
                'multiline': true,
                'value': value.text,
                'textRevision': _textRevision,
              },
              {'id': 'expiry', 'kind': 'info', 'label': expiry},
              const {
                'id': 'restore',
                'kind': 'button',
                'label': '恢复默认 ttwid',
                'symbol': 'arrow.counterclockwise',
              },
            ],
            actions: const [
              {'id': 'cancel', 'label': '取消'},
              {'id': 'save', 'label': '确定'},
            ],
            onEvent: _handleEvent,
            fallback: fallback,
          );
        },
      );

  Widget _buildFallback(String expiry) => AlertDialog(
        title: const Text('配置抖音 Cookie'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(_help,
                  style: TextStyle(fontSize: 12, color: Colors.grey)),
              const SizedBox(height: 6),
              const Text(_instructions,
                  style: TextStyle(fontSize: 12, color: Colors.grey)),
              const SizedBox(height: 12),
              TextField(
                controller: _controller,
                maxLines: 3,
                decoration: const InputDecoration(
                  hintText: _hint,
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 8),
              Text(expiry,
                  style: const TextStyle(fontSize: 12, color: Colors.grey)),
              const SizedBox(height: 8),
              TextButton.icon(
                onPressed: _restore,
                icon: const Icon(Icons.restore),
                label: const Text('恢复默认 ttwid'),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(_controller.text),
            child: const Text('确定'),
          ),
        ],
      );
}
