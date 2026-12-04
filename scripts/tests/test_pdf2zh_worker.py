import importlib.util
import json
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


def keep(data, pages):
    return data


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
        return {"id": "a", "source": self.src, "pages": [2], "output": self.out, "model": "qwen4-35b-a3b", **extra}

    def test_request_writes_mono_and_reports_ok(self):
        def fake(**kwargs):
            self.calls.append(kwargs)
            return b"MONO", b"DUAL"
        Worker(translate=fake, out=self.messages.append, select=keep).handle(self.request())
        self.assertEqual(Path(self.out).read_bytes(), b"MONO")
        self.assertEqual(self.messages[-1], {"id": "a", "ok": True})
        self.assertEqual(self.calls[0]["pages"], [2])
        self.assertEqual(self.calls[0]["thread"], 1)
        self.assertEqual(self.calls[0]["stream"], b"%PDF-SOURCE")
        self.assertEqual(self.calls[0]["service"], "openailiked:qwen4-35b-a3b")

    def test_each_request_uses_the_model_it_names(self):
        def fake(**kwargs):
            self.calls.append(kwargs)
            return b"MONO", b"DUAL"
        worker = Worker(translate=fake, out=self.messages.append, select=keep)
        worker.handle(self.request(id="a", model="qwen3.5-9b"))
        worker.handle(self.request(id="b", model="qwen4-35b-a3b"))
        self.assertEqual([call["service"] for call in self.calls], ["openailiked:qwen3.5-9b", "openailiked:qwen4-35b-a3b"])

    def test_paragraph_progress_is_reported_per_page_of_the_batch(self):
        def fake(progress, **kwargs):
            progress(0, 2); progress(1, 2); progress(2, 2)
            progress(0, 5); progress(1, 5)
            return b"MONO", b"DUAL"
        Worker(translate=fake, out=self.messages.append, select=keep).handle(self.request(pages=[2, 3]))
        reports = [m["progress"] for m in self.messages if "progress" in m]
        self.assertEqual(reports[2], {"page": 0, "pages": 2, "done": 2, "total": 2})
        self.assertEqual(reports[-1], {"page": 1, "pages": 2, "done": 1, "total": 5})
        self.assertEqual(self.messages[-1], {"id": "a", "ok": True})

    def test_progress_reports_token_weighted_speed_and_resets_each_batch(self):
        def fake(progress, metrics, **kwargs):
            progress(0, 2)
            metrics({"predicted_n": 10, "predicted_ms": 1000, "prompt_n": 100, "prompt_ms": 500})
            progress(1, 2)
            metrics({"predicted_n": 90, "predicted_ms": 3000, "prompt_n": 200, "prompt_ms": 500})
            progress(2, 2)
            return b"MONO", b"DUAL"
        worker = Worker(translate=fake, out=self.messages.append, select=keep)
        worker.handle(self.request())
        reports = [m["progress"] for m in self.messages if "progress" in m]
        self.assertNotIn("tokensPerSecond", reports[0])
        self.assertEqual(reports[1]["tokensPerSecond"], 10)
        self.assertEqual(reports[-1]["tokensPerSecond"], 25)
        self.assertEqual(reports[-1]["promptTokensPerSecond"], 300)
        self.messages.clear()
        worker.handle(self.request(id="b"))
        self.assertNotIn("tokensPerSecond", self.messages[0]["progress"])

    def test_missing_or_invalid_timings_do_not_invent_speed(self):
        def fake(progress, metrics, **kwargs):
            for timing in [None, {}, {"predicted_n": True, "predicted_ms": 5},
                           {"predicted_n": 10, "predicted_ms": 0},
                           {"predicted_n": -1, "predicted_ms": 3},
                           {"predicted_n": 10, "predicted_ms": float("nan")}]:
                metrics(timing)
            progress(0, 1); progress(1, 1)
            return b"MONO", b"DUAL"
        Worker(translate=fake, out=self.messages.append, select=keep).handle(self.request())
        self.assertTrue(self.messages[-1]["ok"])
        for message in self.messages[:-1]:
            self.assertNotIn("tokensPerSecond", message["progress"])

    def test_paragraphs_of_requested_pages_are_written_beside_the_batch(self):
        item = {"src": "Hello", "dst": "你好", "box": [72, 600, 300, 620]}

        def fake(paragraphs, **kwargs):
            paragraphs(2, [item], 612, 792)
            paragraphs(9, [item], 612, 792)  # not requested
            return b"MONO", b"DUAL"
        Worker(translate=fake, out=self.messages.append, select=keep).handle(self.request(pages=[2, 3]))
        saved = json.loads(Path(self.dir.name, "batch-3-3.json").read_text(encoding="utf-8"))
        self.assertEqual(saved, {"schemaVersion": 1, "pages": {"2": {"width": 612, "height": 792, "paragraphs": [item]}}})
        self.assertEqual(self.messages[-1], {"id": "a", "ok": True})

    def test_term_list_is_read_with_bom_and_missing_file_means_none(self):
        path = Path(self.dir.name, "terms.txt")
        path.write_text("﻿POST code\n", encoding="utf-8")
        self.assertEqual(module.load_terms(path, str.splitlines), ["POST code"])
        self.assertEqual(module.load_terms(Path(self.dir.name, "none.txt"), str.splitlines), [])

    def test_failure_is_reported_not_raised(self):
        def fake(**kwargs):
            raise RuntimeError("boom")
        Worker(translate=fake, out=self.messages.append, select=keep).handle(self.request())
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
        worker = Worker(translate=fake, out=self.messages.append, select=keep)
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
        worker = Worker(translate=lambda **kwargs: (b"M", b"D"), out=self.messages.append, select=keep)
        worker.cancel("nope")
        self.assertEqual(self.messages, [])

    def test_bad_request_rejected(self):
        def fake(**kwargs):
            self.calls.append(kwargs)
            return b"M", b"D"
        worker = Worker(translate=fake, out=self.messages.append, select=keep)
        bad = [
            {"id": "a", "source": self.src, "pages": [2]},
            {"id": "a", "source": self.src, "pages": "2", "output": self.out},
            {"id": "a", "source": self.src, "pages": [-1], "output": self.out},
            {"id": "a", "source": self.src, "pages": [1.5], "output": self.out},
            {"id": "a", "source": self.src, "pages": [True], "output": self.out},
            {"id": "a", "source": self.src, "pages": [2], "output": self.out},
            {"id": "a", "source": self.src, "pages": [2], "output": self.out, "model": ""},
            {"id": "a", "source": self.src, "pages": [2], "output": self.out, "model": 3},
        ]
        for request in bad:
            worker.handle(request)
            self.assertFalse(self.messages[-1]["ok"], request)
            self.assertEqual(self.messages[-1]["id"], "a")
        self.assertEqual(self.calls, [])


