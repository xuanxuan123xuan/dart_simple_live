# libmpv for OHOS 构建与体积优化笔记

本文件记录 **本仓库相对上游的改动、体积基线、验证方法与后续可继续优化的杠杆**，目的是让下一次优化不必从零重新取证。

上游用法见 `README.md`，此处只记录差异与量化数据。

## 0. 路径占位符

| 占位符 | 含义 | 本机取值 |
|--------|------|----------|
| `<BUILD_ROOT>` | 构建仓库在 Linux/WSL 内的工作副本 | `~/libmpv-ohos-build-20260702` |
| `<DEST>` | 产物安装前缀（`env.sh` 定义） | `<BUILD_ROOT>/libmpv/arm64-build` |
| `<LIVIFY>` | 消费方仓库根 | `D:\WorkSpaces\HarmonyProjects\LiVify` |

SDK 路径 `/sdk/linux` 由 `env.sh` 在 Linux 分支写死，`download/download-sdk.sh` 负责下载。

**不要在 `/mnt/d/...`（跨文件系统）上直接构建**：`sed -i` 之类的原地改写会失败，且 IO 极慢。工作副本必须在 WSL 原生文件系统内，改完 Windows 侧脚本后用 `tr -d '\r'` 去 CRLF 再同步进去。

## 1. 体积演进

| 阶段 | 体积 | gzip -9 | 说明 |
|------|------|---------|------|
| 上游默认配置 | 33.82 MiB | — | FFmpeg 全量注册表 |
| 第一轮：FFmpeg 白名单 | 23.66 MiB | 9.62 MiB | `scripts/ffmpeg.sh` |
| 第二轮：mpv 链接期收敛 | **19.28 MiB** | 8.38 MiB | `scripts/mpv.sh` + `scripts/libmpv.map` |

当前产物 sha256：`fc9e76fe926a3acdff01f8ecc34be6556306070371d2474890165dafb906b8a7`

> 旧产物（体积优化完成、HDR 修复前）：`af2a359d2c0b00c1b4fb8a33ef6b8d4f2378f181dcd372ea21b2d37c1593a267`

## 2. 第一轮：FFmpeg 组件白名单

`scripts/ffmpeg.sh` 从「全量注册表 + 少量 disable」改为 `--disable-everything` + 显式白名单。

根因：FFmpeg 的 decoder/demuxer/protocol 注册表是**函数指针数组**，链接器无法当死代码回收，`strip` 也帮不上忙，只能在 configure 层切断。上游配置只写了 `--disable-muxers --disable-encoders`，把 514 个 decoder、356 个 demuxer 全部链入。

改后组件数（取自构建树的 `config_components.h`，这是 ground truth）：

| 组件 | 改前 | 改后 |
|------|------|------|
| decoder | 514 | 30 |
| demuxer | 356 | 18 |
| filter | 438 | 12 |
| parser | 64 | 12 |
| bsf | 48 | 9 |
| protocol | 40 | 23 |
| muxer / encoder | 0 / 2 | 0 / 2 |

白名单的取舍依据：

- **保留 h264/hevc 软解**。虽然有 `h264_oh`/`hevc_oh` 硬解，但消费方设了 `hwdec-software-fallback=3`，硬解会话建不起来时必须有退路。代价约 1 MiB，不要为省体积砍掉。
- **保留 `mpegts`**：HLS 分片通常是 TS 封装，只开 `hls` demuxer 不够。
- **保留 rtmp 全系**：部分平台的备用线路是 RTMP。
- **filter 只留 mpv 内部做格式协商用的最小集**（`scale`/`format`/`aformat`/`aresample`/`null`/`anull`/`setpts`/`asetpts`/`volume`/`atempo`/`pan`/`fps`）。消费方没有任何 `--vf`/`--af` 自定义链，所以可以收这么紧。**如果将来上层开始用 mpv 滤镜，必须回来加白名单**，否则表现为滤镜静默不生效或起播失败。

