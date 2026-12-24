#!/usr/bin/env python3
"""Gitea webhook receiver: on `/opencode review` PR comments, clone the PR,
run `opencode run` headlessly (read-only permissions via OPENCODE_CONFIG),
and post/edit the review as a bot comment via the Gitea API.

Config via environment (set by the NixOS module):
  WEBHOOK_BIND, WEBHOOK_PORT, WEBHOOK_SECRET_FILE, GITEA_TOKEN_FILE,
  GITEA_API_BASE, BOT_USERNAME, MODEL, TRIGGER, WORKSPACE_DIR
"""
import hashlib
import hmac
import json
import os
import re
import shutil
import subprocess
import tempfile
import time
import threading
import urllib.request
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

BIND = os.environ.get("WEBHOOK_BIND", "0.0.0.0")
PORT = int(os.environ.get("WEBHOOK_PORT", "8090"))
SECRET_FILE = os.environ["WEBHOOK_SECRET_FILE"]
TOKEN_FILE = os.environ["GITEA_TOKEN_FILE"]
API_BASE = os.environ.get("GITEA_API_BASE", "https://git.fkouhailabs.net/api/v1")
BOT_USERNAME = os.environ.get("BOT_USERNAME", "opencode-bot")
MODEL = os.environ["MODEL"]
TRIGGER = os.environ.get("TRIGGER", "/opencode review")
WORKSPACE = os.environ.get("WORKSPACE_DIR", "/var/lib/opencode/workspace")

SECRET = open(SECRET_FILE).read().strip()
TOKEN = open(TOKEN_FILE).read().strip()
_lock = threading.Lock()


def log(*args):
    print("[opencode-webhook]", *args, flush=True)


def api(method, path, body=None, accept="application/json"):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(
        API_BASE + path,
        data=data,
        method=method,
        headers={
            "Authorization": f"token {TOKEN}",
            "Accept": accept,
            "Content-Type": "application/json",
        },
    )
    with urllib.request.urlopen(req, timeout=60) as resp:
        # errors="replace": .diff payloads can carry binary hunks (.age files)
        return resp.read().decode("utf-8", errors="replace")


def git(args, cwd=None):
    helper = (
        "!f() { echo username=x-token-auth; echo \"password=$(cat "
        + TOKEN_FILE
        + ")\"; }; f"
    )
    cmd = ["git", "-c", f"credential.helper={helper}", *args]
    log("run:", " ".join(cmd[:6]), "...")
    r = subprocess.run(cmd, cwd=cwd, check=True, capture_output=True,
                       env={**os.environ, "GIT_TERMINAL_PROMPT": "0"}, timeout=300)
    return r.stdout.decode("utf-8", errors="replace")


def filter_diff(diff):
    # Drop hunks the model cannot meaningfully review (encrypted age
    # secrets, binary files, unreadable/invalid content); leave a marker
    # so the change is still visible and the rest of the diff is kept.
    out = []
    for section in re.split(r"(?=^diff --git )", diff, flags=re.MULTILINE):
        m = re.match(r"diff --git a/\S+ b/(\S+)", section)
        path = m.group(1) if m else "?"
        if m and path.endswith(".age"):
            out.append(f"[diff omitted: encrypted file {path}]\n")
        elif "\nBinary files " in section or "\nGIT binary patch" in section:
            out.append(f"[diff omitted: binary file {path}]\n")
        elif section.count("\ufffd") > 10:
            out.append(f"[diff omitted: unreadable content in {path}]\n")
        else:
            out.append(section)
    return "".join(out)


def neutralize_unreadable(root):
    # Same idea for the checkout itself: replace .age/binary files with a
    # marker so read/grep during the review don't choke on them. Readable
    # files (including non-UTF-8 text without NUL bytes) are untouched,
    # and the review continues regardless.
    count = 0
    for dirpath, dirnames, filenames in os.walk(root):
        if ".git" in dirnames:
            dirnames.remove(".git")
        for name in filenames:
            p = os.path.join(dirpath, name)
            if os.path.islink(p):
                continue
            try:
                with open(p, "rb") as fh:
                    head = fh.read(8192)
            except OSError:
                continue
            if name.endswith(".age") or b"\x00" in head:
                try:
                    with open(p, "w") as fh:
                        fh.write(f"[omitted: encrypted/binary file "
                                 f"{os.path.relpath(p, root)}]\n")
                    count += 1
                except OSError:
                    pass
    if count:
        log(f"neutralized {count} encrypted/binary file(s) in checkout")
    return count


