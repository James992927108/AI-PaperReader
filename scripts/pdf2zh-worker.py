"""Resident pdf2zh page translator for Eatastar's rolling page translation.

Eatastar's main process starts this script with the pdf2zh venv's Python and
talks to it over stdin/stdout, one JSON object per line (UTF-8):

  worker -> {"ready": true}                       once the layout model is loaded
  main   -> {"id", "source", "pages", "output", "model"}
                                                   pages are 0-based; absolute paths; model is a llama-server model name
  worker -> {"id", "progress": {"page", "pages", "done", "total"}}
                                                   paragraphs done on the page-th (0-based) of the batch's pages
  worker -> {"id", "ok": true}                     "output" holds only the requested pages, in order;
                                                   "output" with .json instead of .pdf holds each page's
                                                   paragraphs (see paragraphs_document)
  worker -> {"id", "ok": false, "error", "cancelled"}
  main   -> {"cancel": id}                         cancel a running or queued request

Loading the layout model once saves ~10 s per batch compared with the CLI.
Settings (languages, prompt) come from config/pdf2zh.json. Each request names the
model chosen in the reader; the llama-server address comes from the environment
Eatastar passes (OPENAILIKED_BASE_URL, from config/llama.json).
Logs go to stderr only; stdout carries protocol messages.
"""
import json
import math
import os
import queue
import sys
import threading
from pathlib import Path


def parse_line(line):
    """One protocol line to a dict; None for blank or malformed lines (a BOM is ignored)."""
    line = line.lstrip("﻿").strip()
    if not line:
        return None
    try:
        message = json.loads(line)
    except ValueError:
        return None
    return message if isinstance(message, dict) else None


def load_terms(path, parse):
    """The user's term list; none when the file is missing or unreadable."""
    try:
        return parse(Path(path).read_text(encoding="utf-8-sig"))
    except OSError:
        return []


def paragraphs_path(output):
    """batch-1-3.pdf -> batch-1-3.json"""
    return str(Path(output).with_suffix(".json"))


def paragraphs_document(texts, pages):
    """{"schemaVersion": 1, "pages": {"<0-based page>": {"width", "height", "paragraphs": [{src, dst, box}]}}}

    Only requested pages are kept; a page pdf2zh did not lay out (for example an OCR page) is absent.
    """
    return {"schemaVersion": 1, "pages": {str(page): texts[page] for page in pages if page in texts}}


def select_pages(data, pages):
    """Keep only `pages` (0-based, in order) of a PDF, so each batch file stays small."""
    import pymupdf
    doc = pymupdf.open(stream=data, filetype="pdf")
    doc.select(list(pages))
    return doc.tobytes(garbage=3, deflate=True)


def _valid(request):
    pages = request.get("pages")
    return (
        isinstance(request.get("source"), str)
        and isinstance(request.get("output"), str)
        and isinstance(pages, list)
        and len(pages) > 0
        and all(type(page) is int and page >= 0 for page in pages)
        and isinstance(request.get("model"), str)
        and request["model"] != ""
    )