## 3. 第二轮：mpv 链接期导出面收敛

新增 `scripts/libmpv.map`（version script），`scripts/mpv.sh` 通过 `-Dc_link_args` 追加三个链接参数。

```
-Wl,--version-script=<ROOT_DIR>/scripts/libmpv.map
-Wl,--gc-sections
-Wl,--pack-dyn-relocs=relr
```

根因：mpv 的 `meson.build` 为支持 cplugins 主动加了 `-rdynamic`（`meson.build:361-367`），导致产物全量导出 16887 个符号，其中 `mpv_*` 只有 54 个。这不只是浪费 1.4 MiB 符号表——**它让 `--gc-sections` 完全失效**，因为链接器认为任何符号都可能被 `dlsym` 命中，不敢回收。所以这两个参数必须成对使用，单独加 `--gc-sections` 几乎没有收益。

段级变化：

| 段 | 23.66 MiB | 19.28 MiB |
|----|-----------|-----------|
| `.text` | 17177208 | 15799364 |
| `.rodata` | 3214698 | 3026346 |
| `.rela.dyn` | 1160064 | 21480（+ `.relr.dyn` 13920）|
| `.dynstr` | 950991 | 12799 |
| `.data.rel.ro` | 891232 | 837864 |
| `.eh_frame` | 523276 | 319068 |
| `.dynsym` | 420384 | 14784 |
| `.hash` | 140136 | 无 |
| `.gnu.hash` | 117216 | 无 |

`--pack-dyn-relocs=relr` 的运行时支持已确认：OHOS sysroot 里的 `libc.so`、`libz.so` 自身即带 `DT_RELR`。

### 为什么没开 ICF

实测四组变体（同一批 `.o` 重链，唯一变量是链接 flag）：

| 变体 | 体积 | 相对基线 |
|------|------|----------|
| 基线 | 23.66 MiB | — |
| 只加 version-script | 22.14 MiB | −1.52 |
| 只加 `--icf=all` | 23.20 MiB | −0.46 |
| version-script + gc-sections | 19.92 MiB | −3.74 |
| **ver + gc + relr（已采纳）** | **19.29 MiB** | **−4.38** |
| ver + gc + relr + `--icf=safe` | 19.23 MiB | −4.43 |
| ver + gc + relr + `--icf=all` | 18.96 MiB | −4.70 |

`--icf=all` 多省 0.33 MiB（HAP 压缩后约 80 KB），但它的失败模式是「两个不同函数被合并到同一地址」，**符号差分查不出来**，只有运行时依赖函数指针身份比较的代码才会炸。这是静态验证的盲区，为 80 KB 下载体积不值得赌。`--icf=safe` 比不开只省 55 KB，在噪声量级，白多一个需要推理的 flag。

结论：风险预算应该花在第 6 节那些**失败模式可推理**的杠杆上。

## 4. 构建方式

完整构建（首次）：

```shell
chmod +x *.sh */*.sh
./bundle.sh          # download.sh + patch.sh + build.sh + zip
```

只重编 mpv（改了 `mpv.sh` 或 `libmpv.map` 后，最常用）：

```shell
cd <BUILD_ROOT>
./scripts/mpv.sh clean     # 改了链接参数必须 clean，见第 5 节陷阱 2
./scripts/mpv.sh build
```

只重编 FFmpeg 并让 mpv 重链（改了 `ffmpeg.sh` 后）：

```shell
./scripts/ffmpeg.sh clean && ./scripts/ffmpeg.sh build
cd libmpv/mpv/.build && ninja && ninja install
```

产物落在 `<DEST>/libmpv.so`。**`ninja` 只链接，不 strip；meson 的 `--strip` 只在 `ninja install` 阶段生效**，量体积必须在 install 之后。

## 5. 已知陷阱