class EventCleanupTest(unittest.TestCase):
    def test_rejected_request_does_not_keep_its_cancel_event(self):
        worker = Worker(translate=lambda **kwargs: (b"M", b"D"), out=lambda message: None, select=keep)
        worker.register("x")
        worker.handle({"id": "x", "pages": [1]})
        self.assertNotIn("x", worker._events)


class SelectPagesTest(unittest.TestCase):
    def test_batch_file_holds_only_the_requested_pages(self):
        messages, selected = [], []

        def select(data, pages):
            selected.append((data, list(pages)))
            return b"ONLY-" + bytes(str(pages), "ascii")
        with tempfile.TemporaryDirectory() as folder:
            src = os.path.join(folder, "source.pdf")
            Path(src).write_bytes(b"%PDF")
            out = os.path.join(folder, "batch-3-4.pdf")
            Worker(translate=lambda **kwargs: (b"FULL-MONO", b"DUAL"), out=messages.append, select=select).handle(
                {"id": "a", "source": src, "pages": [2, 3], "output": out, "model": "qwen4-35b-a3b"})
            self.assertEqual(Path(out).read_bytes(), b"ONLY-[2, 3]")
        self.assertEqual(selected, [(b"FULL-MONO", [2, 3])])
        self.assertEqual(messages[-1], {"id": "a", "ok": True})

    def test_real_select_keeps_pages_in_order(self):
        try:
            import pymupdf
        except ImportError:
            self.skipTest("pymupdf only exists in the pdf2zh venv")
        doc = pymupdf.open()
        for number in range(5):
            doc.new_page().insert_text((72, 72), f"page {number}")
        picked = pymupdf.open(stream=module.select_pages(doc.tobytes(), [2, 3]), filetype="pdf")
        self.assertEqual(picked.page_count, 2)
        self.assertIn("page 2", picked[0].get_text())
        self.assertIn("page 3", picked[1].get_text())


class ParseLineTest(unittest.TestCase):
    def test_bom_prefixed_line_is_parsed(self):
        self.assertEqual(module.parse_line('﻿{"cancel": "a"}\n'), {"cancel": "a"})

    def test_blank_and_malformed_lines_are_none(self):
        self.assertIsNone(module.parse_line("   \n"))
        self.assertIsNone(module.parse_line("{not json"))
        self.assertIsNone(module.parse_line("[1, 2]"))


if __name__ == "__main__":
    unittest.main()