class Worker:
    """Runs one translation at a time; cancel() may be called from another thread."""

    def __init__(self, translate, out, select=select_pages):
        self._translate = translate
        self._out = out
        self._select = select
        self._lock = threading.Lock()
        self._events = {}

    def register(self, request_id):
        with self._lock:
            self._events.setdefault(request_id, threading.Event())

    def cancel(self, request_id):
        with self._lock:
            event = self._events.get(request_id)
        if event:
            event.set()

    def handle(self, request):
        request_id = request.get("id")
        if not _valid(request):
            with self._lock:
                self._events.pop(request_id, None)
            self._out({"id": request_id, "ok": False, "error": "invalid request", "cancelled": False})
            return
        self.register(request_id)
        with self._lock:
            event = self._events[request_id]
        output = request["output"]
        temporary = output + ".tmp"
        try:
            if event.is_set():
                raise RuntimeError("cancelled before start")
            stream = Path(request["source"]).read_bytes()
            pages = list(request["pages"])
            page = -1
            metrics_lock = threading.Lock()
            totals = {"predicted": [0, 0], "prompt": [0, 0]}

            def metrics(timings):
                if not isinstance(timings, dict):
                    return
                with metrics_lock:
                    for kind in totals:
                        tokens, ms = timings.get(kind + "_n"), timings.get(kind + "_ms")
                        if all(type(value) in (int, float) and math.isfinite(value) and value > 0 for value in (tokens, ms)):
                            totals[kind][0] += tokens
                            totals[kind][1] += ms

            def progress(done, total):
                nonlocal page
                if done == 0:
                    page += 1
                report = {"page": max(page, 0), "pages": len(pages), "done": done, "total": total}
                with metrics_lock:
                    for kind, key in (("predicted", "tokensPerSecond"), ("prompt", "promptTokensPerSecond")):
                        tokens, ms = totals[kind]
                        if ms > 0:
                            report[key] = tokens * 1000 / ms
                self._out({"id": request_id, "progress": report})

            texts = {}

            def paragraphs(page_number, items, width, height):
                texts[page_number] = {"width": width, "height": height, "paragraphs": items}

            mono, _dual = self._translate(stream=stream, pages=pages, thread=1, cancellation_event=event, progress=progress, metrics=metrics, paragraphs=paragraphs, service="openailiked:" + request["model"])
            # The paragraphs file is written first: a batch PDF that exists always has it.
            sidecar = paragraphs_path(output)
            Path(sidecar + ".tmp").write_text(json.dumps(paragraphs_document(texts, request["pages"]), ensure_ascii=False), encoding="utf-8")
            os.replace(sidecar + ".tmp", sidecar)
            Path(temporary).write_bytes(self._select(mono, request["pages"]))
            os.replace(temporary, output)
            self._out({"id": request_id, "ok": True})
        except BaseException as error:  # CancelledError is a BaseException
            if os.path.exists(temporary):
                os.remove(temporary)
            self._out({"id": request_id, "ok": False, "error": str(error) or type(error).__name__, "cancelled": event.is_set()})
            if isinstance(error, (KeyboardInterrupt, SystemExit)):
                raise
        finally:
            with self._lock:
                self._events.pop(request_id, None)


def _emit(message):
    sys.stdout.write(json.dumps(message, ensure_ascii=False) + "\n")
    sys.stdout.flush()


def main():
    config_path = Path(__file__).resolve().parents[1] / "config" / "pdf2zh.json"
    if "--config" in sys.argv:
        config_path = Path(sys.argv[sys.argv.index("--config") + 1])
    config = json.loads(config_path.read_text(encoding="utf-8"))
    prompt_path = (config_path.parent / config["prompt"]).resolve()

    from string import Template
    from pdf2zh.doclayout import ModelInstance, OnnxModel
    from pdf2zh.high_level import translate_stream
    from pdf2zh import terms

    model = OnnxModel.load_available()
    ModelInstance.value = model
    prompt = Template(prompt_path.read_text(encoding="utf-8"))
    terms_path = (config_path.parent / config.get("terms", "terms.txt")).resolve()

    def translate(stream, pages, thread, cancellation_event, service, progress=None, metrics=None, paragraphs=None):
        # Read for every batch, so edits to the term list apply without restarting Eatastar.
        terms.set_user_terms(load_terms(terms_path, terms.read_terms_file))
        return translate_stream(
            stream=stream, pages=pages, lang_in=config["langIn"], lang_out=config["langOut"],
            service=service, thread=thread, model=model, prompt=prompt,
            cancellation_event=cancellation_event, paragraph_progress=progress, paragraph_texts=paragraphs,
            translation_metrics=metrics,
        )

    sys.stdin.reconfigure(encoding="utf-8")
    sys.stdout.reconfigure(encoding="utf-8")
    worker = Worker(translate=translate, out=_emit)
    pending = queue.Queue()

    def read_stdin():
        for line in sys.stdin:
            message = parse_line(line)
            if message is None:
                if line.strip():
                    print("pdf2zh-worker: ignored malformed line", file=sys.stderr)
                continue
            if "cancel" in message:
                worker.cancel(message["cancel"])
            else:
                worker.register(message.get("id"))
                pending.put(message)
        pending.put(None)

    threading.Thread(target=read_stdin, daemon=True).start()
    _emit({"ready": True})
    while True:
        request = pending.get()
        if request is None:
            break
        worker.handle(request)


if __name__ == "__main__":
    main()