def truncate(s, limit=60000):
    if len(s) <= limit:
        return s
    head = limit * 2 // 3
    tail = limit - head - 80
    return s[:head] + "\n\n... [diff truncated] ...\n\n" + s[-tail:]


ANSI = re.compile(r"\x1b\[[0-9;]*m")

HEARTBEAT_SECONDS = 60


def trim_preamble(review):
    # `opencode run` (default format) prefixes narration/progress lines;
    # the review proper starts at the verdict line.
    i = review.find("**Verdict:")
    return review[i:] if i > 0 else review


def fix_diff_fences(review):
    # A diff block whose content itself contains ``` lines (e.g. context
    # lines from a patch touching fenced examples) breaks out of a
    # 3-backtick fence: CommonMark allows up to 3 leading spaces, so a
    # context line " ```" closes the block early and the intended
    # closer opens a new one swallowing following prose. Re-wrap diff
    # blocks in 4-backtick fences, which inner 3-backtick lines cannot
    # close.
    out = []
    in_diff = False
    for line in review.splitlines():
        if not in_diff and line.strip() == "```diff":
            out.append("````diff")
            in_diff = True
        elif in_diff and line == "```":
            out.append("````")
            in_diff = False
        else:
            out.append(line)
    return "\n".join(out)


def process(repo, pr_number, title, body, clone_url, focus, ack_comment_id, triggerer):
    tmp = tempfile.mkdtemp(prefix="review-", dir=WORKSPACE)
    try:
        log(f"cloning {repo} into {tmp}")
        git(["clone", "--quiet", clone_url, tmp])
        git(["fetch", "--quiet", "origin", f"pull/{pr_number}/head"], cwd=tmp)
        git(["checkout", "--quiet", "FETCH_HEAD"], cwd=tmp)

        # Allowlist sandboxing: delete the checkout's entire .opencode/
        # tree (project config, agents/commands, plugins/tools, and any
        # PR-supplied skill) so nothing executable or instructional from
        # PR head can load; only the trusted skill is injected below.
        # Root-level opencode.json* (outside .opencode/) is removed too.
        # The run's permissions come from OPENCODE_CONFIG regardless.
        opencode_dir = os.path.join(tmp, ".opencode")
        if os.path.isdir(opencode_dir):
            shutil.rmtree(opencode_dir)
            log("removed .opencode/ tree from checkout (allowlist)")
        for cfg in ("opencode.json", "opencode.jsonc"):
            p = os.path.join(tmp, cfg)
            if os.path.exists(p):
                os.remove(p)
                log("stripped project config:", cfg)

        # Always inject the trusted default skill (never the PR's own).
        skill_src = os.environ.get(
            "SKILL_SOURCE", "/etc/opencode-webhook/skills/code-review/SKILL.md")
        skill_dst = os.path.join(tmp, ".opencode", "skills", "code-review", "SKILL.md")
        if os.path.exists(skill_src):
            os.makedirs(os.path.dirname(skill_dst), exist_ok=True)
            shutil.copyfile(skill_src, skill_dst)
            log("injected trusted code-review skill")

        neutralize_unreadable(tmp)

        # Compare base branch vs PR head locally in the checkout and
        # write the filtered diff to review.diff for the model to read
        # in sections, instead of injecting (and truncating) the whole
        # diff into the prompt. Falls back to the API diff on failure.
        try:
            head_sha = git(["rev-parse", "HEAD"], cwd=tmp).strip()
            base_ref = json.loads(
                api("GET", f"/repos/{repo}/pulls/{pr_number}"))["base"]["ref"]
            # refs/heads/ prefix: unambiguous even for branch names
            # starting with "-" or colliding with a tag name.
            git(["fetch", "--quiet", "origin", f"refs/heads/{base_ref}"], cwd=tmp)
            base_sha = git(["rev-parse", "FETCH_HEAD"], cwd=tmp).strip()
            rng = f"{base_sha}...{head_sha}"
            diff = git(["diff", rng], cwd=tmp)
            log(f"local diff {rng[:12]}...{rng[-12:]} ({len(diff)} chars)")
        except Exception as e:  # noqa: BLE001 - fall back to API diff
            log("local diff failed, falling back to API diff:", repr(e))
            diff = api("GET", f"/repos/{repo}/pulls/{pr_number}.diff", accept="text/diff")
        diff = filter_diff(diff)
        # PR head may contain review.diff as a symlink (open() would
        # follow it outside tmp) or as a directory; remove the
        # PR-supplied path first so the write neither escapes tmp nor
        # aborts the review.
        review_path = os.path.join(tmp, "review.diff")
        if os.path.isdir(review_path) and not os.path.islink(review_path):
            shutil.rmtree(review_path)
        elif os.path.lexists(review_path):
            os.unlink(review_path)
        fd = os.open(review_path,
                     os.O_WRONLY | os.O_CREAT | os.O_EXCL | os.O_NOFOLLOW, 0o644)
        with os.fdopen(fd, "w") as fh:
            fh.write(diff)

        # Changed-file list with per-file +/- counts (including omitted
        # files) so the model knows the PR's scope even for files it
        # must open individually.
        changed = []
        for section in re.split(r"(?=^(?:diff --git |\[diff omitted: ))",
                                diff, flags=re.MULTILINE):
            m = re.match(r"diff --git a/\S+ b/(\S+)", section) or \
                re.match(r"\[diff omitted: [^\]]*? (\S+)\]", section)
            if not m:
                continue
            plus = sum(1 for l in section.splitlines()
                       if l.startswith("+") and not l.startswith("+++"))
            minus = sum(1 for l in section.splitlines()
                        if l.startswith("-") and not l.startswith("---"))
            changed.append(f"{m.group(1)} (+{plus}/-{minus})"
                           if plus or minus else m.group(1))
        prompt = f"""You are reviewing pull request #{pr_number} in {repo}.

Title: {title}

Description:
{body or "(no description)"}

{f"Reviewer focus (from @{triggerer}): {focus}" if focus else ""}

Changed files ({len(changed)}): {", ".join(changed) if changed else "(none parsed)"}

The diff between the base branch and PR head was computed locally in
this checkout and written to `review.diff` at the repository root.
Read `review.diff` fully, in sections if needed, before reviewing —
do not review from the file list alone. The changed files themselves
are checked out at PR head; read them locally for context.

Load the `code-review` skill and follow its checklist and output format.
If no such skill is present, review for correctness, security, and
operational risk with file:line evidence, grouped by severity.
Review from `review.diff` first; read files in this checkout only for
context on changed code. Do not edit anything.
When you suggest a code change for a finding, show it under that finding
as a fenced unified diff block (```diff) with a `diff --git a/<path>
b/<path>` header and enough context to apply with `git apply`; keep
each diff minimal (only the changed lines). A prose-only fix
description is not enough when a concrete change exists.
Encrypted, binary, or otherwise unreadable files are omitted from the
diff and replaced with a marker in the checkout. Note such paths as not
reviewable only if relevant, and always continue reviewing every
readable change — never abort the review because part of the PR is
unreadable."""
        log(f"running opencode ({MODEL}) for {repo}#{pr_number}")
        started = time.monotonic()
        stop = threading.Event()

        def heartbeat():
            while not stop.wait(HEARTBEAT_SECONDS):
                elapsed = int(time.monotonic() - started) // 60
                try:
                    api("PATCH", f"/repos/{repo}/issues/comments/{ack_comment_id}",
                        {"body": f"🤖 Reviewing #{pr_number} on request of "
                                 f"@{triggerer}… ({elapsed}m elapsed)"})
                except Exception as e:  # noqa: BLE001 - best effort only
                    log("heartbeat failed:", repr(e))
                    return

        hb = threading.Thread(target=heartbeat, daemon=True)
        hb.start()
        try:
            run = subprocess.run(
                ["opencode", "run", "--model", MODEL, prompt],
                cwd=tmp, capture_output=True, text=True, errors="replace",
                timeout=900,
                env={**os.environ, "GIT_TERMINAL_PROMPT": "0"},
            )
            review = ANSI.sub("", run.stdout).strip()
            if run.returncode != 0:
                # Keep any partial review output; only an empty review
                # counts as a failure.
                log("opencode exited", run.returncode, run.stderr[-500:])
        except subprocess.TimeoutExpired as e:
            log("opencode timed out; using partial output if any")
            out = e.stdout or ""
            if isinstance(out, bytes):
                out = out.decode("utf-8", errors="replace")
            review = ANSI.sub("", out).strip()
        finally:
            stop.set()
            hb.join(timeout=5)
        review = fix_diff_fences(trim_preamble(review))
        if not review:
            review = "🤖 Review failed to run — see reviewer guest journal for details."
        log(f"posting review ({len(review)} chars) to {repo}#{pr_number}")
        api("PATCH", f"/repos/{repo}/issues/comments/{ack_comment_id}",
            {"body": truncate(review, 60000)})
    except Exception as e:  # noqa: BLE001 - surface failure as PR comment
        log("error:", repr(e))
        try:
            api("PATCH", f"/repos/{repo}/issues/comments/{ack_comment_id}",
                {"body": f"🤖 Review failed: {e}"})
        except Exception as e2:  # noqa: BLE001
            log("failed to post error comment:", repr(e2))
    finally:
        shutil.rmtree(tmp, ignore_errors=True)