**1. version script 只支持 `/* */` 注释，不支持 `//`。** 用 `//` 会让 ld.lld 报 `{ expected`，而 meson 的表现极具误导性：它把**所有链接期探测**降级成 NO（`-Wl,-z,noexecstack`、`-rdynamic`、`fork`、`ppoll`、`memrchr`、`ohaudio`），最后停在一个看起来毫不相关的错误上：

```
../meson.build:483:24: ERROR: C shared or static library 'ohaudio' not found
```

即使它没报错停下，mpv 的特性集也已经被静默改掉了。**改任何链接参数后，必须回头确认这几行探测仍是 YES**：

```shell
grep -E "noexecstack|rdynamic|\"fork\"|\"ppoll\"|\"memrchr\"|ohaudio" \
  libmpv/mpv/.build/meson-logs/meson-log.txt | tail -20
```

改前可以先单独校验 map 文件语法：

```shell
echo 'int main(void){return 0;}' > /tmp/t.c
$CC /tmp/t.c -o /tmp/t -Wl,--version-script=scripts/libmpv.map
```

**2. `-Dc_link_args` 会整体覆盖 crossfile `[built-in options]` 里的同名值**，不是追加。所以 `mpv.sh` 里必须把 crossfile 原有的 `--target=aarch64-linux-ohos -fuse-ld=lld -lc++_shared` 三项一并重复。**改 `crossfiles/*.ini` 的 `c_link_args` 时，`mpv.sh` 需同步**。另外 meson 对已配置的 build dir 改 built-in option 需要重新 configure，直接 `clean` 最省事。

**3. stripped `.so` 的字节/符号扫描不能用来回答「组件 X 是否启用」。** 内部符号本就不在 `.dynsym` 里，扫描会给出大量假阴性。上一轮据此得出「没有 h264 软解」「mpegts 缺失」两个错误结论，实际都是启用的。正确的仪器：

- FFmpeg 组件：读构建树的 `libavcodec/config_components.h`（FFmpeg 8 已把组件开关从 `config.h` 拆出来）
- 链接结果：对**未 strip** 的产物做 `llvm-nm --defined-only` 差分

**4. FFmpeg 7+ 改了 filter 符号命名**：`ff_scale_filter` → `ff_vf_scale`，`ff_aresample_filter` → `ff_af_aresample`。mbedtls TLS 后端的符号就叫 `ff_tls_protocol`（没有 `_mbedtls` 中缀）。用旧名写探针会得到假阳性的「组件丢失」。

**5. `.bss` 不占文件字节。** 当前产物 `.bss` 有 18.2 MB（FFmpeg 的 FFT 表等运行时生成），看段表做体积分析时必须排除，否则归因会被严重污染。

**6. crossfile 里已经是 `buildtype = 'release'`（`optimization=3`）。** 「忘了打 release」这条路不存在。但 meson 的 `b_ndebug` 默认 `false`，release **不会**自动定义 `NDEBUG`，所以 assert 全是活的（导入符号里有 `__assert_fail`/`backtrace`，`.rodata` 里有 196 个 `__FILE__` 字符串）。`b_ndebug=true` 是一个未实测的小杠杆。

**7. WSL 侧 `/tmp` 会在重启后清空**，探针产物要放持久目录。从 PowerShell 调 `wsl.exe` 时 `$` 变量和引号会被吞、MSYS 会改写 `/mnt/d` 路径，可靠做法是写 LF 结尾的脚本文件再执行。

## 6. 后续可继续优化的杠杆

`.text`（16.85 MiB @ 23.66 MiB 基线）按输入静态库归因，数据来自 `-Wl,-Map`，是权威归因而非符号间距估算：

| 来源 | `.text` |
|------|---------|
| libshaderc_combined.a | 4097 KiB |
| libavcodec.a | 3994 KiB |
| libharfbuzz.a | 941 KiB |
| libxml2.a | 810 KiB |
| libdovi.a | 804 KiB |
| libswscale.a | 678 KiB |
| libplacebo.a | 660 KiB |
| libmbedcrypto.a | 567 KiB |
| libavformat.a | 561 KiB |
| libfreetype.a | 448 KiB |
| libavutil.a | 393 KiB |
| libmbedtls.a | 299 KiB |
| libdav1d.a | 244 KiB |
| liblcms2.a | 222 KiB |
| libfontconfig.a | 164 KiB |
| libass.a | 158 KiB |

