"""Select an actual Duo runtime and report the current-pose preview."""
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
        version = re.search(
            r"\.iOS-(\d+)-(\d+)(?:-(\d+))?(?:-iPhone\d+-\d+)?$", runtime
        )
        if not version:
            continue
        ios = tuple(int(n or 0) for n in version.groups())
        for device in entries:
            if (
                device.get("isAvailable")
                and device["name"] == "iPhone Duo"
                and ios >= (27, 1, 0)
            ):
                candidates.append((ios, device["udid"]))
    if not candidates:
        raise RuntimeError("未找到 iOS 27.1 以上的可用 iPhone Duo 模拟器")
    return max(
        candidates,
        key=lambda entry: (f"{entry[0][0]}.{entry[0][1]}" == preferred, entry),
    )


def configure(root):
    if os.environ["DUO_SOURCE"] not in ("fixture", "douyu", "huya"):
        raise ValueError("未知的直播来源")
    if not re.fullmatch(r"[0-9]{1,20}", os.environ["DUO_ROOM"]):
        raise ValueError("请提供数字房间 ID")
    data = subprocess.check_output(
        ["xcrun", "simctl", "list", "devices", "available", "-j"]
    )
    devices = json.loads(data)["devices"]
    (root / "devices.json").write_bytes(data)
    version, udid = select(devices, os.environ.get("DUO_IOS", "latest"))
    print("iPhone Duo", version, udid)
    with open(os.environ["GITHUB_ENV"], "a", encoding="utf-8") as handle:
        print(f"DUO_UDID={udid}", file=handle)


def _read_state(path):
    try:
        if not path.is_file() or path.stat().st_size == 0:
            return {}
        return json.loads(path.read_text(encoding="utf-8"))
    except (OSError, json.JSONDecodeError):
        return {}


def _diagnostics(root, scenes):
    """Classify preview diagnostics without treating every line as a failure."""
    path = root / "preview-errors.log"
    if not path.is_file():
        return [], []

    errors = []
    warnings = []
    for raw_line in path.read_text(encoding="utf-8").splitlines():
        line = raw_line.strip()
        if not line:
            continue
        state_match = re.fullmatch(r"state file not found: .*", line)
        capture_match = re.fullmatch(r"scene=(\w+) display=(\d+) failed", line)
        if state_match:
            errors.append("预览状态文件缺失，详见 preview-errors.log")
            continue
        if capture_match and capture_match.group(1) in scenes:
            image = root / f"preview-{capture_match.group(1)}-{capture_match.group(2)}.png"
            if image.is_file() and image.stat().st_size > 0:
                warnings.append(
                    f"截图命令返回诊断信息，但文件已生成，详见 preview-errors.log"
                )
            else:
                errors.append(f"{line}，详见 preview-errors.log")
            continue
        warnings.append(f"预览采集诊断信息，详见 preview-errors.log")
    return errors, warnings


def report(root, source):
    errors = []
    warnings = []
    cards = []
    states = {}
    scenes = ["startup"]
    if source == "fixture":
        scenes.append("room")
    expected_images = len(scenes) * 2
    image_count = 0

    for scene in scenes:
        state = _read_state(root / f"preview-{scene}.json")
        states[scene] = state
        if not state:
            errors.append(f"{scene} 姿态状态文件缺失或无效")
        details = html.escape(json.dumps(state, ensure_ascii=False, indent=2))
        for display in ("1", "3"):
            image = root / f"preview-{scene}-{display}.png"
            if not image.is_file() or image.stat().st_size == 0:
                continue
            image_count += 1
            label = html.escape(f"{scene} · display {display}")
            filename = html.escape(image.name)
            cards.append(
                f'<article><h2>{label}</h2><a href="{filename}">'
                f'<img src="{filename}"></a><details>'
                f'<summary>查看当前姿态与播放数据</summary>'
                f'<pre>{details}</pre></details></article>'
            )

    if image_count != expected_images:
        errors.append(f"双屏预览截图不完整，已采集 {image_count}/{expected_images}")
    if source == "fixture":
        room = states.get("room", {})
        if room and not room.get("loaded"):
            errors.append("本地直播间没有加载完成")
        if room and not (room.get("playing") and room.get("videoWidth")):
            errors.append("未检测到本地测试视频画面")
    if (root / "initialization-error.txt").exists():
        errors.append("Flutter 初始化失败，详见 initialization-error.txt")
    if (root / "flutter-errors.txt").exists():
        errors.append("Flutter 报告组件或布局异常，详见 flutter-errors.txt")
    diagnostic_errors, diagnostic_warnings = _diagnostics(root, scenes)
    errors.extend(diagnostic_errors)
    warnings.extend(diagnostic_warnings)

    (root / "posture.json").write_text(
        json.dumps(states, ensure_ascii=False, indent=2), encoding="utf-8"
    )
    summary = [
        f"## iPhone Duo · {source} · {image_count}/{expected_images} 双屏预览",
        "GitHub Actions 只采集当前系统姿态，不自动切换开合、旋转或帐篷姿态。",
        "Device Hub 手动姿态验证请按适配文档中的矩阵执行。",
    ]
    if (root / "rotation.mp4").is_file():
        summary.append("录屏见 rotation.mp4。")
    summary += ["- error: " + issue for issue in errors]
    summary += ["- warning: " + warning for warning in warnings]
    if not errors and not warnings:
        summary.append("- 当前姿态预览采集完成。")

    page = """<!doctype html><html lang="zh"><meta charset="utf-8">
    <meta name="viewport" content="width=device-width,initial-scale=1">
    <title>iPhone Duo · Simple Live</title><style>
    body{background:#121721;color:#eff2fa;font:16px system-ui;margin:4%}
    main{display:grid;grid-template-columns:repeat(auto-fit,minmax(min(100%,340px),1fr));gap:18px}
    article{background:#20293b;border-radius:16px;padding:18px;min-width:0}
    img{width:100%;height:460px;object-fit:contain}pre{white-space:pre-wrap}
    summary{cursor:pointer;color:#94d8f9}h2{font-size:18px}</style>"""
    page += "<pre>" + html.escape("\n".join(summary)) + "</pre><main>"
    page += "".join(cards) + "</main></html>"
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
