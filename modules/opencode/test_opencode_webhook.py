#!/usr/bin/env python3
"""Tests for opencode-webhook.py. Run with:

    python3 modules/opencode/test_opencode_webhook.py
"""
import importlib.util
import io
import json
import os
import subprocess as sp
import sys
import tempfile
import time
import types
import unittest
from pathlib import Path

# The webhook module reads env-pointed secret files at import time;
# stub them before loading it (hyphenated filename needs spec loading).
_stubdir = tempfile.mkdtemp()
_secret = os.path.join(_stubdir, "secret")
_token = os.path.join(_stubdir, "token")
open(_secret, "w").write("test-secret")
open(_token, "w").write("test-token")
os.environ.update(
    WEBHOOK_SECRET_FILE=_secret,
    GITEA_TOKEN_FILE=_token,
    MODEL="test/test",
    BOT_USERNAME="review_bot",
)
_spec = importlib.util.spec_from_file_location(
    "opencode_webhook", Path(__file__).with_name("opencode-webhook.py"))
wh = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(wh)


def run_filter(raw_text, budget=wh.MAX_DIFF_BYTES):
    with tempfile.NamedTemporaryFile("wb", suffix=".diff", delete=False) as fh:
        fh.write(raw_text.encode())
        raw_path = fh.name
    out = io.BytesIO()
    try:
        changed = wh.filter_diff_file(raw_path, out, budget=budget)
    finally:
        os.unlink(raw_path)
    return changed, out.getvalue().decode()


class ParseDiffHeaderTests(unittest.TestCase):
    def test_plain(self):
        self.assertEqual(
            wh.parse_diff_header("diff --git a/src/x.py b/src/x.py\n"), "src/x.py")

    def test_quoted_unicode(self):
        line = r'diff --git "a/caf\303\251.txt" "b/caf\303\251.txt"' + "\n"
        self.assertEqual(wh.parse_diff_header(line), "café.txt")

    def test_quoted_spaces(self):
        line = 'diff --git "a/my file.txt" "b/my file.txt"\n'
        self.assertEqual(wh.parse_diff_header(line), "my file.txt")

    def test_quoted_age(self):
        line = 'diff --git "a/secrets/app.age" "b/secrets/app.age"\n'
        self.assertEqual(wh.parse_diff_header(line), "secrets/app.age")

    def test_unquoted_spaces(self):
        self.assertEqual(
            wh.parse_diff_header("diff --git a/my file.txt b/my file.txt\n"),
            "my file.txt")

    def test_unquoted_rename_to_age(self):
        self.assertEqual(
            wh.parse_diff_header("diff --git a/old name.txt b/secret.age\n"),
            "secret.age")

    def test_quoted_first_unquoted_second(self):
        # Git quotes each path independently; an unquoted b-side keeps
        # its literal bytes (here: backslash escapes stay literal).
        line = 'diff --git "a/caf\\303\\251.txt" b/caf\\303\\251.txt\n'
        self.assertEqual(wh.parse_diff_header(line), "caf\\303\\251.txt")

    def test_quoted_b_after_spaced_a_side(self):
        line = 'diff --git a/foo b/bar.txt "b/caf\\303\\251.age"\n'
        self.assertEqual(wh.parse_diff_header(line), "café.age")

    def test_unquoted_rename_prefers_last_separator(self):
        self.assertEqual(
            wh.parse_diff_header("diff --git a/foo b/bar.txt b/new.txt\n"),
            "new.txt")

    def test_unquoted_first_quoted_second(self):
        line = 'diff --git a/plain.txt "b/caf\\303\\251.txt"\n'
        self.assertEqual(wh.parse_diff_header(line), "café.txt")

    def test_non_header(self):
        self.assertIsNone(wh.parse_diff_header("+diff --git a/x b/x\n"))
        self.assertIsNone(wh.parse_diff_header("index 123..456\n"))


