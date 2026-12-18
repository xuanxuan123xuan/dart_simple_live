# iOS 原生标签栏与 iPhone Duo 单引擎验证计划

**状态**　实验验证中 · 2026-12-18 · Demo 已创建并完成多轮 Duo 模拟器验证，尚未接入生产代码

**先做的决定**　能否让 UIKit 管理主标签栏，同时让同一个 Flutter 页面树始终留在窗口中？先用独立 Demo 比较原生、Flutter 和混合三种模式。混合模式通过视觉、生命周期、交互和 Duo 布局验证后，再接入 Simple Live。

**范围**　首页、关注、分类、我的四个主标签。直播间、播放器、弹幕、二级路由继续由 Flutter 管理。保留现有 Flutter 导航作为回退路径。Android、鸿蒙、桌面和 TV 端保持原有行为。

## 当前验证状态

### 已完成的实验

实验工程位于 `examples/ios_native_tabs_probe/`，使用独立 Bundle ID、单个常驻 FlutterEngine 和单个 FlutterViewController。生产 Runner、生产发布工作流和生产导航没有改动。

| 验证项 | 实测结果 | 证据 |
| --- | --- | --- |
| UIKit、纯 Flutter、混合原生标签栏三种导航模式 | 通过 100 次程序化切换，三种模式均保持控制器和引擎身份，混合模式得到 Duo 右侧系统栏位 | GitHub Actions run `50216573603` |
| Duo 内外屏折叠与混合导航 | XCTest 完成 6 次折叠切换，Flutter 没有额外生命周期事件，标签栏点击和 Flutter 详情页流程通过 | GitHub Actions run `50216573603` |
| media_kit 真实网络视频与折叠 | 录屏轮次中没有检测到异常全屏白帧或白屏，播放器没有重开，纹理 ID 和进程保持稳定 | GitHub Actions run `50233780868` |
| 混合模式稳定 HTTP 三轮控制 | C 模式完成 3 轮、18 次折叠切换。播放器每轮只打开一次，没有 `completed = true`，Flutter 始终 attached，单次切换播放位置均继续推进 | GitHub Actions run `50294941114` 的 C stable-http 产物 |

### 真实播放对照的当前结论

单次测试中曾观察到折叠期间播放推进变慢，但后续对照显示纯 Flutter 根控制器同样会出现停顿。部分早期失败来自测试流发送阻塞、模拟器调度、App Bundle 重签名、相对路径和 CI 矩阵参数继承问题，已从有效证据中剔除。

当前仍需要完成同一份预编码 TS 的四格多轮对照。四格组合是纯 Flutter加本地文件、纯 Flutter 加稳定 HTTP、混合导航加本地文件、混合导航加稳定 HTTP。每组计划连续 3 轮，每轮 6 次内外屏切换。最新顺序执行任务为 GitHub Actions run `50313217992`，当前等待 `xcode-27` runner。

### 已确认的限制

- 测试使用 iOS 27.3 Duo 模拟器、软件渲染和项目 media_kit 插件。尚未在真实 iPhone Duo、公开平台直播流或生产 App 中验证。
- 模拟器音频初始化失败，日志为 `Could not open/initialize audio device -> no sound`，音频连续性暂未验证。
- 录屏和无录屏测试分别用于视觉观察与减少录制干扰。`simctl` 一次只能录制一个显示屏，所有屏幕交接瞬间仍需保留未测标记。
- file 和 stable HTTP 的最终四格结果必须使用编译期固定的 B/C 和来源参数。不能依赖 XCTest runner 继承 `PROBE_*` 环境变量。
- 当前结论只支持常驻 Flutter 引擎和播放器未因标签栏切换而重建。它还不能替代真实业务中的后台音频、录制、通知、菜单和 LiveContainer 回归。

## 1. 现状与风险

