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
        scenes = [
            "cover-home", "open-home", "open-room", "portrait", "portrait-more",
            "portrait-keyboard", "portrait-fullscreen", "landscape-fullscreen",
            "landscape", "landscape-more", "angle-45", "angle-60", "angle-90",
            "angle-120", "angle-150", "open-return", "cover-return",
        ]
        for index, name in enumerate(scenes, 1):
            layout = "singlePane"
            if "portrait" in name or "angle" in name:
                layout = "verticalBook"
            elif "landscape" in name:
                layout = "horizontalSplit"
            state = dict(supported=True, layoutKind=layout, loaded=index > 2,
                         keyboard=270 if "keyboard" in name else 0,
                         fullscreen="fullscreen" in name, playing=index > 2,
                         videoWidth=640, positionMs=index * 1000)
            path = self.root / f"{index:02}-{name}.json"
            path.write_text(json.dumps(state), encoding="utf-8")
            path.with_suffix(".png").write_bytes(b"sample")

    def report(self):
        with patch.dict(os.environ, GITHUB_STEP_SUMMARY=""), contextlib.redirect_stdout(io.StringIO()):
            return iphone_duo.report(self.root, "fixture")

    def test_complete_run(self):
        self.samples()
        self.assertEqual(self.report(), [])
        self.assertEqual(len(json.loads((self.root / "posture.json").read_text())), 17)

    def test_partial_run_keeps_available_screenshots(self):
        self.samples()
        (self.root / "09-landscape.png").write_bytes(b"")
        errors = self.report()
        self.assertIn("16/17", str(errors))
        self.assertIn("horizontalSplit", str(errors))
        page = (self.root / "report.html").read_text(encoding="utf-8")
        self.assertIn("04-portrait.png", page)
        self.assertNotIn("09-landscape.png", page)

    def test_playback_reset_keyboard_and_flutter_errors_fail_independently(self):
        self.samples()
        path = self.root / "06-portrait-keyboard.json"
        data = json.loads(path.read_text())
        data.update(positionMs=0, keyboard=0)
        path.write_text(json.dumps(data))
        (self.root / "flutter-errors.txt").write_text("overflow")
        errors = self.report()
        for issue in ("回退", "键盘", "flutter-errors.txt"):
            self.assertIn(issue, str(errors))


if __name__ == "__main__":
    unittest.main()