class Handler(BaseHTTPRequestHandler):
    def log_message(self, fmt, *args):
        pass

    def do_POST(self):
        length = int(self.headers.get("Content-Length", 0))
        raw = self.rfile.read(min(length, 2_000_000)) if length else b""
        sig = self.headers.get("X-Gitea-Signature", "")
        if not sig:
            sig = self.headers.get("X-Hub-Signature-256", "").removeprefix("sha256=")
        expected = hmac.new(SECRET.encode(), raw, hashlib.sha256).hexdigest()
        if not sig or not hmac.compare_digest(sig, expected):
            self.send_response(401); self.end_headers(); return

        try:
            payload = json.loads(raw)
        except Exception:
            self.send_response(400); self.end_headers(); return

        event = self.headers.get("X-Gitea-Event", "")
        comment = payload.get("comment") or {}
        body = (comment.get("body") or "").strip()
        issue = payload.get("issue") or {}
        user = ((comment.get("user") or {}).get("login") or "")
        # Trigger: "/opencode review" at start, optionally preceded by
        # an @mention of the bot (e.g. "@review_bot /opencode review").
        m = re.match(
            rf"^(@{re.escape(BOT_USERNAME)}\s+)?{re.escape(TRIGGER)}\b[ \t]*(.*)$",
            body, re.DOTALL,
        )
        if (
            event != "issue_comment"
            or payload.get("action") != "created"
            or "pull_request" not in issue
            or user == BOT_USERNAME
            or not m
        ):
            self.send_response(200); self.end_headers(); return

        repo = (payload.get("repository") or {}).get("full_name", "")
        pr = issue.get("number")
        focus = (m.group(2) or "").strip()
        self.send_response(200); self.end_headers()

        def job():
            with _lock:
                ack = json.loads(api("POST", f"/repos/{repo}/issues/{pr}/comments",
                                     {"body": f"🤖 Reviewing #{pr} on request of @{user}…"}))
                process(repo, pr, issue.get("title", ""), issue.get("body", ""),
                        payload["repository"]["clone_url"], focus, ack["id"], user)

        threading.Thread(target=job, daemon=True).start()
        log(f"accepted {TRIGGER!r} for {repo}#{pr} by {user}")

    def do_GET(self):
        self.send_response(200); self.end_headers()
        self.wfile.write(b"opencode-webhook ok\n")


if __name__ == "__main__":
    os.makedirs(WORKSPACE, exist_ok=True)
    log(f"listening on {BIND}:{PORT}, model={MODEL}, trigger={TRIGGER!r}")
    ThreadingHTTPServer((BIND, PORT), Handler).serve_forever()