按性价比排序的候选（均未实测，估算值来自上表）：

| 杠杆 | 预估 | 风险 | 说明 |
|------|------|------|------|
| `libplacebo.sh` 加 `-Ddovi=disabled -Dlibdovi=disabled` | −0.9 MiB | 低 | libdovi 是 Dolby Vision RPU 解析（Rust）。直播源没有 DV。`.text` 804 KiB + `.eh_frame` 130 KiB |
| FFmpeg 再收白名单 | −1 MiB 量级 | 低 | 候选：`rtsp/rtp/sdp`（需先确认没有平台走 RTSP）、`png/mjpeg` encoder、`wmav2`、原生 `av1`（与 libdav1d 重复） |
| `mpv.sh` 加 `-Dlua=disabled` | < 0.15 MiB | 极低 | liblua 未进 `.text` 归因前 16 名，实际贡献低于 158 KiB。消费方不用 mpv 脚本 |
| FFmpeg `--enable-small` | 余量 5% 量级 | 低 | 用 `-Os` 重编 FFmpeg |
| `b_ndebug=true` | 未测 | 低 | 关掉 assert，同时去掉 `__FILE__` 字符串 |
| libplacebo 改用 glslang 直连（`-Dglslang=enabled -Dshaderc=disabled`） | 未测 | 中 | 理论上绕开 SPIRV-Tools-opt（2370 KiB）。两者互斥，见 libplacebo `src/meson.build:173` |
| 砍掉整条字幕渲染链 | −2.5 MiB | 中高 | 见下 |

**shaderc 那 4 MiB 动不了。** 消费方在 `mpv_napi.cpp` 里显式设了 `gpu-api=vulkan`，注释记录了 GL 路径在 XComponent(SURFACE) 上必然吃 `EGL_BAD_MATCH`。vulkan 后端要靠 shaderc 在运行时把 GLSL 编成 SPIR-V，这是刚需。内部细分：SPIRV-Tools-core 3515 KiB、SPIRV-Tools-opt 2370 KiB、glslang 1722 KiB、SPIRV-Tools-val 704 KiB（有重叠，合计与 4097 KiB 不对齐）。

**字幕链（libass + harfbuzz + freetype + fontconfig + fribidi + libxml2，合计约 2.5 MiB）是最大的剩余机会，但改动量大一个量级。** 消费方的弹幕走自己的 Canvas 渲染模块，mpv 的 `sub/osd_libass.c` 理论上一行都跑不到。障碍是 mpv 的 `meson.build:32` 把 libass 写成了硬依赖（`dependency('libass', version: '>= 0.12.2')`，没有 `required: false`），要砍必须 patch `meson.build` 和 `sub/` 的调用点，放进 `patches/` 目录维护。注意 libxml2 那 810 KiB 只是被 fontconfig 当 XML backend 用，砍字幕链能一并带走。

## 7. 验证方法（可复现）

改链接参数这类只影响链接阶段的改动，**不要重编，用同一批 `.o` 重链做变体对比**，这样唯一变量就是 flag，差值干净。

**取链接命令**（`build.ninja` 里 libmpv.so 的 `LINK_ARGS`，约 9.8 KB）：

```shell
cd <BUILD_ROOT>/libmpv/mpv/.build
# 从 build.ninja 提取 libmpv.so 的 build 语句与其 LINK_ARGS，拼成完整 clang 命令
```

重链时 **cwd 必须是 `.build`**，因为命令里的 `.o` 全是相对路径 `libmpv.so.p/*.o`。把 `-o libmpv.so` 改写成 `-o <变体路径>`，追加待测 flag 即可。