class FilterDiffFileTests(unittest.TestCase):
    def test_quoted_sections_do_not_vanish(self):
        raw = (
            "diff --git a/src/x.py b/src/x.py\n@@ -1 +1 @@\n-old\n+new\n"
            r'diff --git "a/caf\303\251.txt" "b/caf\303\251.txt"' + "\n"
            "@@ -1 +1 @@\n-cafe-old\n+cafe-new\n"
            "diff --git a/after.nix b/after.nix\n+good\n"
        )
        changed, out = run_filter(raw)
        self.assertEqual(
            changed, ["src/x.py (+1/-1)", "café.txt (+1/-1)", "after.nix (+1/-0)"])
        self.assertIn("+cafe-new", out)
        self.assertIn("+good", out)

    def test_quoted_age_omitted(self):
        raw = (
            "diff --git a/src/x.py b/src/x.py\n+new\n"
            'diff --git "a/secrets/app.age" "b/secrets/app.age"\n+BODYSECRET\n'
            "diff --git a/after.nix b/after.nix\n+good\n"
        )
        changed, out = run_filter(raw)
        self.assertNotIn("BODYSECRET", out)
        self.assertIn("[diff omitted: encrypted file secrets/app.age]", out)
        self.assertIn("after.nix (+1/-0)", changed)

    def test_binary_and_unreadable_omitted(self):
        raw = (
            "diff --git a/img/logo.png b/img/logo.png\nindex 1..2\n"
            "Binary files a/img/logo.png and b/img/logo.png differ\ngarbage\n"
            "diff --git a/bad.txt b/bad.txt\n+" + "\ufffd" * 25 + "\n"
            "diff --git a/after.nix b/after.nix\n+good\n"
        )
        changed, out = run_filter(raw)
        self.assertIn("[diff omitted: binary file img/logo.png]", out)
        self.assertIn("[diff omitted: unreadable content in bad.txt]", out)
        self.assertNotIn("garbage", out)
        self.assertIn("+good", out)

    def test_budget_omits_sections_individually(self):
        raw = (
            "diff --git a/one.py b/one.py\n+kept-line\n"
            "diff --git a/two.py b/two.py\n+should-not-appear\n"
            "diff --git a/three.py b/three.py\n+also-not-appear\n"
        )
        changed, out = run_filter(raw, budget=70)
        self.assertIn("+kept-line", out)
        self.assertNotIn("should-not-appear", out)
        self.assertNotIn("also-not-appear", out)
        self.assertIn("two.py", changed)
        self.assertIn("three.py", changed)


    def test_truncated_last_section_omitted(self):
        raw = (
            "diff --git a/one.py b/one.py\n+kept-line\n"
            "diff --git a/two.py b/two.py\n+partial-line-no-newline"
        )
        with tempfile.NamedTemporaryFile("wb", suffix=".diff", delete=False) as fh:
            fh.write(raw.encode())
            raw_path = fh.name
        out = io.BytesIO()
        try:
            changed = wh.filter_diff_file(raw_path, out, truncated=True)
        finally:
            os.unlink(raw_path)
        text = out.getvalue().decode()
        self.assertIn("+kept-line", text)
        self.assertNotIn("partial-line-no-newline", text)
        self.assertIn("[diff omitted: truncated diff (size cap) two.py", text)
        self.assertEqual(changed, ["one.py (+1/-0)", "two.py"])


class GitStreamTests(unittest.TestCase):
    def run_stub(self, script, limit=100000, timeout=10):
        orig = wh._git_cmd
        wh._git_cmd = lambda args: [sys.executable, "-c", script]
        try:
            out = io.BytesIO()
            wh.git_stream(["diff"], ".", out, limit=limit, timeout=timeout)
            return out.getvalue()
        finally:
            wh._git_cmd = orig

    def test_stderr_flood_does_not_deadlock(self):
        script = ("import sys; sys.stderr.write('e' * 300000);"
                  "print('diff --git a/x b/x')")
        self.assertIn(b"diff --git", self.run_stub(script))

    def test_hang_before_output_times_out(self):
        script = "import time; time.sleep(10)"
        start = time.monotonic()
        with self.assertRaises(sp.TimeoutExpired):
            self.run_stub(script, timeout=1)
        self.assertLess(time.monotonic() - start, 5)

    def test_cap_while_streaming(self):
        script = "import sys; sys.stdout.write('x' * 5000)"
        out = io.BytesIO()
        orig = wh._git_cmd
        wh._git_cmd = lambda args: [sys.executable, "-c", script]
        try:
            with self.assertRaises(wh.DiffTooLarge):
                wh.git_stream(["diff"], ".", out, limit=1000, timeout=10)
        finally:
            wh._git_cmd = orig
        self.assertLessEqual(out.tell(), 1000)

    def test_failure_includes_stderr(self):
        script = "import sys; sys.stderr.write('boom'); sys.exit(3)"
        with self.assertRaises(sp.CalledProcessError) as cm:
            self.run_stub(script)
        self.assertIn(b"boom", cm.exception.stderr)


