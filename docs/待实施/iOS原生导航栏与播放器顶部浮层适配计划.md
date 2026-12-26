# iOS 原生导航栏与播放器顶部浮层适配计划

**状态**　2026-12-26 已接入页面导航栏和播放器顶部浮层，Flutter 自动化通过，Runner 编译和设备验收待完成。实验开关保留默认关闭。

[Flutter 整栏组件](../../simple_live_app/lib/widgets/ios_top_bar.dart)与 [UIKit 实现](../../simple_live_app/ios/Runner/NativeTopBar.swift)沿用原生标签栏的握手会话。每条栏使用独立平台视图。Flutter 等待首次尺寸确认，失败时恢复该位置的完整 Flutter 控件。搜索和平台选择器已合并到同一视图，取消旧的独立平台视图注册。

开启「设置 → 主页设置 → iOS 原生标签栏（实验性）」后，现有页面顶部的返回键、标题、操作按钮和背景整条采用系统原生样式。全屏直播和多开同屏的顶部浮层也在范围内。用户每次点击或侧滑最多执行一次返回，切换布局后仍能继续观看和操作。

## 1. 范围与分工

沿用[单引擎接入计划](./iOS原生标签栏与iPhone-Duo单引擎验证计划.md)中的 Flutter 根控制器和页面树。早期计划只覆盖 iPhone，当前 [NativeTabsBridge.swift](../../simple_live_app/ios/Runner/NativeTabsBridge.swift) 已允许 iOS 26 及以上的 iPhone 和 iPad，本轮按当前代码覆盖两类设备。

| 所属层 | 负责的内容 |
| --- | --- |
| UIKit 导航外壳 | 系统标签栏、整条页面导航栏、播放器顶部浮层。显示标题、图标、菜单、选中与禁用状态，报告实际尺寸，发送用户操作。 |
| Flutter / GetX | 唯一的页面栈。决定当前页面、标签、返回行为、搜索条件、播放状态、浮层显隐和业务操作。 |
| Flutter 回退界面 | 实验关闭、系统不支持或原生组件不可用时，恢复相应位置原有控件和布局。 |

保留原有开关和默认关闭策略。沿用项目现有 UIKit 桥接方式，不新增 SwiftUI 页面栈、第二个 Flutter 引擎或全局侧滑识别器。播放器底部控制条、侧边锁定键、弹幕和页面正文继续由 Flutter 管理。Android、桌面端及其他客户端沿用原实现。

## 2. P0 · 逐页替换与去重

**同一位置只保留一套可见、可点击、可被 VoiceOver 读到的控件。** 原生栏接管后，Flutter 只负责安排该区域的位置和尺寸，撤下旧栏的背景、默认返回键、标题和操作按钮。切换失败时按整条栏恢复，避免两层玻璃、两个输入框或两次触发。

| 页面 | 现有实现与重叠风险 | 本轮处理 |
| --- | --- | --- |
| 首页、分类 | [首页](../../simple_live_app/lib/modules/home/home_page.dart)和[平台选择器](../../simple_live_app/lib/widgets/glass/site_glass_tab_bar.dart)已有原生分支 | 将平台选择器和首页搜索按钮整合到原生栏，保留平台顺序、选中状态及窄屏布局。根标签页不加返回键。 |
| 关注 | [关注页](../../simple_live_app/lib/modules/follow_user/follow_user_page.dart)自绘玻璃背景，操作随模式变化 | 同步搜索、筛选、多选、批量操作、更多及可用时的同屏入口。选择数量和禁用状态由现有控制器提供。 |
| 我的 | 页面以个人信息区域开头 | 保留现有首屏，不额外插入空导航栏。进入下级页面后使用原生栏。 |
| 设置、历史、分类详情、录制、账号、同步等 | Flutter AppBar 可隐式生成返回键，部分页面另有菜单或状态按钮 | 统一接入普通导航栏，保留清空、编辑、保存等页面操作及其确认流程。逐页核对加载、空白和失败分支。 |
| 聚合搜索、站点搜索 | [SearchToolbar](../../simple_live_app/lib/modules/search/search_toolbar.dart) 在 Flutter 玻璃外壳内嵌入原生输入框 | 整合返回、房间/主播切换、输入、提交和站点标识。复用 [NativeSearchField](../../simple_live_app/ios/Runner/NativeSearchField.swift) 的输入同步逻辑，保留中文组词、焦点、键盘提交和引导定位。 |
| 网页登录 | 部分 AppBar 下沿有加载进度，快手退出前还需清理会话 | 保留进度、刷新、保存和完成验证。进度只显示一次，退出仍经过页面拦截。 |
| [普通直播间](../../simple_live_app/lib/modules/live_room/live_room_page.dart) | 竖屏、横屏、书本模式及加载失败时有不同标题布局 | 接管返回、房间标题和更多。按当前视频区和侧栏布局放置控件，进入全屏后撤下普通导航栏。 |
| [全屏直播](../../simple_live_app/lib/modules/live_room/player/player_controls.dart) | 顶部浮层与播放器手势区重合 | 原生化退出、标题与主播名、截图、快捷入口、多开、画中画和设置。保留各入口的显示条件，锁定或隐藏后立即停止接收触摸。 |
| [多开同屏](../../simple_live_app/lib/modules/multi_room/multi_room_page.dart) | 顶部包含聚焦状态、房间数量、画质与带宽信息，多项操作受布局限制 | 保留转单间、加房、布局切换、全部暂停或继续、静音和刷新。复用[现有控制器](../../simple_live_app/lib/modules/multi_room/multi_room_controller.dart)的点击显隐与 8 秒自动隐藏，不增加原生计时器。 |