**四项必查**（缺一项都可能漏掉真实回归）：

1. **registry 存活差分**——对未 strip 的基线与变体做 `llvm-nm --defined-only` 取定义符号集，检查「基线有、变体没了」的项。只看变体自己有没有某符号是无意义的（可能探针名本来就写错）。本轮结果：基线 48507 → 变体 41863，38 个关键入口（h264/hevc 软解、`h264_oh` 硬解、flv/live_flv/hls/mpegts demuxer、rtmp 系协议、`ff_vf_scale`/`ff_af_aresample`、parser/bsf、`sws_scale`/`swr_convert`）零回归。
2. **导出面**——`llvm-readelf --dyn-syms`，确认 54 个 `mpv_*` 齐全，消费方实际调用的 13 个 API 一个不少。
3. **SONAME 与 DT_NEEDED**——必须与旧产物完全一致。消费方按 SONAME + `$ORIGIN` rpath 加载，SONAME 变了会 dlopen 失败；DT_NEEDED 多出或少掉系统库会在应用 namespace 里 reloc 失败，表现为 `mpv_create not found`。本轮 11 个依赖库完全一致。
4. **已 strip**——`.symtab` / `.debug_*` 为 0。

**HAP 下载体积估算**：`gzip -9 -c libmpv.so | wc -c`。消费方 `module.json5` 的 `compressNativeLibs` 若设 `true`，下载体积按这个量级走（19.28 → 8.38 MiB），代价是首次加载要解压、装机占用不变。

## 8. 未完成事项

- **实机播放回归从未做过。** 两轮改动都只验证到 ELF 层面。FFmpeg 白名单收窄的真实影响必须起播才知道，至少要覆盖：六平台起播、RTMP 拉流、HLS、硬解回退软解路径。
- `<LIVIFY>/player/src/main/cpp/third_party/libmpv/libmpv.so.bak`（33.82 MiB，第一轮前的旧产物）仍在消费方仓库里且未被 git 跟踪，实机回归通过后应删除，避免误提交。

---

## 9. 第三轮：ohcodec-copy P010 硬解修复（HDR 花屏 + crash）

### 背景

虎牙 HDR 档（`iCompatibleFlag & 16384`）输出 HEVC 10bit 流，OHCodec 回调的
`OnOutputFormatChanged` 中 `pixel_format_string = NV12_10bit`，但
`OH_MD_KEY_PIXEL_FORMAT` 仍报 `2`（NV12），源码注释明确记载此为 API 已知行为。

### 修复一：P010 格式检测（花屏）

**文件**：`libavcodec/ohdec.c`，函数 `oh_decode_wrap_sw_buffer`

**根因**：`avctx->pix_fmt` 始终被设为 NV12，`ff_get_buffer` 分配 NV12 帧后
`av_image_copy2` 按 8bit 行宽拷贝 P010 数据，颜色全错。

**修法**：在 `ff_get_buffer` 前调用已有的 `oh_decode_resolve_sw_format`，通过
`OH_AVBuffer_GetNativeBuffer` → `OH_NativeBuffer_GetConfig` 直接读硬件缓冲的真实像素格式，
覆盖 `avctx->pix_fmt` 为 `AV_PIX_FMT_P010`。

### 修复二：P010 stride 计算（SIGSEGV）

**文件**：`libavcodec/ohdec.c`，函数 `oh_decode_wrap_sw_buffer`

**根因**：OHCodec 上报的 `s->stride` 是**字节步长**（P010: `width×2`），
旧代码将其传给 `av_image_fill_linesizes(fmt, s->stride)`，该函数把参数当**像素宽**处理，
P010 再乘 2 → 行宽 `width×4`，UV 平面偏移到 `p + width×4×slice_height`，
远超 buffer 上界，必然 SIGSEGV。

