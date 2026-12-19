# iOS 原生标签栏与 iPhone Duo 单引擎接入计划

**状态**　2026-12-19 · 已开始正式 App 接入。首版为默认关闭的实验选项，尚未通过 Xcode 编译和真机验收。

**本轮决定**　结束独立 Demo 的播放专项验证，不再重跑本地文件与 HTTP 的 72 次折叠对照。模拟器播放推进波动保留为未归因记录，不阻塞主标签栏接入。未修改播放器和录制逻辑。

**IPA 构建**　[单独构建](../../.github/workflows/build_ios_ipa_ohos_branch.yml)与[全平台发布](../../.github/workflows/release_all_platforms.yml)的 iOS 任务均使用 `xcode-27`，通过[共享脚本](../../.github/scripts/setup_ios_toolchain.sh)选择并校验 Xcode 27.3（27C47）和 iPhoneOS 27.3 SDK。Flutter 与正式项目保持 3.44.7。最低部署目标从 iOS 14 调整至 iOS 15，与 IPA 源标注一致。原生标签栏的启用条件仍为 iOS 26 及以上的 iPhone。

**试用与回退**　在「设置 → 主页设置 → iOS 原生标签栏（实验性）」开启，返回主页面生效。首版仅尝试在 iOS 26 及以上的 iPhone 启用。随时关闭即可恢复原有 Flutter 玻璃或普通导航。设备不支持、通道不可用、握手超时、初始布局无效或状态同步失败时，本次会话自动回退。偏好保存到本机，主页排序仍按原有规则重启后生效。

## 1. 正式 App 的实现

| 工作项 | 已接入的行为 | 代码 |
| --- | --- | --- |
| 启动与通道 | 使用单窗口 UIScene 和 Main storyboard。隐式引擎初始化时注册插件和业务通道，原生标签栏在握手时通过 registrar 取得 Flutter 控制器。 | [Info.plist](../../simple_live_app/ios/Runner/Info.plist)、[AppDelegate](../../simple_live_app/ios/Runner/AppDelegate.swift)、[NativeTabsBridge](../../simple_live_app/ios/Runner/NativeTabsBridge.swift) |
| 标签选择 | 按 `IndexedController.items` 的启动排序传递稳定 ID 和中文标题，复用现有 `setIndex`、按需建页、重复点击、菜单选择与更新红点。 | [IndexedPage](../../simple_live_app/lib/modules/indexed/indexed_page.dart)、[IosNativeTabs](../../simple_live_app/lib/modules/indexed/ios_native_tabs.dart)、[AppleMenuNavigation](../../simple_live_app/lib/routes/apple_menu_navigation.dart) |
| 显隐 | 仅主路由处于当前页且转场完成时显示。侧滑取消、弹窗、底部菜单、加载遮罩与引导期间阻止误切。Toast 不参与阻断。 | [IosNativeTabs](../../simple_live_app/lib/modules/indexed/ios_native_tabs.dart) |
| 布局 | UIKit 的内容区域换算到 Flutter 坐标。侧栏扣除横向可用宽度，底栏与系统安全区取较大值。首页、关注、分类按实际遮挡留白，Flutter 回退路径保留原来的 96。 | [IndexedNavigationLayout](../../simple_live_app/lib/modules/indexed/indexed_navigation_layout.dart) |
| 开关 | 偏好默认关闭。开启、关闭和通道失败都保留同一棵 `IndexedStack` 页面树。 | [主页设置](../../simple_live_app/lib/modules/settings/indexed_settings/indexed_settings_page.dart) |

### 容器选择

Xcode 27 要求 UIKit 应用采用 UIScene。正式 App 使用 FlutterSceneDelegate，保留现有 Flutter 根控制器，将透明标签容器作为其子控制器。通知、苹果菜单、图标、状态栏和后台音频通道在 `didInitializeImplicitFlutterEngine` 中绑定，不再从启动回调读取窗口。独立 Demo 使用同级容器，布局和触摸结果仍需在正式 Runner 复核。

```text
UIWindowScene → UIWindow
└── FlutterViewController（现有根控制器）
    ├── Flutter 页面树 → Navigator → IndexedStack
    └── TabOverlay（只接收系统标签栏范围内的触摸）
        └── UITabBarController → 四个透明占位页
```

### 通信与回退

- Flutter 首帧后发送 `configure`，携带会话、排序后的标签和选中项。原生先隐藏容器，返回有效布局后 Flutter 才撤下原导航。
- UIKit 发送 `selectIntent`，包含会话、递增请求号与稳定 ID（`recommend`、`follow`、`category`、`user`）。Dart 忽略旧会话与重复请求，重新检查当前路由和遮罩。
- Flutter 通过 `applyState` 同步选中项、可见性、更新红点和已处理请求号。原生丢弃旧版本，避免慢确认覆盖新的点击。程序同步不触发重复点击事件。
- 几何变化时原生发送 `layoutChanged`。关闭开关、会话结束或同步失败时发送 `dispose`，移除对应会话的原生容器。