class ParseTriggerTests(unittest.TestCase):
    def test_forms(self):
        cases = {
            "/opencode review": "",
            "/opencode review focus here": "focus here",
            "@review_bot /opencode review x": "x",
            "@review_bot": "",
            "@review_bot review threading": "threading",
            "@review_bot thanks": None,
            "please @review_bot review": None,
            "@otherbot review": None,
            "/opencode reviewx": None,
        }
        for body, want in cases.items():
            self.assertEqual(wh.parse_trigger(body), want, body)


class WriteCappedTests(unittest.TestCase):
    def test_over_limit_raises_before_writing_chunk(self):
        out = io.BytesIO()
        with self.assertRaises(wh.DiffTooLarge):
            wh._write_capped(io.BytesIO(b"x" * 10000), out, 1000)
        self.assertLessEqual(out.tell(), 1000)

    def test_under_limit(self):
        out = io.BytesIO()
        self.assertEqual(wh._write_capped(io.BytesIO(b"hello"), out, 1000), 5)


class CreateExclusiveTests(unittest.TestCase):
    def test_symlink_target_untouched(self):
        with tempfile.TemporaryDirectory() as d:
            target = os.path.join(d, "target.txt")
            open(target, "w").write("KEEP\n")
            link = os.path.join(d, "review.diff")
            os.symlink(target, link)
            fd = wh.create_exclusive(link)
            with os.fdopen(fd, "w") as fh:
                fh.write("diff-data")
            self.assertEqual(open(target).read(), "KEEP\n")
            self.assertFalse(os.path.islink(link))
            self.assertEqual(open(link).read(), "diff-data")

    def test_directory_replaced(self):
        with tempfile.TemporaryDirectory() as d:
            p = os.path.join(d, "review.diff")
            os.makedirs(p)
            open(os.path.join(p, "junk"), "w").write("junk")
            fd = wh.create_exclusive(p)
            with os.fdopen(fd, "w") as fh:
                fh.write("diff-data")
            self.assertTrue(os.path.isfile(p))
            self.assertEqual(open(p).read(), "diff-data")


