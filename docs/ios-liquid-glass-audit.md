# dart_simple_live iOS 材质与直播间性能整改报告

`dev` 从 `3a49309f` 到 `52c849a9`。直播间大型列表面板使用不透明主题底色，保留原生列表、播放和交互。两种多余的跨端传输已通过可重复的 Flutter 测试消除。**尚未验证 Xcode 构建、真机帧耗时和视频掉帧。**

[逐组件索引](ios-liquid-glass-sites.md)列出基准行号、调用方、层级、触发条件、处理与复测项目，包括 50 处原生面板请求。下文路径相对 `simple_live_app/`，除标明“基准”的位置外均以整改后版本为准。

## 一、现有问题与证据

初始工作区干净，HEAD 与本地跟踪引用 `origin/dev` 一致，未刷新远端。仓库内未发现额外的 AGENTS.md，沿用会话给出的提交规则和项目的 Flutter lint 配置。

| 基准代码 | 触发条件与可确认问题 | 影响与证据边界 |
|---|---|---|
| `lib/widgets/ios_native_list.dart:22,48–58` → `ios/Runner/NativeTopBar.swift:202–214` → `NativeListView.swift:87–95` | 列表默认不启用玻璃。五处入口显式传入 true 或 inPanel，非高对比度且未减少透明度时整个栈使用 UIGlassEffect。圆角单独随 glass 变成 28 点。 | 表头、搜索和整张表共享视频上方的特效。辅助设置关闭特效后形状仍在。该路径的 Flutter 透明宿主本身没有再绘制系统玻璃。 |
| `NativeListView.swift:197,524`、`NativeGlassControls.swift:210`、`NativeTopBar.swift:236,241` | 标题操作、行内更多、通用操作组和排序入口直接使用玻璃按钮，独立于整表开关。 | 普通页面也会出现玻璃按钮。播放器悬浮工具与表单操作需要不同的视觉权重。 |
| `NativePanel.swift:175,254,272,314,591`、`NativeVolume.swift:45` | 系统 sheet 和自定义 side 都额外创建了特效，关闭、提交、普通操作又分别使用玻璃。音量 popover 的静音键同样自带玻璃。 | 能确认额外的容器和按钮配置。系统实际合成层数随系统和展示状态变化。 |
| `lib/widgets/ios_glass_theme.dart:82–130`、`lib/widgets/glass/glass_surface.dart:69–79,146` | 有效原生会话改写各类按钮、标签、列表和对话框主题。Flutter 内容角色即使降至 minimal 仍会进入 GlassContainer 路径。 | 自定义样式被覆盖，重复卡片会各自构建包装器。不能把 minimal 等同于每行实时模糊。 |
| `lib/widgets/ios_top_bar.dart:496–533`、`lib/modules/live_room/player/player_controls.dart:640–647` | 既有深比较能拦截完全相同的状态。仅宽度变化也会使列表状态不同，隐藏工具条的时钟变化也会重新发送。 | 两条路径均由改前失败、改后通过的计数测试确认，详见第四节。 |

### 设计依据