**修法**：不再调 `av_image_fill_linesizes`，直接用 `s->stride` 作字节步长；
UV 平面指针 = `p + (ptrdiff_t)s->stride * s->slice_height`，符合 NV12/P010 半平面布局。

### 验证

实机 HUAWEI Mate 60 Pro (kirin9000s, OpenHarmony-6.1.1.120)，虎牙房 660000：

| 档位 | 编码 | `hwdec-current` | 出画方式 | 结果 |
|------|------|-----------------|----------|------|
| 2K HDR (14100) | HEVC 10bit | ohcodec-copy | vf-fps | 硬解 ✓，不花屏，不 crash |
| HDR(10M) (4200) | HEVC 10bit | ohcodec-copy | core-idle | 硬解 ✓ |
| 2K (14000) | HEVC 8bit | ohcodec-copy | vf-fps | 硬解 ✓（回归） |
| 超清 (2000) | H.264 8bit | ohcodec-copy | vf-fps | 硬解 ✓（回归） |

产物 sha256：`fc9e76fe926a3acdff01f8ecc34be6556306070371d2474890165dafb906b8a7`

---

## 10. Patch 同步工作流

### 为什么需要手动同步

本仓库的 `patches/` 目录存放的是对上游依赖库（ffmpeg、libplacebo 等）的 diff，
以便在全量构建时由 `patch.sh` 自动应用。但实际改代码发生在 WSL 原生文件系统的
**构建副本**里（如 `~/libmpv-ohos-build-20260702/libmpv/ffmpeg/`），
与 Windows 侧 git 仓库是独立目录——两边不自动同步。

### 每次改完源码后的提交流程

```bash
# 1. 在 WSL 里改好源码并完成编译验证

# 2. 从构建副本生成最新 diff，写回 Windows 侧 patch 文件
#    （以 ffmpeg 为例，多文件统一放进同一 patch）
git -C ~/libmpv-ohos-build-20260702/libmpv/ffmpeg diff HEAD \
    -- libavcodec/ohdec.c \
       libavutil/hwcontext_oh.c \
       libavutil/hwcontext_oh.h \
    > /mnt/d/WorkSpaces/HarmonyProjects/libmpv-ohos-build/patches/ffmpeg/support-zero-copy-hardware-decode.patch

# libplacebo（如有改动）
git -C ~/libmpv-ohos-build-20260702/libmpv/libplacebo diff HEAD \
    -- src/dispatch.c \
       src/include/libplacebo/gpu.h \
       src/include/libplacebo/vulkan.h \
       src/vulkan/gpu_pass.c src/vulkan/gpu_tex.c \
    > /mnt/d/WorkSpaces/HarmonyProjects/libmpv-ohos-build/patches/libplacebo/support-external-yuv-zero-copy.patch

# 3. 在 Windows 侧提交（PowerShell）
$r = "D:\WorkSpaces\HarmonyProjects\libmpv-ohos-build"
git -C $r add patches/
git -C $r commit -m "fix(...): ..."
```

### 关键约束

- **改动必须在 WSL 原生文件系统**（`~/...`），不能在 `/mnt/d/...` 下直接修改——
  `sed -i`、原地写入等操作在跨文件系统挂载下会失败且 IO 极慢。
- 每次修完都要**先编译验证**（`ohdec.o` 零报错、ninja 成功链接），再导出 patch。
- patch 导出时覆盖原文件，git diff 只看实质变化，不要把旧内容混入。
- 改完还要同步 `<LIVIFY>` 里的 `libmpv.so`（构建产物），并在 LiVify 仓库里单独提交。

### 验证 patch 已同步

```powershell
# 确认关键修复字符串都在 patch 里
$p = "patches\ffmpeg\support-zero-copy-hardware-decode.patch"
foreach ($k in @('oh_decode_resolve_sw_format','sw_buf: pix_fmt','OHCodec reports','ptrdiff_t')) {
    $n = (Select-String -Path $p -Pattern $k -SimpleMatch).Count
    "$k : $n"
}
```
