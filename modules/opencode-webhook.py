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
import sys
import tempfile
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
        return resp.read().decode()


def git(args, cwd=None):
    helper = (
        "!f() { echo username=x-token-auth; echo \"password=$(cat "
        + TOKEN_FILE
        + ")\"; }; f"
    )
    cmd = ["git", "-c", f"credential.helper={helper}", *args]
    log("run:", " ".join(a if i == 0 else a for i, a in enumerate(cmd[:6])), "...")
    subprocess.run(cmd, cwd=cwd, check=True, capture_output=True,
                   env={**os.environ, "GIT_TERMINAL_PROMPT": "0"}, timeout=300)


def truncate(s, limit=60000):
    if len(s) <= limit:
        return s
    head = limit * 2 // 3
    tail = limit - head - 80
    return s[:head] + "\n\n... [diff truncated] ...\n\n" + s[-tail:]


ANSI = re.compile(r"\x1b\[[0-9;]*m")


def process(repo, pr_number, title, body, clone_url, focus, ack_comment_id, triggerer):
    tmp = tempfile.mkdtemp(prefix="review-", dir=WORKSPACE)
    try:
        log(f"cloning {repo} into {tmp}")
        git(["clone", "--quiet", clone_url, tmp])
        git(["fetch", "--quiet", "origin", f"pull/{pr_number}/head"], cwd=tmp)
        git(["checkout", "--quiet", "FETCH_HEAD"], cwd=tmp)

        # Strip project opencode config: a PR-supplied opencode.json could
        # re-grant shell/tools (project rules append after global ones).
        # Skills are kept; the run's permissions come from OPENCODE_CONFIG.
        for cfg in ("opencode.json", "opencode.jsonc",
                    ".opencode/opencode.json", ".opencode/opencode.jsonc"):
            p = os.path.join(tmp, cfg)
            if os.path.exists(p):
                os.remove(p)
                log("stripped project config:", cfg)
        for d in ("agents", "commands", "plugins", "agent", "command"):
            p = os.path.join(tmp, ".opencode", d)
            if os.path.isdir(p):
                shutil.rmtree(p)
                log("stripped .opencode/" + d)

        # Default review skill if the repo doesn't ship its own.
        skill_src = os.environ.get(
            "SKILL_SOURCE", "/etc/opencode-webhook/skills/code-review/SKILL.md")
        skill_dst = os.path.join(tmp, ".opencode", "skills", "code-review", "SKILL.md")
        if not os.path.exists(skill_dst) and os.path.exists(skill_src):
            os.makedirs(os.path.dirname(skill_dst), exist_ok=True)
            shutil.copyfile(skill_src, skill_dst)
            log("injected default code-review skill")

        diff = api("GET", f"/repos/{repo}/pulls/{pr_number}.diff", accept="text/diff")
        prompt = f"""You are reviewing pull request #{pr_number} in {repo}.

Title: {title}

Description:
{body or "(no description)"}

{f"Reviewer focus (from @{triggerer}): {focus}" if focus else ""}

Diff (truncated if large):
{truncate(diff)}

Load the `code-review` skill and follow its checklist and output format.
If no such skill is present, review for correctness, security, and
operational risk with file:line evidence, grouped by severity.
You may read files in this checkout for context. Do not edit anything."""
        log(f"running opencode ({MODEL}) for {repo}#{pr_number}")
        run = subprocess.run(
            ["opencode", "run", "--model", MODEL, prompt],
            cwd=tmp, capture_output=True, text=True, timeout=900,
            env={**os.environ, "GIT_TERMINAL_PROMPT": "0"},
        )
        review = ANSI.sub("", run.stdout).strip()
        if run.returncode != 0 or not review:
            log("opencode failed:", run.returncode, run.stderr[-500:])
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