class ProcessContextTests(unittest.TestCase):
    def test_pagination_finds_previous_review_beyond_first_page(self):
        ws = tempfile.mkdtemp()
        wh.WORKSPACE = ws
        comments_page1 = [
            {"id": i, "user": {"login": "franky"}, "body": "filler",
             "created_at": f"2026-01-01T00:{i // 60:02d}:{i % 60:02d}Z"}
            for i in range(1, 101)
        ]
        comments_page2 = [
            {"id": 101, "user": {"login": "review_bot"},
             "body": "**Verdict: request changes** — page-two finding",
             "created_at": "2026-01-01T02:00:00Z"},
            {"id": 102, "user": {"login": "franky"},
             "body": "addressed it, please recheck",
             "created_at": "2026-01-01T03:00:00Z"},
            {"id": 103, "user": {"login": "review_bot"},
             "body": "🤖 Reviewing #5 on request of @franky…",
             "created_at": "2026-01-01T04:00:00Z"},
        ]
        snap = {}

        def fake_git(args, cwd=None):
            if args and args[0] == "rev-parse":
                return "HEADSHA\n" if args[-1] == "HEAD" else "BASESHA\n"
            return ""

        def fake_git_stream(args, cwd, out_fh, limit=None):
            out_fh.write(b"diff --git a/src/x.py b/src/x.py\n+new\n")

        def fake_api(method, path, body=None, accept="application/json"):
            if method == "GET" and path.endswith("/pulls/5"):
                return json.dumps({"base": {"ref": "main"}})
            if method == "GET" and "/comments" in path:
                return json.dumps(comments_page2 if "page=2" in path
                                  else comments_page1)
            return "{}"

        def fake_run(cmd, **kw):
            snap["prompt"] = cmd[-1]
            return types.SimpleNamespace(
                stdout="**Verdict: approve** — ok\n", stderr="", returncode=0)

        orig = (wh.git, wh.git_stream, wh.api, wh.subprocess)
        wh.git, wh.git_stream, wh.api = fake_git, fake_git_stream, fake_api
        wh.subprocess = types.SimpleNamespace(
            run=fake_run, TimeoutExpired=sp.TimeoutExpired,
            CalledProcessError=sp.CalledProcessError)
        try:
            wh.process("franky/colmena", 5, "T", "B",
                       "https://example.invalid/x.git", "", "103", "franky")
        finally:
            wh.git, wh.git_stream, wh.api, wh.subprocess = orig
        self.assertIn("page-two finding", snap["prompt"])
        self.assertIn("addressed it, please recheck", snap["prompt"])
        self.assertNotIn("Reviewing #5 on request", snap["prompt"])

    def test_truncated_diff_recovers_later_files(self):
        ws = tempfile.mkdtemp()
        wh.WORKSPACE = ws
        snap = {}

        def fake_git(args, cwd=None):
            if args and args[0] == "rev-parse":
                return "HEADSHA\n" if args[-1] == "HEAD" else "BASESHA\n"
            joined = " ".join(args)
            names = ["café.age", "café.txt", "my file.txt", "gone.txt"]
            if "--name-status" in joined:
                return ("A\x00café.age\x00M\x00café.txt\x00M\x00"
                        "my file.txt\x00D\x00gone.txt\x00")
            if "--name-only" in joined:
                return "\x00".join(names) + "\x00"
            return ""

        def fake_git_stream(args, cwd, out_fh, limit=None):
            joined = " ".join(args)
            if "--" not in args:
                out_fh.write(b'diff --git "a/caf\\303\\251.age" '
                             b'"b/caf\\303\\251.age"\n+AGEBODY\n')
                raise wh.DiffTooLarge(300)
            if "gone.txt" in joined:
                out_fh.write(b"diff --git a/gone.txt b/gone.txt\n"
                             b"deleted file mode 100644\n--- a/gone.txt\n"
                             b"+++ /dev/null\n@@ -1 +0,0 @@\n-gone-line\n")
            elif "café.txt" in joined:
                out_fh.write("diff --git a/café.txt b/café.txt\n+small-hunk\n".encode())
            elif "my file" in joined:
                out_fh.write(b"diff --git a/my file.txt b/my file.txt\n+spaced-hunk\n")
            else:
                out_fh.write(b"diff --git a/caf\xc3\xa9.age b/x.age\n+AGEBODY\n")

        def fake_api(method, path, body=None, accept="application/json"):
            if method == "GET" and path.endswith("/pulls/5"):
                return json.dumps({"base": {"ref": "main"}})
            if method == "GET" and "/comments" in path:
                return "[]"
            return "{}"

        def fake_run(cmd, **kw):
            snap["prompt"] = cmd[-1]
            with open(os.path.join(kw["cwd"], "review.diff")) as fh:
                snap["review"] = fh.read()
            return types.SimpleNamespace(
                stdout="**Verdict: approve** — ok\n", stderr="", returncode=0)

        orig = (wh.git, wh.git_stream, wh.api, wh.subprocess)
        wh.git, wh.git_stream, wh.api = fake_git, fake_git_stream, fake_api
        wh.subprocess = types.SimpleNamespace(
            run=fake_run, TimeoutExpired=sp.TimeoutExpired,
            CalledProcessError=sp.CalledProcessError)
        try:
            wh.process("franky/colmena", 5, "T", "B",
                       "https://example.invalid/x.git", "", "103", "franky")
        finally:
            wh.git, wh.git_stream, wh.api, wh.subprocess = orig
        self.assertNotIn("AGEBODY", snap["review"])
        self.assertIn("+small-hunk", snap["review"])
        self.assertIn("+spaced-hunk", snap["review"])
        self.assertIn("-gone-line", snap["review"])
        self.assertNotIn("gone.txt — read this file in the checkout", snap["review"])
        self.assertIn("café.txt", snap["prompt"])
        self.assertIn("my file.txt", snap["prompt"])
        self.assertIn("gone.txt", snap["prompt"])


if __name__ == "__main__":
    unittest.main(verbosity=2)