### 返回规则

原生端只发送返回意图。Flutter 先检查页面和当前模式，再执行对应处理。原生按钮和侧滑共用同一套退出条件。侧滑无法安全处理的状态应禁止直接退页，保留可见的返回操作。

| 当前状态 | 一次返回的结果 | 必须避免 |
| --- | --- | --- |
| 普通二级页面 | 通过当前 Navigator 的 `maybePop` 或页面既有退出处理返回一层 | 统一执行无条件 `Get.back()`，绕过拦截器 |
| [快手网页登录](../../simple_live_app/lib/modules/mine/account/kuaishou/web_login_page.dart) | 等待 `prepareToClose` 允许退出，未通过时停留 | 重复清理、与自动保存同时退两层 |
| 全屏或播放器小窗 | 先退出当前播放窗口模式，保留直播间 | 直接关闭直播间或同时触发页面返回 |
| 普通直播间 | 沿用原退出流程，取消离开时自动画中画，退页后按现有生命周期释放播放器 | 侧滑取消时提前释放，或普通返回意外进入画中画 |
| 多开聚焦中 | 调用 `exitFocus()` 恢复聚焦前布局，继续留在多开页 | 侧滑绕过聚焦状态直接退出 |
| 多开未聚焦 | 退出多开页一次 | 同一次点击同时触发画面显隐或再次退页 |
| 弹窗、菜单、引导或加载遮罩正在阻断交互 | 由最上层界面处理或拦截，底下的导航控件不响应 | 点击穿透、切换标签、关闭底层页面 |

## 3. P1 · 状态同步、布局与回退

### 接入方式

建议在页面已有导航区域嵌入 UIKit 导航栏，在播放器原有顶部浮层位置嵌入原生操作栏。先用普通页和全屏播放器分别验证转场与视频叠加，再批量接入。原生视图只占当前栏的实际范围。

1. **判断可用性。** 复用 [IosNativeTabs](../../simple_live_app/lib/modules/indexed/ios_native_tabs.dart) 的实验开关、会话、握手和失败处理。将原生能力变化通知已打开的页面。底部标签栏在二级页面隐藏时，顶部导航栏仍可使用。
2. **按页面更新。** 建议用会话标识、页面实例标识和递增版本区分事件。只同步发生变化的标题、操作状态、可见性和布局。离开页面后忽略迟到的点击与布局回调，同一页面重复入栈时分别处理。
3. **防止重复操作。** 返回处理中拒绝重复请求，等待异步清理后再次检查当前路由。侧滑进行中暂停按钮事件，取消后恢复原页，完成后只激活目标页。先用项目实际 GetX 路由验证手势，不全局修改转场配置。
4. **避免遮挡和误触。** 沿用现有弹窗、引导和加载遮罩判断，普通 Toast 不阻断导航。播放器顶部浮层显示时，按钮点击不触发画面手势。隐藏或锁定时同步撤销点击和无障碍焦点，保留侧边解锁入口。
5. **处理恢复与故障。** 前后台切换、窗口重挂或旋转后重新核对当前路由、布局及显隐。单条顶部栏创建失败时回退该区域，原生导航会话失效或开关关闭时撤销相关原生视图和监听。保留当前标签、滚动位置、搜索文本和播放实例。

### 布局与外观

- **安全区只计算一次。** 普通页面按实际栏高安排正文。搜索页同步调整结果区顶部留白，避免原有固定间距与新栏高累加。播放器栏覆盖在视频上，不挤压视频。底部和侧边继续使用 [IndexedNavigationLayout](../../simple_live_app/lib/modules/indexed/indexed_navigation_layout.dart)。
- **适配设备变化。** 验证 iPhone 横竖屏、iPad 分屏和 [Duo 书本模式](../iPhoneDuo书本模式适配方案.md)。复用现有姿态和分区信息，保证按钮避开铰链和系统遮挡。姿态变化后丢弃旧尺寸，保持播放和当前页面。
- **窄屏优先保留返回和关键动作。** 长标题允许截断，放不下的次要操作可收入更多菜单。核对深浅色、系统字号、图标可读性、VoiceOver 标签和焦点顺序。
- **更新[实验开关说明](../../simple_live_app/lib/modules/settings/indexed_settings/indexed_settings_page.dart)。** 说明覆盖系统标签栏、顶部导航、搜索和播放器顶部操作，并提示不可用时自动恢复 Flutter 界面。

