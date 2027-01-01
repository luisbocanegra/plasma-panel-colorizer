import os
from pathlib import Path
import signal
import subprocess
import tempfile
import time
import unittest


TOOLS = Path(__file__).resolve().parents[1] / "package/contents/ui/tools"
MONITOR = TOOLS / "gdbus_get_signal.sh"

FAKE_GDBUS = """#!/usr/bin/env python3
import os
from pathlib import Path
import signal
import sys
import time

def terminate(*args):
    Path(os.environ["FAKE_GDBUS_STOPPED"]).touch()
    os._exit(0)

signal.signal(signal.SIGTERM, terminate)
name = sys.argv[-1]
print(f"The name {name} does not have an owner", flush=True)
scenario = os.environ["FAKE_GDBUS_SCENARIO"]
Path(os.environ["FAKE_GDBUS_READY"]).touch()
if scenario == "delayed":
    registration = Path(os.environ["FAKE_GDBUS_REGISTER"])
    while not registration.exists():
        time.sleep(0.01)
if scenario != "no-owner":
    print(f"The name {name} is owned by :1.23", flush=True)
if scenario in ("signal", "delayed"):
    print(f"/preset: {name}.preset_changed ('Özel \\033[31m preset',)", flush=True)
elif scenario == "exit":
    print(f"The name {name} does not have an owner", flush=True)
signal.pause()
"""


class SignalMonitorTests(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.directory = Path(directory.name)
        fake_gdbus = self.directory / "gdbus"
        fake_gdbus.write_text(FAKE_GDBUS)
        fake_gdbus.chmod(0o700)

    def start_monitor(self, name, scenario, *options):
        env = os.environ.copy()
        env["XDG_RUNTIME_DIR"] = str(self.directory)
        env["DBUS_SESSION_BUS_ADDRESS"] = "unix:path=" + str(self.directory / "no-bus")
        env["PATH"] = str(self.directory) + os.pathsep + env["PATH"]
        env["FAKE_GDBUS_SCENARIO"] = scenario
        env["PYTHONIOENCODING"] = "utf-8"
        env["FAKE_GDBUS_READY"] = str(self.directory / (name + ".ready"))
        env["FAKE_GDBUS_STOPPED"] = str(self.directory / (name + ".stopped"))
        env["FAKE_GDBUS_REGISTER"] = str(self.directory / (name + ".register"))
        monitor = subprocess.Popen(
            [str(MONITOR), "session", name, name, "preset", "preset_changed", *options],
            env=env,
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            start_new_session=True,
            encoding="utf-8",
        )
        self.addCleanup(self.stop_monitor, monitor)
        return monitor

    @staticmethod
    def stop_monitor(monitor):
        try:
            monitor.communicate(timeout=0.1)
            return
        except subprocess.TimeoutExpired:
            # The fake child keeps the test group's pipe open until it exits.
            pass
        try:
            os.killpg(monitor.pid, signal.SIGKILL)
        except ProcessLookupError:
            pass
        monitor.communicate(timeout=2)

    def assert_ready(self, name):
        ready = self.directory / (name + ".ready")
        deadline = time.monotonic() + 2
        while not ready.exists() and time.monotonic() < deadline:
            time.sleep(0.01)
        self.assertTrue(ready.exists())

    def test_matching_signal_still_returns_original_message(self):
        name = "org.example.First"
        monitor = self.start_monitor(name, "signal")
        stdout, stderr = monitor.communicate(timeout=2)
        self.assertEqual(monitor.returncode, 0, stderr)
        self.assertEqual(stdout, f"/preset: {name}.preset_changed ('Özel \033[31m preset',)\n")
        self.assertTrue((self.directory / (name + ".stopped")).exists())

    def test_losing_owner_reaps_only_its_own_monitor(self):
        other = "org.example.Other"
        other_monitor = self.start_monitor(other, "wait")
        self.assert_ready(other)

        name = "org.example.First"
        monitor = self.start_monitor(name, "exit")
        stdout, stderr = monitor.communicate(timeout=2)
        self.assertEqual(monitor.returncode, 2, stderr)
        self.assertEqual(stdout, "")
        self.assertTrue((self.directory / (name + ".stopped")).exists())
        self.assertIsNone(other_monitor.poll())
        self.assertFalse((self.directory / (other + ".stopped")).exists())

    def test_required_owner_disappears_before_monitor_attaches(self):
        name = "org.example.First"
        monitor = self.start_monitor(name, "no-owner", "--require-owner")
        stdout, stderr = monitor.communicate(timeout=2)
        self.assertEqual(monitor.returncode, 2, stderr)
        self.assertEqual(stdout, "")
        self.assertTrue((self.directory / (name + ".stopped")).exists())

    def request_stop(self, token):
        return subprocess.run(
            [str(MONITOR), "--stop", token],
            env={**os.environ, "XDG_RUNTIME_DIR": str(self.directory)},
            capture_output=True,
            timeout=2,
        )

    def test_stop_does_not_wait_for_a_reader_or_recreate_a_missing_pipe(self):
        pipe = self.directory / "panel-colorizer-early"
        os.mkfifo(pipe)
        self.assertNotEqual(self.request_stop("early").returncode, 0)
        pipe.unlink()
        self.assertNotEqual(self.request_stop("early").returncode, 0)
        self.assertFalse(pipe.exists())

    def test_stop_only_reaps_the_requested_fallback_listener(self):
        first = self.start_monitor("org.example.First", "no-owner", "--control", "first")
        other = self.start_monitor("org.example.Other", "no-owner", "--control", "other")
        self.assert_ready("org.example.First")
        self.assert_ready("org.example.Other")
        for token, child in (("first", first), ("other", other)):
            result = self.request_stop(token)
            self.assertEqual(result.returncode, 0, result.stderr)
            stdout, stderr = child.communicate(timeout=2)
            self.assertEqual(child.returncode, 2, stderr)
            self.assertEqual(stdout, "")
            self.assertFalse((self.directory / ("panel-colorizer-" + token)).exists())
            if child is first:
                self.assertIsNone(other.poll())
        for name in ("First", "Other"):
            self.assertTrue((self.directory / ("org.example." + name + ".stopped")).exists())

    def test_fallback_accepts_a_delayed_first_owner(self):
        name = "org.example.First"
        monitor = self.start_monitor(name, "delayed", "--control", "late")
        self.assert_ready(name)
        self.assertIsNone(monitor.poll())
        (self.directory / (name + ".register")).touch()
        stdout, stderr = monitor.communicate(timeout=2)
        self.assertEqual(monitor.returncode, 0, stderr)
        self.assertIn(f"/preset: {name}.preset_changed", stdout)
        self.assertTrue((self.directory / (name + ".stopped")).exists())

    def test_killing_wrapper_stops_child_even_without_a_service_owner(self):
        name = "org.example.First"
        monitor = self.start_monitor(name, "no-owner", "--control", "abrupt")
        self.assert_ready(name)
        monitor.kill()
        monitor.communicate(timeout=2)
        self.assertFalse((self.directory / "panel-colorizer-abrupt").exists())
        self.assertTrue((self.directory / (name + ".stopped")).exists())


if __name__ == "__main__":
    unittest.main()
