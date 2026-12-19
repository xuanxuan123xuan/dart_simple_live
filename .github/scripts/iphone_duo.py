"""Select an actual Duo runtime and report the layout observed by Flutter."""
import html
import json
import os
from pathlib import Path
import re
import subprocess
import sys


def select(devices, preferred="latest"):
    candidates = []
    for runtime, entries in devices.items():
        version = re.search(r"\.iOS-(\d+)-(\d+)(?:-(\d+))?(?:-iPhone\d+-\d+)?$", runtime)
        if not version:
            continue
        ios = tuple(int(n or 0) for n in version.groups())
        for device in entries:
            if (device.get("isAvailable") and device["name"] == "iPhone Duo"
                    and ios >= (27, 1, 0)):
                candidates.append((ios, device["udid"]))
    if not candidates:
        raise RuntimeError("未找到 iOS 27.1 以上的可用 iPhone Duo 模拟器")
    return max(candidates, key=lambda entry: (
        f"{entry[0][0]}.{entry[0][1]}" == preferred, entry))


def configure(root):
    if os.environ["DUO_SOURCE"] not in ("fixture", "douyu", "huya"):
        raise ValueError("未知的直播来源")
    if not re.fullmatch(r"[0-9]{1,20}", os.environ["DUO_ROOM"]):
        raise ValueError("请提供数字房间 ID")
    data = subprocess.check_output(["xcrun", "simctl", "list", "devices", "available", "-j"])
    devices = json.loads(data)["devices"]
    (root / "devices.json").write_bytes(data)
    version, udid = select(devices, os.environ.get("DUO_IOS", "latest"))
    print("iPhone Duo", version, udid)
    with open(os.environ["GITHUB_ENV"], "a", encoding="utf-8") as handle:
        print(f"DUO_UDID={udid}", file=handle)


def report(root, source):
    rows = {}
    errors = []
    cards = []
    xctest_log = (root / "xctest.log").read_text(encoding="utf-8") \
        if (root / "xctest.log").exists() else ""
    hinge_skipped = "Duo hinge angle automation is disabled" in xctest_log
    for path in sorted(root.glob("[0-9][0-9]-*.json")):
        image = path.with_suffix(".png")
        if not image.is_file() or image.stat().st_size == 0:
            continue
        state = json.loads(path.read_text(encoding="utf-8"))
        rows[path.stem] = state
        label = html.escape(path.stem)
        filename = html.escape(image.name)
        details = html.escape(json.dumps(state, ensure_ascii=False, indent=2))
        cards.append(f'<article><h2>{label}</h2><a href="{filename}">'
                     f'<img src="{filename}"></a><details><summary>查看姿态与播放数据</summary>'
                     f'<pre>{details}</pre></details></article>')
    for line in xctest_log.splitlines():
        match = re.match(r"Duo ([a-z0-9-]+) captured$", line)
        if not match:
            continue
        image = root / f"{match.group(1)}.png"
        if not image.is_file():
            continue
        filename = html.escape(image.name)
        cards.append(f'<article><h2>{html.escape(match.group(1))}</h2>'
                     f'<a href="{filename}"><img src="{filename}"></a>'
                     '<p>来自 XCUITest 附件，当前没有对应的姿态状态 JSON。</p></article>')
    if hinge_skipped:
        errors.append("当前模拟器未开放 hinge angle 控制，原生姿态切换未执行")
    else:
        if len(rows) != 17:
            errors.append(f"截图不完整，已采集 {len(rows)}/17")
        for name, row in rows.items():
            if not row.get("supported"):
                errors.append(f"{name} 未收到原生分区信息")
            if "home" not in name and not row.get("loaded"):
                errors.append(f"{name} 直播间没有加载完成")
            if "fullscreen" in name and not row.get("fullscreen"):
                errors.append(f"{name} 没有进入全屏")
            if "keyboard" in name and not row.get("keyboard"):
                errors.append(f"{name} 未检测到软件键盘")
            if ("cover" in name or "open" in name) and row.get("layoutKind") != "singlePane":
                errors.append(f"{name} 未回到单屏")
        modes = {row["layoutKind"] for name, row in rows.items()
                 if name in ("04-portrait", "09-landscape")}
        for kind in sorted({"verticalBook", "horizontalSplit"} - modes):
            errors.append(f"90° 旋转测试未观察到 {kind}，请核对系统分区与旋转方向")
        playback = [row for name, row in rows.items() if "home" not in name]
        if not any(row.get("playing") and row.get("videoWidth") for row in playback):
            errors.append("未检测到视频画面")
        if source == "fixture":
            positions = [row.get("positionMs") or 0 for row in playback]
            if not positions or positions[-1] <= positions[0]:
                errors.append("测试视频进度没有前进")
            if any(b + 500 < a for a, b in zip(positions, positions[1:])):
                errors.append("切换姿态后测试视频进度回退")
    if (root / "flutter-errors.txt").exists():
        errors.append("Flutter 报告组件或布局异常，详见 flutter-errors.txt")
    (root / "posture.json").write_text(json.dumps(rows, ensure_ascii=False, indent=2), encoding="utf-8")
    summary = [f"## iPhone Duo · {source} · {len(rows)}/{'0' if hinge_skipped else '17'}",
               "姿态按原生分区记录。角度测试无法独立证明帐篷模式。"]
    if hinge_skipped:
        summary.append("当前 Runner 不支持设置模拟铰链角度，已保留启动截图并跳过姿态断言。")
    if (root / "rotation.mp4").is_file():
        summary.append("录屏见 rotation.mp4，切换显示屏可能导致录屏中断。")
    else:
        summary.append("本次未收到录屏。")
    summary += ["- " + issue for issue in errors] or ["- 自动检查通过，请打开 report.html 检查画面。"]
    page = """<!doctype html><html lang="zh"><meta charset="utf-8">
    <meta name="viewport" content="width=device-width,initial-scale=1">
    <title>iPhone Duo · Simple Live</title><style>
    body{background:#121721;color:#eff2fa;font:16px system-ui;margin:4%}
    main{display:grid;grid-template-columns:repeat(auto-fit,minmax(min(100%,340px),1fr));gap:18px}
    article{background:#20293b;border-radius:16px;padding:18px;min-width:0}
    img{width:100%;height:460px;object-fit:contain}pre{white-space:pre-wrap}
    summary{cursor:pointer;color:#94d8f9}h2{font-size:18px}</style>"""
    page += "<pre>" + html.escape("\n".join(summary)) + "</pre><main>" + "".join(cards) + "</main></html>"
    (root / "report.html").write_text(page, encoding="utf-8")
    if os.environ.get("GITHUB_STEP_SUMMARY"):
        with open(os.environ["GITHUB_STEP_SUMMARY"], "a", encoding="utf-8") as handle:
            print("\n".join(summary), file=handle)
    print("\n".join(summary))
    return errors


if __name__ == "__main__":
    directory = Path(os.environ["REPORT"])
    directory.mkdir(parents=True, exist_ok=True)
    if sys.argv[1] == "select":
        configure(directory)
    else:
        sys.exit(bool(report(directory, os.environ["DUO_SOURCE"])))
