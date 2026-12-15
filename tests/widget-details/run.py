#!/usr/bin/env python3
"""Click official widget details in an isolated Wayland session.

Synthetic input does not supply Wayland seat serials: keyboard focus and
outside-click dismissal still require real input acceptance.
"""
import importlib.util
import os
from pathlib import Path
import re
import shutil
import subprocess
import tempfile
import threading

REPO = Path(__file__).resolve().parents[2]
spec = importlib.util.spec_from_file_location("fixture", REPO / "tests/widget-experience/run.py")
fixture = importlib.util.module_from_spec(spec)
spec.loader.exec_module(fixture)


def run(base_env=None):
    base = dict(base_env or os.environ)
    with tempfile.TemporaryDirectory(prefix="kos-details-") as directory:
        root = Path(directory)
        for name in ["config", "state", "runtime"]:
            (root / name).mkdir(mode=0o700)
        (root / "runtime" / base["WAYLAND_DISPLAY"]).symlink_to(
            Path(base["XDG_RUNTIME_DIR"]) / base["WAYLAND_DISPLAY"])
        for name in ["desktop", "Kos"]:
            (root / name).symlink_to(REPO / "shell" / name)
        (root / "shared").symlink_to(REPO / "shared")
        shutil.copy(Path(__file__).with_name("shell.qml"), root / "shell.qml")
        with fixture.Server(str(root / "platform.sock"), fixture.Platform) as server:
            threading.Thread(target=server.serve_forever, daemon=True).start()
            env = dict(base, XDG_CONFIG_HOME=str(root / "config"),
                       XDG_STATE_HOME=str(root / "state"), XDG_RUNTIME_DIR=str(root / "runtime"),
                       KOS_PLATFORM_SOCKET=str(root / "platform.sock"),
                       KOS_DATA_SOCKET=str(root / "absent.sock"), QT_QPA_PLATFORM="wayland",
                       DETAIL_QA_DIR=base.get("DETAIL_QA_DIR", ""))
            result = subprocess.run(["quickshell", "--path", str(root), "--no-color"],
                                    env=env, text=True, capture_output=True, timeout=25)
            output = result.stdout + result.stderr
            assert result.returncode == 0 and "DETAIL_QA_PASS" in output, output
            assert not re.search(
                r"DETAIL_QA_FAIL|ReferenceError|TypeError|Cannot assign|Unable to assign|Binding loop|is not a type",
                output), output
            print("PASS: detail panels, month navigation, outside dismissal and retained surfaces, drag, Bar date and lock dismissal")
            server.shutdown()


if __name__ == "__main__":
    fixture.run = run
    fixture.__file__ = __file__
    fixture.main()
