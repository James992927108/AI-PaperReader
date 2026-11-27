import importlib.util
import os
import tempfile
import threading
import time
import unittest
from pathlib import Path

SCRIPT = Path(__file__).resolve().parents[1] / "pdf2zh-worker.py"
spec = importlib.util.spec_from_file_location("pdf2zh_worker", SCRIPT)
module = importlib.util.module_from_spec(spec)
spec.loader.exec_module(module)
Worker = module.Worker


class WorkerTest(unittest.TestCase):
    def setUp(self):
        self.dir = tempfile.TemporaryDirectory()
        self.src = os.path.join(self.dir.name, "source.pdf")
        Path(self.src).write_bytes(b"%PDF-SOURCE")
        self.out = os.path.join(self.dir.name, "batch-3-3.pdf")
        self.messages = []
        self.calls = []

    def tearDown(self):
        self.dir.cleanup()

    def request(self, **extra):
        return {"id": "a", "source": self.src, "pages": [2], "output": self.out, **extra}

    def test_request_writes_mono_and_reports_ok(self):
        def fake(**kwargs):
            self.calls.append(kwargs)
            return b"MONO", b"DUAL"
        Worker(translate=fake, out=self.messages.append).handle(self.request())
        self.assertEqual(Path(self.out).read_bytes(), b"MONO")
        self.assertEqual(self.messages[-1], {"id": "a", "ok": True})
        self.assertEqual(self.calls[0]["pages"], [2])
        self.assertEqual(self.calls[0]["thread"], 1)
        self.assertEqual(self.calls[0]["stream"], b"%PDF-SOURCE")

    def test_failure_is_reported_not_raised(self):
        def fake(**kwargs):
            raise RuntimeError("boom")
        Worker(translate=fake, out=self.messages.append).handle(self.request())
        self.assertEqual(self.messages[-1], {"id": "a", "ok": False, "error": "boom", "cancelled": False})
        self.assertFalse(os.path.exists(self.out))

    def test_cancel_sets_event_of_running_request(self):
        started = threading.Event()

        def fake(cancellation_event, **kwargs):
            started.set()
            for _ in range(200):
                if cancellation_event.is_set():
                    raise RuntimeError("cancelled by user")
                time.sleep(0.01)
            return b"MONO", b"DUAL"
        worker = Worker(translate=fake, out=self.messages.append)
        runner = threading.Thread(target=worker.handle, args=(self.request(),))
        runner.start()
        started.wait(2)
        worker.cancel("a")
        runner.join(5)
        self.assertEqual(self.messages[-1]["id"], "a")
        self.assertFalse(self.messages[-1]["ok"])
        self.assertTrue(self.messages[-1]["cancelled"])
        self.assertFalse(os.path.exists(self.out))

    def test_cancel_unknown_id_is_ignored(self):
        worker = Worker(translate=lambda **kwargs: (b"M", b"D"), out=self.messages.append)
        worker.cancel("nope")
        self.assertEqual(self.messages, [])

    def test_bad_request_rejected(self):
        def fake(**kwargs):
            self.calls.append(kwargs)
            return b"M", b"D"
        worker = Worker(translate=fake, out=self.messages.append)
        bad = [
            {"id": "a", "source": self.src, "pages": [2]},
            {"id": "a", "source": self.src, "pages": "2", "output": self.out},
            {"id": "a", "source": self.src, "pages": [-1], "output": self.out},
            {"id": "a", "source": self.src, "pages": [1.5], "output": self.out},
            {"id": "a", "source": self.src, "pages": [True], "output": self.out},
        ]
        for request in bad:
            worker.handle(request)
            self.assertFalse(self.messages[-1]["ok"], request)
            self.assertEqual(self.messages[-1]["id"], "a")
        self.assertEqual(self.calls, [])


class ParseLineTest(unittest.TestCase):
    def test_bom_prefixed_line_is_parsed(self):
        self.assertEqual(module.parse_line('﻿{"cancel": "a"}\n'), {"cancel": "a"})

    def test_blank_and_malformed_lines_are_none(self):
        self.assertIsNone(module.parse_line("   \n"))
        self.assertIsNone(module.parse_line("{not json"))
        self.assertIsNone(module.parse_line("[1, 2]"))


if __name__ == "__main__":
    unittest.main()