**Apple 明确说明。** 导航与控件需要和内容建立层级。WWDC25 直接演示了把表格留在内容层、避免在玻璃上再叠玻璃。采用新材质时应先评估系统已经提供的外观。[HIG](https://developer.apple.com/design/human-interface-guidelines/) · [Materials](https://developer.apple.com/design/human-interface-guidelines/materials) · [Adopting Liquid Glass](https://developer.apple.com/documentation/technologyoverviews/adopting-liquid-glass) · [Meet Liquid Glass](https://developer.apple.com/videos/play/wwdc2025/219/)

**官方案例的项目解读。** Music 的封面、曲目与播放控制分层，对应直播封面、消息和播放工具。Photos 的媒体网格、TV 的内容和导航说明大幅图像可以保留自身表现。Maps 的独立地图按钮在面板展开时避开叠层，对应视频上方的独立控制。设置应用的搜索与设置项分工适合参考表单层级。这些是根据官方材料归纳的设计判断，没有把五款应用逐一跑在本地设备上。[Apple 新设计示例](https://www.apple.com/newsroom/2025/06/apple-introduces-a-delightful-and-elegant-new-software-design/) · [UIKit 与 Maps 案例](https://developer.apple.com/videos/play/wwdc2025/284/) · [iPhone 设置指南](https://support.apple.com/guide/iphone/find-settings-iph079e1fe9d/ios)

**工程判断。** 对于无需折射的视频上层列表，直接取消 effect 和采样容器。UIKit 保留手势、控件和复用。面板 12 点圆角属于项目取舍，未将其作为 Apple 规范。具体 SDK 核对入口见[调用点索引](ios-liquid-glass-sites.md#uikit-文档)。

## 二、整改结果

| 用途 | 处置 | 验收重点 |
|---|---|---|
| 我的、本地同步、WebDAV、弹幕屏蔽 | C，保留原有分组和搜索、编辑，使用页面主题底色。消除额外标题和行菜单材质。 | 输入、焦点、设备增删、取消及批选 |
| 关注标签、抖音 Cookie、同步站点、弹幕设置 | B/C，保留分组。整页取 scaffoldBackgroundColor，弹窗取 cardColor。 | 拖动、组合输入、滑块预览、键盘和确认 |
| 快捷入口、关注、历史、推荐、贡献榜、诊断 | B/C，NativeRoomList 使用平铺 UITableView，保留原位置、可用宽度、分区和事件。 | 长标题、预览、搜索、刷新、分页、实时诊断 |
| 系统菜单、短时面板、音量 | A/B，沿用 UIAlertController、UIMenu、sheet 和 popover 自带呈现。自定义侧面板、表单和辅助模式用系统实色，内部只有单项主操作使用 filled。 | 破坏性按钮保持红色，验证取消、校验和音量锚点 |
| 导航、搜索、播放控制 | A/D，保留独立的返回、搜索、切换、全屏及播放控制。NativeSearchField 没有自加玻璃，保留组合输入处理。短时提示保留单层效果和辅助设置回退。 | 亮暗视频、同屏控件、键盘及 VoiceOver |
| 关注卡片、聊天、内容网格与 Flutter 回退 | B/C，iOS 内容跳过玻璃质量订阅和渲染器，使用原有 Material、主题填充、封面和回调。 | 静态填充允许沿用原透明度，辅助模式检查不透明回退 |

### 实现边界与兼容

- `IosListPanel` 是 Flutter PopupRoute，负责遮罩、键盘、滑入、退出。减少动态效果时跳过滑动。列表通过 `simple_live/ios_top_bar/<id>` 传入 UIKit，使用一张原生表和可复用单元格。反馈、系统面板和音量各有独立通道。没有引入新的 EventChannel 或渲染依赖。
- `lib/widgets/ios_native_list.dart:48–70` 依据实际路由发送 panel，另传 grouped、background 和 accent。Swift 使用不透明 RGB，高对比度时采用系统分组背景和默认着色。grouped 决定初始化样式，样式改变才更换对应实例。旧数据缺字段时默认分组、普通背景和系统着色。列表不再将 glass 用作布局信号。
- `IosActionBar` 和单按钮默认走 plain，调用方显式标注 floating 才保留玻璃。普通亮暗主题下可传应用强调色，深色视频控制保留独立前景处理。列表数据、事件 ID、版本、输入修订号、手势和会话协议不变。Flutter 与 Runner 应一起构建，旧 Runner 无法呈现新增样式。
- 本次没有 E 类迁回 Flutter 的决定。F 类包括推荐页尾行变更、图片并发、合成压力和真机帧耗时。没有修改播放器核心、网络、存储、最低系统版本或发布工作流。

## 三、应用特色与历史

- `a9a3da6f` 引入 Flutter 玻璃依赖。对照其父提交 `d2bb3add` 的 `lib/app/app_style.dart:8–15,43–52,83–97,211–212`、`lib/app/utils.dart:834,865–908` 和 `lib/widgets/settings/settings_card.dart`。应用以 #3498db 为种子生成配色，保留明暗主题、标准密度、居中标题、8/12 点圆角和侧栏 cardColor 语义。运行时采用用户主题，不硬编码种子色。
- [历史浅色图](../assets/screenshot_light.jpg)和[历史深色图](../assets/screenshot_dark.jpg)显示平台图标、封面网格、直播间聊天和底部操作。它们是仓库资料，不能替代本轮真机前后截图。原来的贴边侧栏曾使用局部 4 点圆角，本轮保留现有悬浮安全区和交互，采用 12 点圆角。设置卡片恢复 8 点。
- 原生玻璃按钮可追到 `da995e15`，`ea224c79`、`cccdcfeb` 扩展导航与操作组。`0aea24e6` 接入带会话的确认和面板，`81c5ee12` 扩展到播放器。用其父提交 `7e3fc8eb` 的 `player_controls.dart:1258–1276,1425–1452,1487–1501` 核对 400/420 宽度、底部与侧边路径、单项直达与预览。
- `021589c1` 接入关注搜索和筛选，`ab99c06d` 引入原生分组列表、提示和外观同步，`968cc2c9`、`22771c46`、`64f3cca9` 分别覆盖账号同步、弹幕与标签管理。`12bee5f6` 扩展到直播间列表，`1478f7d7`、`4a4d5cbd`、`4f593055` 和 `3a49309f` 保留榜单、延迟推荐、输入、释放、刷新及管理行为。以上为选择性比较依据，未覆盖历史文件或回滚提交。

## 四、性能验证

Windows，Flutter 3.44.7 工具目录，使用 Flutter Widget 测试的 TopBarHost 截获通道调用。对比 `0e583f8d` 与 `55d87c1b` 的桥接实现，使用相同测试输入。计数针对指定动作产生的增量，首次挂载不在内。

| 实验 | 优化前 | 优化后 | 正确性保护 |
|---|---:|---:|---|
| 500 行列表宽度 400 → 360 → 320 → 400 | 3 次额外 apply | 0 次 | 实际宽度跟随布局，第 501 行到达后发送 1 次 |
| 锁定播放器后时钟更新 3 次 | 3 次额外通道调用 | 0 次 | 隐藏时点击无效，解锁后 1 次同步最新时间 |

`lib/widgets/ios_top_bar.dart:497–548` 不再让工具栏几何字段触发整表重发。原生表通过 `NativeTopBar.swift:413` 获取真实边界。非活动按钮组仍先发送停用，重新激活时推送最新状态，不延迟文本、滑杆或长按事件。测试覆盖锁定场景，模态覆盖还需真机复核。

`NativeListView.swift:91–165,320` 只在外观或 inset 改变时重设相关属性。新插入或重载的可见单元格与自身已绑定数据比较，避免二次配置。保留单节前缀追加插入、同节数局部重载和节数变化整表回退。真实数据到来仍需遍历构建记录。推荐列表的 more/loading/end 变化可能使追加退化为整节刷新，未冒险更换为未经 UIKit 验证的批量索引操作。

图片已有 120 项缓存、后台缩略、复用取消和异步结果路径检查。相同 URL 的并发合并收益未知。上述计数没有测到 GPU、UITableView 实际刷新次数或真实视频掉帧。

## 五、功能和兼容性验证

| 检查 | 结果 |
|---|---|
| 改前六组核心 Flutter 测试 | 55 项通过 |
| 最终 `flutter test --no-pub --reporter expanded --concurrency=6` | 1,717 项通过，包括主题、内容材质、原生桥接模拟、输入、预览、分页、排序、计时和跨平台回归 |
| `flutter analyze --no-pub lib test` | 通过，无问题 |
| `flutter analyze --no-pub` | 未通过。762 项诊断全部位于未修改的 third_party，含 file_selector_platform_interface 和 Pigeon 的缺失依赖、弃用提示。未改分析规则或第三方源码。 |
| Swift 定向语法检查 | tree-sitter-swift 0.7.4 解析五份改动文件，基准和整改后均未出现语法错误。另有 Flutter 侧源码约束测试。两者不能验证 SDK 符号、Swift 类型或 UIKit 运行行为。 |
| iOS 编译、原生集成、Instruments 和真机截图 | 当前 Windows 环境没有 Xcode 或连接的 iPhone。未执行，不宣称已达真机流畅度目标。 |
| Android、桌面及电视端 | 未改这些平台的默认材质或构建配置，未执行各端完整编译。共享 Flutter 改动由 iOS 条件、原生会话或既有回退路径限定，仍需平台冒烟。 |

## 六、修改文件

以下组合中的路径均相对 `simple_live_app/`。代码和测试共 26 个文件。

| 目录 | 文件 | 修改目的 |
|---|---|---|
| ios/Runner | NativeListView.swift | 去整表和内容按钮玻璃，按用途建表，减少重复赋值和绑定 |
| ios/Runner | NativeTopBar.swift | 读取主题色、选用列表样式、保留行内排序菜单 |
| ios/Runner | NativeGlassControls.swift | 分开普通与悬浮控件，适配强调色 |
| ios/Runner | NativePanel.swift、NativeVolume.swift | 消除额外面板特效和内部玻璃按钮，扩大静音按钮区域 |
| lib/widgets | ios_native_list.dart、ios_top_bar.dart | 发送主题、用途及分组信息，减少动作与几何变化引起的冗余发送 |
| lib/widgets | ios_controls.dart、ios_glass_theme.dart | 声明悬浮用途，取消通用内容样式覆盖 |
| lib/widgets | glass/glass_surface.dart、settings/settings_card.dart | 跳过 iOS 内容玻璃路径，恢复设置卡片圆角 |
| lib/app | utils.dart | 恢复共享弹窗和侧栏在 iOS 的普通圆角 |
| lib/modules/follow_user | follow_user_page.dart、native_follow_tags.dart | 过滤项、悬浮翻页和标签管理各自选择材质 |
| lib/modules/live_room | live_room_page.dart、player/live_listening_panel.dart、player/player_controls.dart | 分开主播信息、普通操作和真实悬浮控件 |
| lib/modules/live_room | widgets/native_room_list.dart | 直播间列表平铺，取消整表玻璃请求 |
| lib/modules/multi_room | multi_room_page.dart | 明确覆盖视频的操作组和悬浮按钮 |
| lib/modules | mine/account/account_controller.dart、settings/native_danmu_settings.dart、sync/advanced_connection/sync_server_picker_dialog.dart | 移除 Cookie、弹幕设置和站点选择中的玻璃请求 |
| test/ui | ios_glass_theme_test.dart、ios_native_tabs_test.dart | 主题、按钮、原生列表、材质约束与 500 行布局回归 |
| test/ui | ios_player_bar_test.dart、live_room_native_follow_panel_test.dart | 控制栏停用及恢复、平铺列表与预览保护 |

## 七、剩余风险和真机验收

1. **构建。** 使用仓库现有 Xcode 27.3、iOS SDK 27.3 和 Flutter 3.44.7，最低 iOS 15。核对 `.github/scripts/setup_ios_toolchain.sh` 和 `.github/workflows/build_ios_ipa.yml`。对 `3a49309f` 和 `52c849a9` 使用相同的 Release 构建及签名方式，核实 Runner 编译、原生控件可用和 iOS 26 以下回退。未改 Xcode 26.5 兼容性，未向远端推送或触发发布。
2. **对照。** 同一台 iPhone 记录型号、系统、刷新率、清晰度、直播间、网络、缓存和弹幕密度。先稳定播放 30 秒，再分别打开“更多”、切换弹幕显示、打开弹幕设置并拖动、滚动关注侧栏并长按预览、切换推荐页。底部和全屏侧栏分开测。启用多个快捷入口，单独验证单项直达。每条路径首开和连续开关分别记录，建议各重复 3 轮。
3. **性能。** 对齐点击、面板首帧、动画结束、持续滚动和关闭时间。可采集时使用 Flutter Profile 帧时间与 Instruments 的 Time Profiler、Core Animation、Allocations，记录 UI/Raster P50、P95、P99、超预算比例、CPU/GPU、内存、视频掉帧、原生视图数量和列表更新。刷新预算按实际频率计算。连续进出 10 次后检查资源释放、异常发热和预览残留。无法附加进程时仅报告实际体验，勿推算帧耗时。
4. **视觉与交互。** 用相同内容截图，对照明暗及自定义主题、高对比度、减少透明度、减少动态效果、Dynamic Type、VoiceOver。检查明暗视频背景下的标题和按钮、侧栏形状、分区标题、长文本、键盘和安全区。覆盖中文组合输入、连续搜索、取消、滑动、排序、批选、刷新、分页、切房和后台恢复。账号截图遮盖敏感字段。
5. **判定。** 普通内容没有独立实时玻璃，视频不透过大型列表，主题与入口保持，交互无回归。若卡顿仍可复现，分开追踪 UI、平台视图合成、解码和网络。任何大范围布局调整、桥接重构或迁回 Flutter 仍需另行确认。
