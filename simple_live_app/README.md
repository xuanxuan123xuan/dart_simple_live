# simple_live_app

Simple Live 的 Flutter 客户端，支持 Android、iOS、Windows、macOS、Linux，以及本分支维护的 HarmonyOS NEXT 端口。

当前开发版为 `26.4.X`，具体版本和 Flutter 最低要求见 [pubspec.yaml](pubspec.yaml)。全平台发布 workflow 使用 Flutter 3.44.7。

## 目录

- `lib/modules/live_room`：单直播间、全屏、小窗和播放控制。
- `lib/modules/multi_room`：2～4 路多开、布局、聊天区、暂停/音频控制和自适应画质。
- `lib/services`：常亮锁、系统栏、内存监控及其他应用级服务。
- `ohos`：HarmonyOS NEXT 工程与 ArkTS 原生插件。
- `tool`：版本同步及鸿蒙构建脚本。

## 开发检查

```bash
dart analyze lib test
flutter test
dart run tool/app_version.dart check
```

测试分类与定向运行示例见 [测试说明](test/README.md)。

## 版本号

只修改 `pubspec.yaml` 中的 `version`，然后执行：

```bash
dart run tool/app_version.dart sync
```

该命令会同步 Flutter 生成常量与鸿蒙版本配置。构建号必须满足 `major × 1000 + minor × 100 + patch`（major 为两位年份，minor 为季度取值 1～4，patch 取值 0～99）。

更多平台功能、构建方式和使用说明见仓库根目录 [README](../README.md)。
