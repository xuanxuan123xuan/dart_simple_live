<p align="center">
    <img width="128" src="/simple_live_app/assets/images/app_icon_simplelive.png" alt="Simple Live">
</p>
<h2 align="center">Simple Live for HarmonyOS NEXT</h2>

Simple Live 的鸿蒙 Flutter 客户端。支持虎牙、斗鱼、哔哩哔哩、抖音、快手和小红书直播，以及实时弹幕、关注管理、画质与线路选择、配置导入导出和远程同步。

## 小红书直播

在搜索页粘贴直播分享链接即可进房。推荐和分类依赖网页会话，直播间和主播的关键词搜索、贡献榜及醒目留言暂不可用。关注保存在本地，只有确认主播身份和新场次在播后才会更新房间号。显示「暂无法确认」时可重新导入当前直播链接。

弹幕断开后可选择「重连弹幕」，多开时只需重连受影响的一路。详见[小红书直播接入说明](docs/xiaohongshu_readonly_integration.md)。

## ❤️ 支持项目

Simple Live 会一直坚持**免费、开源、不向用户收费**。目前项目主要由我——一名暂时没有收入的大学生——利用课余时间维护；维护鸿蒙端、跟进直播接口变化、测试和发布新版本，都需要持续投入时间与精力。

如果这个项目确实帮到了你，并且你在经济上有余力，欢迎通过下方二维码自愿赞助。每一份支持都会成为我继续维护和完善项目的动力。**赞助完全自愿，不赞助也不会影响任何功能或问题反馈。**

<p align="center">
  <img width="340" src="/assets/readme/sponsor-wechat.png" alt="微信赞助码">
  &nbsp;&nbsp;
  <img width="340" src="/assets/readme/sponsor-alipay.jpg" alt="支付宝赞助码">
</p>

<p align="center"><sub>微信 / 支付宝任选其一，请量力而行，感谢支持。</sub></p>

## 💬 反馈与交流

遇到播放问题、功能异常，或者有改进建议，欢迎加入 **SL 反馈催更群**。反馈时如果能附上平台、直播间链接、设备系统和复现步骤，会更方便定位问题。

- QQ 群号：`1059378368`

<p align="center">
  <img width="420" src="/assets/readme/feedback-qq-group.jpg" alt="SL 反馈催更群二维码">
</p>

## 目录

- `simple_live_app/` 包含 Flutter 客户端和 `ohos/` 原生工程。
- `simple_live_core/` 包含直播平台接入和弹幕逻辑。
- `third_party/` 和 `simple_live_app/third_party/` 包含本地依赖。
- `libmpv-ohos-master/` 包含鸿蒙版 libmpv 的构建及集成资料。

## 构建 HAP

使用 **Flutter OHOS 3.41.9**、HarmonyOS 命令行工具和 JDK 17。Flutter SDK 可从 [Flutter OHOS 镜像](https://github.com/xuanxuan123xuan/flutter_flutter_ohos/tree/oh-3.41.9-release) 的 `oh-3.41.9-release` 分支获取。

在 `simple_live_app/` 内使用 Flutter OHOS 解析依赖并构建 ARM64 HAP。项目包含 QuickJS 的 ARM64 库。修改 QuickJS 后，先使用签名构建脚本重新编译该库。

```bash
flutter pub get
flutter build hap --release --target-platform ohos-arm64 --dart-define=ENABLE_FLEX_OVERFLOW=false
```

手动构建或使用 IDE 打包时，请保留 `--dart-define=ENABLE_FLEX_OVERFLOW=false`。它会关闭鸿蒙 Flutter 在纵向布局溢出时对整个窗口的自动缩放，长内容由弹窗内部滚动展示。

在 Windows 上可使用 `tool/build_ohos_hap.ps1` 重新编译 QuickJS、构建、签名并校验 HAP。先设置 `FLUTTER_OHOS_ROOT`、`HOS_SDK_HOME`、`JAVA_HOME` 和 `PUB_CACHE`，并通过 `OHOS_KEYSTORE_PASSWORD` 和 `OHOS_KEY_PASSWORD` 提供签名密码。签名文件默认读取 `ohos/signing/`，可用 `-SigningDir` 指定文件夹。

```powershell
.\tool\build_ohos_hap.ps1 -FlutterRoot $env:FLUTTER_OHOS_ROOT `
  -SdkRoot $env:HOS_SDK_HOME -JavaHome $env:JAVA_HOME -PubCache $env:PUB_CACHE
```

签名产物写入 `simple_live_app/build/ohos/hap/simple_live_app-release-signed.hap`。自动化构建及签名变量见 [HAP workflow](.github/workflows/build_ohos_hap.yml)。

### 版本号维护

`simple_live_app/pubspec.yaml` 中的 `version` 是版本号来源。构建号按 `major × 1000 + minor × 100 + patch` 计算，其中 `major` 是两位年份，`minor` 是季度，`patch` 是季度内的发布序号。

在 `simple_live_app/` 内执行下列命令更新版本并同步鸿蒙配置与 Dart 常量。

```bash
dart run tool/app_version.dart set 26.4.4
```

## 免责声明

本项目仅用于学习交流，遵守各平台协议，**不提供任何形式的账号、付费、写操作或官方活动参与功能**，仅做直播观看与弹幕（只收不发）。

本项目为上游 [Simple Live](https://github.com/June6699/dart_simple_live) 项目的衍生版本。直播平台表情素材沿袭自上游项目，仅用于兼容和还原实时弹幕展示；相关著作权、商标权及其他权利归原平台或相应权利人所有。本项目与相关直播平台不存在隶属或官方授权关系。