| 项目依据 | 实施时要保留的行为 |
| --- | --- |
| [IndexedPage](../../simple_live_app/lib/modules/indexed/indexed_page.dart) 与 [IndexedController](../../simple_live_app/lib/modules/indexed/indexed_controller.dart) | 保留 `IndexedStack`、`TickerMode`、按需建页、页面状态、启动选中项和重复点击事件。仅替换主标签栏的显示与输入。 |
| [AppleMenuNavigation](../../simple_live_app/lib/routes/apple_menu_navigation.dart) | 菜单从详情页返回主路由后才选择标签。保留搜索和历史页复用，避免误触发回顶或刷新。 |
| [AppDelegate.swift](../../simple_live_app/ios/Runner/AppDelegate.swift) | 现有通道依赖根控制器可转换为 `FlutterViewController`。直接换根会跳过注册，影响通知、菜单、后台播放、状态栏和图标。 |
| [直播间生命周期](../../simple_live_app/lib/modules/live_room/live_room_controller.dart) 与 [录制服务](../../simple_live_app/lib/services/recording/recording_service.dart) | `hidden` 或 `paused` 可能停止录制。Flutter 控制器消失可能触发渲染表面停用和生命周期变化。禁止靠吞掉真实后台事件掩盖问题。 |
| [发布工作流](../../.github/workflows/release_all_platforms.yml) | 编写时使用 Flutter 3.44.7 和 Xcode 26.0。Demo 独立选择工具链，先验证与目标 SDK 的兼容性。 |

**待证假设**　让全窗口的 `UITabBarController` 与常驻 `FlutterViewController` 同属一个父容器，UIKit 只切换透明占位页。该组合能否获得和标准原生页面相同的 Duo 栏位、触摸、辅助功能及玻璃合成效果，需要分别实测。引擎对象未变也可能发生画面中断。

## 2. 最小 Demo

### 2.1 建立独立工程与对照组

- [ ] 在 macOS 上创建独立工程，建议目录为 `examples/ios_native_tabs_probe/`。使用独立 Bundle ID 和单窗口 `UIScene`，不改主应用 Runner、发布工作流和依赖锁。先记录 Flutter、Xcode、SDK、运行系统、机型及构建模式。
- [ ] 验证 Duo 自动布局时使用包含 iOS 27.1 或更高 SDK 的 Xcode 和匹配的 Duo 运行环境。优先试项目锁定的 Flutter 版本，若不兼容，单独记录第一个能构建的版本和差异。普通 iPhone 可先验证常驻、触摸与回调。
- [ ] 同一工程用启动参数选择下列三种模式，每轮冷启动选定模式。用相同的标签顺序、页面配色、交互脚本和屏幕状态对比。

| 模式 | 组成 | 用途 |
| --- | --- | --- |
| A · UIKit | 标准根 `UITabBarController` 和四个有内容的原生控制器 | 记录系统实际栏位、转场、玻璃效果和 VoiceOver 顺序。Duo 转向以 A 为准。 |
| B · Flutter | 单引擎、单 Flutter 控制器、四页 `IndexedStack`、Flutter 底栏 | 记录原有切换耗时、滚动位置、内存和生命周期基线。 |
| C · 混合 | 与 B 共用 Dart 页面，关闭 Flutter 底栏，原生容器管理四个标签 | 逐项与 A、B 比对，确认分层带来的差异。 |

### 2.2 搭建 C 模式

```text
UIWindowScene
└── UIWindow / RootContainerViewController
    ├── FlutterViewController（固定子控制器，绑定唯一 FlutterEngine）
    │   └── Navigator → IndexedStack + 常驻动态测试图层
    └── UITabBarController（覆盖窗口，系统管理标签栏）
        └── 4 个轻量透明占位控制器，当前仅选中 1 个
```

1. **固定 Flutter 视图**　在场景连接时创建引擎和控制器一次，按 UIKit 子控制器协议挂载并约束到父视图。切换期间保持引擎绑定、父子关系和窗口不变。每次点击只切换占位页并发送选中意图。
2. **制作测试画面**　每页显示唯一底色、页面 ID、滚动列表和可编辑字段。在 `IndexedStack` 外放持续移动的色条与帧号，避免离屏页的 `TickerMode` 干扰观察。首轮使用本地数据，不接入 GetX、直播接口和登录。
3. **检查透明合成**　占位页使用透明背景，从默认系统转场开始。先定位闪帧来自原生背景、快照、Flutter 空帧还是首次建页。必要时仅试验公开的自定义内容转场接口。保留标签选中动画，禁用截图遮挡、固定延时和私有视图操作。
4. **检查事件分发**　让系统控件及其菜单收到触摸，透明内容区交给 Flutter。只通过公开接口和自有容器进行命中测试。检查真实栏边缘、滚动、横滑、长按、键盘、系统弹出菜单和 VoiceOver。占位页不应产生空白焦点。
5. **同步布局**　在容器布局完成后把 `contentLayoutGuide.layoutFrame` 转换到 Flutter 视图坐标，比较安全区与实际遮挡。仅传递变化的边距，不重复扣除系统安全区。测试靠左、靠右、底部及隐藏状态，禁止写死方向或宽度。
6. **加入最小详情页**　Flutter 推入一个带返回手势的详情页，隐藏原生标签栏。测试返回完成、侧滑取消及弹窗期间的点击阻断。首次启动等双方握手和首帧可见后再呈现匹配的标签状态。