## 4. 实施顺序

| 步骤 | 交付内容 | 完成标志 |
| --- | --- | --- |
| 1. 建立基线 | 盘点 AppBar、自绘栏、隐式返回键、现有原生控件与特殊路由，补充当前行为测试 | 开关关闭时的页面、返回、播放和搜索行为可复测 |
| 2. 验证公共组件 | 接入普通二级页和全屏播放器，打通原生显示、事件、显隐、尺寸与回退 | 普通栏和覆盖式栏都能独立切换，失败时仍可返回，触摸不穿透 |
| 3. 覆盖全部入口 | 依照第 2 节迁移根页面、二级页、搜索、登录、直播间和多开 | 逐页核对按钮、状态及返回规则，旧控件只在回退时出现 |
| 4. 完成 P1 联调 | 检查侧滑、恢复、遮罩、尺寸和无障碍，更新设置说明并运行回归 | 记录自动化和设备验收结果，未验证的平台单独列出 |

## 5. 验收与回退清单

### Flutter 自动化

在 Windows 上运行 `simple_live_app` 的 Flutter 测试。改动前下列基线 22 项通过。改动后运行完整 `test/ui` 和下列相关测试，共 258 项通过。改动涉及的 Dart 文件静态分析通过。通道测试模拟 UIKit 回执，播放测试使用替代视频视图，未运行真实 iOS 渲染、键盘及媒体后端。

```sh
flutter test test/ui/ios_native_tabs_test.dart test/ui/indexed_navigation_layout_test.dart test/ui/search_toolbar_test.dart
flutter test test/playback/player_controls_auto_hide_test.dart test/playback/player_control_interaction_test.dart test/iphone_duo_book_layout_test.dart

# 本次扩大回归的完整命令
flutter test --no-pub --reporter expanded test/ui test/playback/player_controls_auto_hide_test.dart test/playback/player_control_interaction_test.dart test/iphone_duo_book_layout_test.dart test/iphone_duo_native_tabs_contract_test.dart test/accounts/kuaishou_web_login_controller_test.dart test/features/search_list_controller_test.dart test/features/search_aggregate_controller_test.dart test/features/search_aggregate_error_presentation_test.dart test/features/search_platform_visibility_test.dart test/history_management_test.dart test/features/follow_pin_test.dart test/recording/recordings_page_test.dart test/playback/multi_room/multi_room_tile_gesture_surface_test.dart test/playback/multi_room/multi_room_tile_controls_visibility_test.dart
```

- [x] 模拟握手超时、创建失败、旧会话回调、乱序确认、运行中关闭和恢复，检查同一位置只有一套可操作控件。
- [x] 使用实际 GetX 页面路由覆盖连续返回、侧滑完成与取消、弹窗拦截、登录清理和页面销毁后的迟到事件。
- [x] 覆盖搜索模式切换与提交、全屏退出、普通退房、多开退出聚焦、8 秒隐藏及锁定状态。

### iOS 正式应用

- [ ] 使用项目 iOS 工具链编译 Runner。在 iPhone 和 iPad 上检查实验开关开启、关闭、首次启动与恢复。低于 iOS 26 的系统保持原界面。
- [ ] 从首页进入搜索、站点结果、直播间，再逐级返回。确认无双栏、双输入框、重复搜索、内容跳动或错误焦点。检查中文输入、清空、保存和刷新。
- [ ] 全屏时截图、打开快捷入口和设置，检查按钮只触发一次。锁定、解锁、自动隐藏后验证画面手势。先退全屏再退直播间，观察播放释放与画中画行为。
- [ ] 多开时切换布局、聚焦并返回，确认恢复原布局。等待浮层消失后点击画面能重新唤出，刷新与暂停状态正确。
- [ ] 旋转、分屏、切换 Duo 姿态及应用回到前台后，无残留栏、空白占位或不可点击区域。验证 VoiceOver、深浅色及大字号。
- [ ] 关闭实验功能后无需重建页面栈即可恢复 Flutter 路径。抽查 Android 和桌面端的原有导航与播放行为。

**回退判据**　出现重复返回、遮挡、无法解锁、误退直播间或播放实例被意外重建时，保留原生功能默认关闭，使用现有开关恢复 Flutter 路径。记录设备、系统版本、当前页面、操作顺序和复现结果，修复后重验对应场景。
