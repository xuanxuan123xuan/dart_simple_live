import contextlib
import io
import json
import os
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch

import iphone_duo


class DuoSimulatorTests(unittest.TestCase):
    def test_only_available_duo_on_supported_runtime(self):
        duo = dict(name="iPhone Duo", udid="duo", isAvailable=True)
        devices = {
            "sim.iOS-27-0": [duo],
            "sim.iOS-27-3": [dict(duo, isAvailable=False), dict(duo, name="iPhone")],
        }
        with self.assertRaises(RuntimeError):
            iphone_duo.select(devices)
        devices["sim.iOS-27-1"] = [duo]
        devices["sim.iOS-27-2-1"] = [dict(duo, udid="latest")]
        self.assertEqual(iphone_duo.select(devices), ((27, 2, 1), "latest"))
        del devices["sim.iOS-27-2-1"]
        devices["sim.iOS-27-2-iPhone19-4"] = [dict(duo, udid="specific")]
        self.assertEqual(iphone_duo.select(devices), ((27, 2, 0), "specific"))
        self.assertEqual(iphone_duo.select(devices, "27.1"), ((27, 1, 0), "duo"))

    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.root = Path(directory.name)

    def samples(self):
        for scene in ("startup", "room"):
            state = dict(supported=True, layoutKind="singlePane", loaded=scene == "room",
                         playing=scene == "room", videoWidth=640 if scene == "room" else None,
                         positionMs=1000 if scene == "room" else 0)
            (self.root / f"preview-{scene}.json").write_text(
                json.dumps(state), encoding="utf-8"
            )
            for display in ("1", "3"):
                (self.root / f"preview-{scene}-{display}.png").write_bytes(b"sample")

    def report(self):
        with patch.dict(os.environ, GITHUB_STEP_SUMMARY=""), contextlib.redirect_stdout(io.StringIO()):
            return iphone_duo.report(self.root, "fixture")

    def test_complete_run(self):
        self.samples()
        self.assertEqual(self.report(), [])
        self.assertEqual(len(json.loads((self.root / "posture.json").read_text())), 2)

    def test_partial_run_keeps_available_screenshots(self):
        self.samples()
        (self.root / "preview-room-3.png").write_bytes(b"")
        errors = self.report()
        self.assertIn("3/4", str(errors))
        page = (self.root / "report.html").read_text(encoding="utf-8")
        self.assertIn("preview-room-1.png", page)
        self.assertNotIn("preview-room-3.png", page)

    def test_playback_and_flutter_errors_fail_independently(self):
        self.samples()
        path = self.root / "preview-room.json"
        data = json.loads(path.read_text())
        data.update(positionMs=0, playing=False, videoWidth=None)
        path.write_text(json.dumps(data))
        (self.root / "flutter-errors.txt").write_text("overflow")
        errors = self.report()
        for issue in ("视频画面", "flutter-errors.txt"):
            self.assertIn(issue, str(errors))

    def test_capture_diagnostic_is_warning_when_image_exists(self):
        self.samples()
        (self.root / "preview-errors.log").write_text(
            "scene=room display=3 failed\n", encoding="utf-8"
        )
        self.assertEqual(self.report(), [])
        page = (self.root / "report.html").read_text(encoding="utf-8")
        self.assertIn("warning", page)

    def test_missing_state_or_image_diagnostic_fails(self):
        self.samples()
        (self.root / "preview-room.json").unlink()
        (self.root / "preview-room-3.png").unlink()
        (self.root / "preview-errors.log").write_text(
            "state file not found: /tmp/live-state.json\n"
            "scene=room display=3 failed\n",
            encoding="utf-8",
        )
        errors = self.report()
        self.assertIn("状态文件缺失或无效", str(errors))
        self.assertIn("3/4", str(errors))


if __name__ == "__main__":
    unittest.main()