### 2.3 最小通信约定

四个稳定 ID 为 `recommend`、`follow`、`category`、`user`。位置由当前排序计算。建议同一场景使用一个 MethodChannel，Dart 统一确定最终页面状态。

| 消息 | 方向 | 约定 |
| --- | --- | --- |
| `ready / configure` | 双向 | 交换会话 ID、有序标签和当前 ID。初始化失败时保留 Flutter 导航。 |
| `selectIntent` | iOS → Dart | 发送会话 ID、递增请求号、目标 ID 和来源。用户重按单独标记，程序同步不产生点击事件。 |
| `applyState` | Dart → iOS | 返回状态版本、已处理请求号、当前 ID、可见性和交互状态。忽略旧会话、旧版本及落后于待处理点击的确认。 |
| `layoutChanged` | iOS → Dart | 传递当前窗口内的可用区域与变化序号。隐藏和旋转后重算，避免相同几何值反复触发布局。 |

快速交替点击时原生可以即时高亮。Dart 按序处理意图，确认最终页面后再同步原生。菜单跳转和恢复路由也经过同一状态处理逻辑。测试时人工延迟旧确认，验证最终页面跟随最后一次有效选择，且程序同步不会再次触发刷新。

## 3. 怎么判定 Demo 通过

### 3.1 观测与复现

- **原生侧**　记录场景、窗口、引擎和 Flutter 控制器的对象标识，以及挂载、窗口变化、出现与消失回调。用请求号关联点击、选中与布局更新。必要时在调试器观察引擎的 `surfaceUpdated:NO` 调用，不向正式包加入私有 API。
- **Flutter 侧**　用 `WidgetsBindingObserver` 记录生命周期和尺寸变化，用 `addTimingsCallback` 记录构建与光栅化耗时。记录目标页首个框架帧、滚动位置和控制器创建次数。框架帧完成无法单独证明屏幕已经显示。
- **屏幕与性能**　模拟器验证布局和流程，真机 Profile 模式对比 B、C，Release 复查。用帧号关联录屏、日志和 Instruments。普通录屏可能漏掉高刷新率下的单帧异常，有疑点时补高帧率外拍。

### 3.2 验收清单

下列数字为本轮建议的测试负载和通过标准，尚无实测结果。每项记录通过、失败或未测。

| 场景 | 操作 | 通过标准 |
| --- | --- | --- |
| 首次访问与回访 | 冷启动依次打开四页，再按逆序返回。浅色、深色各一轮 | 无白帧、黑帧、双层导航、占位页外露或错页。回访保留列表位置和输入内容。 |
| 高频切换 | 四页循环 25 轮共 100 次切换，再快速交替点击并延迟旧确认 | 最终内容与选中项一致，零重复业务事件。比较 B、C 的首访与回访延迟、P95 和卡顿帧，异常样本逐帧定位。 |
| 生命周期 | 仅切标签后单独执行一次真实退后台及恢复 | 切标签期间引擎、控制器、窗口身份稳定，无消失或表面停用，无额外 inactive、hidden、paused。真实后台与恢复仍可观察。 |
| 输入与无障碍 | 滚动到末项、侧滑、长按、输入、打开菜单、VoiceOver 遍历 | 内容和标签互不抢事件，最后一项可操作，焦点不进入透明页。 |
| 路由与遮罩 | 进入详情、侧滑取消、完成返回、打开和关闭阻塞弹窗 | 详情无残栏，取消返回仍隐藏，完成返回只恢复一次，遮罩期间无法误切标签。 |
| Duo 布局 | 对照 A、C，覆盖外屏、展开横竖屏、可用分屏位置、边切换边展开 | 同一系统状态下栏位与 A 一致，无裁切、重复留白或内容跳动。未取得 Duo 环境时单列为未测。 |
| 真实纹理 | 基础测试通过后，加一个使用项目播放器栈的常驻本地循环视频，重复切换和改尺寸 | 无额外播放器创建、重开媒体、黑帧或音频中断。检查多轮后实例数与内存是否持续增长。 |