## 2. 验收进度

### Flutter 导航回归

2026-12-19 在 Windows 上使用 Flutter 3.44.7 运行以下 5 个测试文件，18 项全部通过。测试在 `simple_live_app` 目录执行，原生端使用模拟 MethodChannel。Swift 仅完成语法解析，尚未在 Apple SDK 下编译。

```sh
flutter test --no-pub test/ui/ios_native_tabs_test.dart test/indexed_navigation_layout_test.dart test/ui/indexed_navigation_layout_test.dart test/ui/apple_menu_navigation_test.dart test/ui/category_detail_navigation_test.dart
```

- [x] 默认 Flutter 路径、原生握手失败与超时、忽略迟到回复、运行中关闭及同步失败回退。
- [x] 初始顺序、重复点击、过期请求、程序选中与更新红点。
- [x] 左右侧栏、底栏、详情页、侧滑取消、完成返回和阻塞弹窗。

### 正式 Runner 仍待验证

- [ ] 用项目发布工具链编译 iOS，分别检查签名安装和 LiveContainer 的启动、通知、菜单、图标及状态栏。验证默认关闭时不创建 UIKit 标签容器。
- [ ] 在 iPhone 验证冷启动、恢复上次房间、深浅色、连续快速点击、页面滚动位置、末项可点、VoiceOver、键盘和原生玻璃合成。确认任何时候只有一套可操作导航。
- [ ] 在 Duo 上核对内外屏、横竖屏、左右换边、可用分屏和边展开边切标签。检查实际栏位、触摸、裁切和安全区。此项只验证布局及导航。
- [ ] 核对搜索、历史、设置、直播间、多开、侧滑取消、底部菜单、引导和遮罩。旧系统与 iPad 继续使用 Flutter 路径。

首版保持用户主动开启。出现错页、错误生命周期、遮挡、触摸或无障碍问题时先关闭开关。只有在正式 App 出现具体播放回归时再针对性排查，不以云端模拟器 HTTP 流畅度作为接入条件。

## 3. 独立 Demo 历史证据

实验工程在 `codex/ios-duo-tabs` 分支的 `examples/ios_native_tabs_probe/`。以下结果只描述独立 Demo，不代表正式 App 已验收。

| 验证项 | 实测结果 | 证据 |
| --- | --- | --- |
| UIKit、纯 Flutter、混合原生标签栏三种导航模式 | 通过 100 次程序化切换，三种模式均保持控制器和引擎身份，混合模式得到 Duo 右侧系统栏位 | GitHub Actions run `50216573603` |
| Duo 内外屏折叠与混合导航 | XCTest 完成 6 次折叠切换，Flutter 没有额外生命周期事件，标签栏点击和 Flutter 详情页流程通过 | GitHub Actions run `50216573603` |
| media_kit 真实网络视频与折叠 | 录屏轮次中没有检测到异常全屏白帧或白屏，播放器没有重开，纹理 ID 和进程保持稳定 | GitHub Actions run `50233780868` |
| 混合模式稳定 HTTP 三轮控制 | C 模式完成 3 轮、18 次折叠切换。播放器每轮只打开一次，没有 `completed = true`，Flutter 始终 attached，单次切换播放位置均继续推进 | GitHub Actions run `50294941114` 的 C stable-http 产物 |

**证据限制**　早期任务 `50243340796` 和 `50294941114` 中标为 B 的部分作业实际启动的是 C。后者标为本地文件的作业实际请求了 HTTP，不能据此比较纯 Flutter、混合导航与本地文件。后续 `50305703518` 的 C stable-http 组中有 8/18 次折叠的播放推进不超过 1 秒，未发现播放器重开。顺序执行任务 `50313217992` 未取得托管 Runner，未产出新结果。

实验使用 Duo 模拟器、软件解码及同机 HTTP 服务，音频设备未能初始化，录屏一次只能覆盖一个显示屏。停顿原因尚未确定。停止该专项，不将播放连续性或音频标为已通过。

## 4. 实施时核对的官方资料

- [Apple · Prepare for iPhone Duo](https://developer.apple.com/iphone-duo/prepare/) 与 [Raise the bar with iPhone Duo](https://developer.apple.com/videos/play/tech-talks/111462/)
- [UIKit · UITabBarController](https://developer.apple.com/documentation/uikit/uitabbarcontroller) 与 [contentLayoutGuide](https://developer.apple.com/documentation/uikit/uitabbarcontroller/contentlayoutguide)
- [Flutter · FlutterEngine](https://api.flutter.dev/ios-embedder/interface_flutter_engine.html) 与 [Flutter 3.44.7 的 FlutterViewController.mm](https://github.com/flutter/flutter/blob/3.44.7/engine/src/flutter/shell/platform/darwin/ios/framework/Source/FlutterViewController.mm)
- [Flutter · UISceneDelegate 迁移](https://docs.flutter.dev/release/breaking-changes/uiscenedelegate)
