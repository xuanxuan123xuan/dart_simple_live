import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:simple_live_app/app/app_style.dart';
import 'package:simple_live_app/app/utils.dart';
import 'package:simple_live_app/modules/sync/remote_sync/webdav/remote_sync_webdav_controller.dart';
import 'package:simple_live_app/widgets/ios_native_list.dart';
import 'package:simple_live_app/widgets/ios_panel.dart';
import 'package:simple_live_app/widgets/ios_top_bar.dart';
import 'package:simple_live_app/widgets/none_border_circular_textfield.dart';

class RemoteSyncWebDAVConfigPage extends StatefulWidget {
  const RemoteSyncWebDAVConfigPage({super.key});

  @override
  State<RemoteSyncWebDAVConfigPage> createState() =>
      _RemoteSyncWebDAVConfigPageState();
}

class _RemoteSyncWebDAVConfigPageState
    extends State<RemoteSyncWebDAVConfigPage> {
  late TextEditingController _urlController;
  late TextEditingController _userNameController;
  late TextEditingController _passwordController;

  @override
  void initState() {
    _urlController = TextEditingController();
    _userNameController = TextEditingController();
    _passwordController = TextEditingController();
    super.initState();
  }

  @override
  void dispose() {
    _urlController.dispose();
    _userNameController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  void _login() => Get.find<RemoteSyncWebDAVController>().doWebDAVLogin(
        _urlController.text,
        _userNameController.text,
        _passwordController.text,
      );

  void _onNativeEvent(String id, String event, Object? value) {
    if ((event == 'change' || event == 'submit') && value is String) {
      switch (id) {
        case 'url':
          _urlController.text = value;
        case 'username':
          _userNameController.text = value;
        case 'password':
          _passwordController.text = value;
      }
    } else if (event == 'tap' && id == 'login') {
      _login();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      appBar: PageBar(
        "WebDAV账号配置",
        actions: [
          BarAction('帮助', 'questionmark.circle', () async {
            if (IosPanel.available) {
              const sample = 'https://dav.jianguoyun.com/dav/';
              final result = await IosPanel.show(
                title: 'WebDAV 帮助',
                kind: 'form',
                message:
                    '可将数据备份到 WebDAV 服务器或恢复到本机。服务器地址请以 http:// 或 https:// 开头。\n\n坚果云示例\n$sample',
                cancel: '关闭',
                actions: [
                  {'id': 'copy', 'label': '复制示例地址'}
                ],
              );
              if (result.handled) {
                if (result.action == 'copy') Utils.copyToClipboard(sample);
                return;
              }
            }
            Utils.showInformationHelpDialog(
              content: [
                const Text("此功能可以将您的数据备份到 WebDAV 服务器中或者进行数据恢复.\n"),
                const Text("WebDAV 服务器地址请以 http:// 或 https:// 开头，如坚果云(点击复制)："),
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  child: InkWell(
                    onTap: () {
                      Clipboard.setData(const ClipboardData(
                          text: "https://dav.jianguoyun.com/dav/"));
                      SmartDialog.showToast("复制成功");
                    },
                    child: const Text("https://dav.jianguoyun.com/dav/"),
                  ),
                ),
              ],
            );
          }, icon: Icons.help_outline),
        ],
        centerTitle: true,
      ),
      body: IosNativeList.preferFlutter ? _buildFallback() : _buildNativeForm(),
    );
  }

  Widget _buildNativeForm() => ListenableBuilder(
        listenable: Listenable.merge([
          _urlController,
          _userNameController,
          _passwordController,
        ]),
        builder: (context, fallback) => IosNativeList(
          dark: Theme.of(context).brightness == Brightness.dark,
          bottomInset: MediaQuery.paddingOf(context).bottom,
          items: [
            {
              'id': 'url',
              'kind': 'text',
              'label': 'WebDAV服务器地址',
              'placeholder': '请以 http:// 或 https:// 开头',
              'keyboard': 'url',
              'value': _urlController.text,
            },
            {
              'id': 'username',
              'kind': 'text',
              'label': '账号',
              'value': _userNameController.text,
            },
            {
              'id': 'password',
              'kind': 'text',
              'label': '密码',
              'secure': true,
              'value': _passwordController.text,
            },
            const {'id': 'login', 'kind': 'button', 'label': '登录'},
          ],
          onEvent: _onNativeEvent,
          fallback: fallback!,
        ),
        child: _buildFallback(),
      );

  Widget _buildFallback() => GetX<RemoteSyncWebDAVController>(
        builder: (controller) {
          return SingleChildScrollView(
            child: Padding(
              padding: AppStyle.edgeInsetsA12.copyWith(top: 0),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  NoneBorderCircularTextField(
                    editingController: _urlController,
                    labelText: "WebDAV服务器地址",
                    hintText: "请以 http:// 或 https:// 开头",
                    prefixIcon: const Icon(Icons.public),
                    trailing: InkWell(
                      child: const Icon(
                        Icons.cancel,
                        size: 20,
                      ),
                      onTap: () => _urlController.clear(),
                    ),
                  ),
                  NoneBorderCircularTextField(
                    editingController: _userNameController,
                    labelText: "账号",
                    prefixIcon: const Icon(Icons.account_circle),
                    trailing: InkWell(
                        child: const Icon(
                          Icons.cancel,
                          size: 20,
                        ),
                        onTap: () => _userNameController.clear()),
                  ),
                  NoneBorderCircularTextField(
                    editingController: _passwordController,
                    labelText: "密码",
                    prefixIcon: const Icon(Icons.lock),
                    obscureText: controller.passwordVisible.value,
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        InkWell(
                          child: const Icon(
                            Icons.cancel,
                            size: 20,
                          ),
                          onTap: () => _passwordController.clear(),
                        ),
                        AppStyle.hGap12,
                        InkWell(
                          child: controller.passwordVisible.value
                              ? const Icon(Icons.visibility_off)
                              : const Icon(Icons.visibility),
                          onTap: () {
                            controller.changePasswordVisible();
                          },
                        ),
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.only(top: 5, bottom: 15),
                    child: MaterialButton(
                      minWidth: double.infinity,
                      color: Theme.of(context).primaryColor,
                      focusElevation: 0,
                      elevation: 0,
                      highlightElevation: 4,
                      height: 40,
                      shape: const RoundedRectangleBorder(
                        borderRadius: BorderRadius.all(Radius.circular(8.0)),
                      ),
                      onPressed: _login,
                      child: const Text(
                        "登录",
                        style: TextStyle(color: Colors.white),
                      ),
                    ),
                  )
                ],
              ),
            ),
          );
        },
      );
}