**交付记录**　每轮保留设备与系统版本、构建命令、模式、操作序列、请求号、预期与实测、录屏时间点、日志和未测项。把可重复的点击与页面断言放进 XCUITest，把顺序、重按和过期消息放进 Dart 测试。

### 3.3 继续或回退

- **允许试接入**　常驻、无闪屏、交互、Duo 对照和纹理连续性均通过。首轮只开放给内部构建，保留原导航。
- **待验证**　缺少真机、Duo 环境或无法确认异常帧来源时，继续独立测试，相关能力保持未验证。
- **停止分层方案**　若系统栏位无法跟随 A、触摸或辅助功能无法可靠分离、需要私有视图操作、或发生错误生命周期事件，保留 Flutter 标签栏。另行评估通过公开布局信息调整 Flutter 栏位，明确记录与原生表现的差异。

## 4. 后续接入 Simple Live

各阶段独立提交，前一阶段保留可复现的验证结果。原生主标签开关默认关闭，工具链升级和导航改造分别验证。

| 顺序 | 工作内容 | 完成条件 |
| --- | --- | --- |
| 1 · 启动与通道 | 单独验证 Xcode、Flutter、插件组合并迁移 `UIScene`。使用实际引擎注册插件与通道，移除对根控制器类型的依赖，处理冷启动和场景重连。 | 保留现有 Flutter 导航时，签名安装与 LiveContainer 分别检查启动、通知、菜单、图标、状态栏、后台音频和锁屏控制。插件无重复注册。 |
| 2 · 主标签接入 | 复用 `IndexedController.setIndex` 与当前页面树。读取 `homeSort`、初始选中项及待恢复直播间。同步苹果菜单、重复点击和排序。 | 首页、关注、分类重复点击仅回顶或刷新一次。菜单选中当前标签无额外刷新。重排和冷启动后仍选对页面。 |
| 3 · 路由和布局 | 由 Flutter 路由、转场与浮层状态统一决定原生栏显隐和交互。处理 SmartDialog、底部菜单、引导与侧滑取消。替换首页、关注和分类列表中固定的底部 96 留白。 | 搜索、历史、设置、直播间和多开页无残栏。Toast 不挡交互，阻塞弹窗不穿透。横竖屏和左右换边无重复安全区。 |
| 4 · 播放与录制 | 在真实业务中覆盖进入直播间、返回、菜单跳转、全屏、展开收起、多开、录制、后台播放和音频中断。与旧导航同场景对比。 | 区分主动退出直播间和仅改变布局。布局变化不额外拉流、不误停录制，真实后台和主动离开仍遵循原有策略。 |
| 5 · 分批启用 | 先在已验证的 iOS 组合启用。保留现有玻璃和普通 Flutter 导航，其他平台不切换。单独验证 iPad、旧系统和 LiveContainer。 | 模拟通道握手失败、禁用开关和重新启动，确认只显示一套可操作的导航，页面与用户排序仍在。 |

**回归测试入口**　保留 [原有布局测试](../../simple_live_app/test/indexed_navigation_layout_test.dart)、[UI 布局测试](../../simple_live_app/test/ui/indexed_navigation_layout_test.dart) 和 [苹果菜单测试](../../simple_live_app/test/ui/apple_menu_navigation_test.dart) 对旧路径的覆盖。新增原生模式、握手失败、顺序同步、侧滑取消及弹窗阻断用例。原生容器合成、玻璃和视频连续性须由 iOS 测试覆盖。

**后续独立任务**　主标签稳定后再评估直播间原生工具栏、展开分栏比例和多开收起策略。主标签验证结果不能代替上述功能的测试。

## 5. 实施时核对的官方资料

- [Apple · Prepare for iPhone Duo](https://developer.apple.com/iphone-duo/prepare/) 与 [Raise the bar with iPhone Duo](https://developer.apple.com/videos/play/tech-talks/111462/)
- [UIKit · UITabBarController](https://developer.apple.com/documentation/uikit/uitabbarcontroller) 与 [contentLayoutGuide](https://developer.apple.com/documentation/uikit/uitabbarcontroller/contentlayoutguide)
- [Flutter · FlutterEngine](https://api.flutter.dev/ios-embedder/interface_flutter_engine.html) 与 [Flutter 3.44.7 的 FlutterViewController.mm](https://github.com/flutter/flutter/blob/3.44.7/engine/src/flutter/shell/platform/darwin/ios/framework/Source/FlutterViewController.mm)
- [Flutter · UISceneDelegate 迁移](https://docs.flutter.dev/release/breaking-changes/uiscenedelegate)
