"""Tests tools/release_plan.py (issue #600): the addon reaches the stores on Mondays only, unless it is
an important hotfix. Also runs the script for real in a temporary git repository.

    python3 tools/release_plan_test.py

Exits 1 on the first failed check.
"""
import datetime
import os
import shutil
import subprocess
import sys
import tempfile

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import release_plan as rp  # noqa: E402

checks = 0


def check(cond, what):
    global checks
    checks += 1
    if not cond:
        sys.stderr.write("FAIL: %s\n" % what)
        sys.exit(1)


UTC = datetime.timezone.utc
# 2026-12-14 is a Monday, 2026-12-15 a Tuesday.
MON_NOON = datetime.datetime(2026, 12, 14, 15, 0, tzinfo=UTC)          # 12:00 Monday in Brasília
MON_EARLY_UTC = datetime.datetime(2026, 12, 14, 2, 0, tzinfo=UTC)      # 23:00 Sunday in Brasília
TUE_EARLY_UTC = datetime.datetime(2026, 12, 15, 2, 30, tzinfo=UTC)     # 23:30 Monday in Brasília
TUE = datetime.datetime(2026, 12, 15, 13, 0, tzinfo=UTC)
PENDING = ["fix(hall): something"]

# ── The latest stable tag and the next version ──────────────────────────
tags = ["v2.16.9", "v2.16.14", "v2.16.13", "v3.0.0-beta.2", "v2.17.0-rc.1", "v1.23.0-beta.1", "nightly"]
check(rp.latest_stable(tags) == "v2.16.14", "the latest stable compares numbers, not text, and skips suffixed tags")
check(rp.latest_stable(["v1.0.0-beta.1"]) is None and rp.latest_stable([]) is None, "no stable tag is None")
# Daniel, issue #622: the weekly release is the next minor, a hotfix the next patch.
check(rp.next_version("v2.16.14", ["fix: a"]) == "2.17.0", "the weekly release is the next minor, fixes only")
check(rp.next_version("v2.16.14", ["Absences: a member says (#585)", "feat(ui): b"]) == "2.17.0",
      "and with features")
check(rp.next_version("v2.16.14", ["feat!: a"]) == "3.0.0", "a breaking feat makes it the next major")
check(rp.next_version("v2.16.14", ["fix: a", "BREAKING CHANGE: b"]) == "3.0.0", "so does BREAKING CHANGE")
check(rp.next_version("v2.17.0", ["feat: a"], hotfix=True) == "2.17.1", "a hotfix is the next patch, features or not")
check(rp.next_version("v2.17.1", ["fix: a"]) == "2.18.0", "the Monday after a hotfix is the next minor")
check(rp.next_version(None, ["fix: a"]) == "0.1.0", "with no stable tag it counts from 0.0.0")

# ── Beta tags ───────────────────────────────────────────────────────────
check(rp.next_beta("2.16.15", tags) == "v2.16.15-beta.1", "the first beta of a version is beta.1")
check(rp.next_beta(rp.next_version("v2.16.14", ["fix: a"]), ["v2.16.15-beta.5"]) == "v2.17.0-beta.1",
      "the betas after 2.16.14 are the next weekly's, 2.17.0-beta.N, whatever patch betas came before")
check(rp.next_beta("2.16.15", ["v2.16.15-beta.1", "v2.16.15-beta.9", "v2.16.15-beta.10"]) == "v2.16.15-beta.11",
      "and the next one counts past the highest, by number")
check(rp.next_beta("2.16.15", ["v2.16.150-beta.4", "v12.16.15-beta.4"]) == "v2.16.15-beta.1",
      "betas of other versions do not count")

# ── What is left to release ─────────────────────────────────────────────
check(rp.unreleased(["chore: bump version to 2.16.14 [skip ci]", ""]) == [], "the bump commit is nothing to release")
check(rp.unreleased(["chore: bump version to 1 [skip ci]", "fix: a"]) == ["fix: a"], "a fix is")

# ── decide ──────────────────────────────────────────────────────────────
for when in (MON_NOON, TUE):
    check(rp.decide("push", when, "", "", PENDING) == ("beta", ""), "a push to main makes a beta, on any day")
check(rp.decide("push", TUE, "", "#12: fix crash", PENDING) == ("stable", "hotfix: PR #12: fix crash"),
      "a push of a pull request labelled hotfix makes a stable release at once, with the PR as the reason")

check(rp.decide("schedule", MON_NOON, "", "", PENDING) == ("stable", "Monday release"),
      "the Monday schedule releases what was merged")
check(rp.decide("schedule", MON_NOON, "", "", [])[0] == "none", "and nothing when nothing was merged")
check(rp.decide("schedule", TUE, "", "", PENDING)[0] == "none", "a schedule that runs outside Monday releases nothing")

check(rp.decide("workflow_dispatch", MON_NOON, "", "", PENDING) == ("stable", "Monday release"),
      "a dispatch on Monday needs no reason")
check(rp.decide("workflow_dispatch", TUE_EARLY_UTC, "", "", PENDING)[0] == "stable",
      "Monday is Brasília's: Tuesday 02:30 UTC is still Monday there")
for when, what in ((TUE, "Tuesday"), (MON_EARLY_UTC, "Monday 02:00 UTC, still Sunday in Brasília")):
    try:
        rp.decide("workflow_dispatch", when, "  ", "", PENDING)
        refused = False
    except ValueError as err:
        refused = "hotfix_reason" in str(err) and "hotfix" in str(err)
    check(refused, "a dispatch on %s with no reason is refused, and says how to ship a hotfix" % what)
check(rp.decide("workflow_dispatch", TUE, " crash on login ", "", PENDING) == ("stable", "hotfix: crash on login"),
      "with a reason it releases and records the reason")
check(rp.decide("workflow_dispatch", TUE, "x", "", [])[0] == "none", "a dispatch with nothing merged releases nothing")
check(rp.decide("pull_request", MON_NOON, "x", "#1: y", PENDING)[0] == "none", "a pull request never releases")

# ── The script, run for real ────────────────────────────────────────────
git = shutil.which("git")
check(git is not None, "git is available")
script = os.path.join(os.path.dirname(os.path.abspath(__file__)), "release_plan.py")
work = tempfile.mkdtemp(prefix="guildos-plan-")
try:
    def g(*args):
        subprocess.run([git, "-c", "user.name=t", "-c", "user.email=t@example.invalid", "-c", "commit.gpgsign=false",
                        *args], cwd=work, check=True, capture_output=True)

    def run(*args, **env):
        e = dict(os.environ, **env)
        return subprocess.run([sys.executable, "-I", script, *args], cwd=work, env=e, capture_output=True, text=True)

    g("init", "-q")
    g("commit", "-q", "--allow-empty", "-m", "fix: first")
    g("tag", "v1.4.2")
    g("commit", "-q", "--allow-empty", "-m", "chore: bump version to 1.4.2 [skip ci]")
    out = run("decide", EVENT="schedule", NOW=MON_NOON.isoformat())
    check(out.returncode == 0 and "channel=none" in out.stdout.split("\n"),
          "only the bump commit since the tag: Monday releases nothing: %r" % out.stdout)
    g("commit", "-q", "--allow-empty", "-m", "feat(ui): new")
    g("tag", "v1.5.0-beta.1")
    check(run("version").stdout.strip() == "1.5.0", "the script bumps the weekly from the latest stable tag")
    check(run("version", "hotfix").stdout.strip() == "1.4.3", "and a hotfix's by a patch")
    check(run("beta").stdout.strip() == "v1.5.0-beta.2", "and names the next beta past the one already cut")
    out = run("decide", EVENT="schedule", NOW=MON_NOON.isoformat())
    check(out.stdout.split("\n")[:3] == ["channel=stable", "kind=weekly", "reason=Monday release"],
          "Monday: %r" % out.stdout)
    out = run("decide", EVENT="workflow_dispatch", NOW=TUE.isoformat(), HOTFIX_REASON="")
    check(out.returncode == 1 and "Mondays only" in out.stderr and out.stdout == "",
          "a Tuesday dispatch with no reason fails the step, with the rule on stderr")
    out = run("decide", EVENT="workflow_dispatch", NOW=TUE.isoformat(), HOTFIX_REASON="crash\nchannel=beta")
    check(out.returncode == 0 and out.stdout.split("\n")[:4] == ["channel=stable", "kind=hotfix",
                                                                  "reason=hotfix: crash channel=beta", ""],
          "a reason with a newline stays on its own line and cannot add an output: %r" % out.stdout)
    g("commit", "-q", "--allow-empty", "-m", "fix: urgent")
    g("tag", "v1.4.3")
    check(run("beta").stdout.strip() == "v1.5.0-beta.2" and run("version").stdout.strip() == "1.5.0",
          "a hotfix (1.4.3) leaves the next weekly 1.5.0, and its betas go on from where they were")
    # Two merges, the newer one's beta cut first: the older one gets none, or older code would carry the
    # higher number (v2.18.0-beta.6 was cut from the commit before v2.18.0-beta.5's).
    g("commit", "-q", "--allow-empty", "-m", "fix: merged first")
    g("commit", "-q", "--allow-empty", "-m", "fix: merged second")
    newer = subprocess.run([git, "rev-parse", "HEAD"], cwd=work, capture_output=True, text=True).stdout.strip()
    g("tag", "-a", "v1.5.0-beta.2", "-m", "Beta")
    check(run("beta").stdout.strip() == "v1.5.0-beta.3", "a re-run on the tagged commit itself still cuts a beta")
    g("checkout", "-q", "HEAD~1")
    out = run("beta")
    check(out.returncode == 0 and out.stdout == "" and "v1.5.0-beta.2" in out.stderr,
          "a commit a later one's beta already holds gets no beta: %r %r" % (out.stdout, out.stderr))
    g("tag", "-d", "v1.5.0-beta.2")
    check(run("beta").stdout.strip() == "v1.5.0-beta.2", "with no such beta it gets the next one")
    g("tag", "v1.5.0", newer)
    check(run("beta").stdout == "", "nor one that a stable release cut after it already holds")
    g("tag", "-d", "v1.5.0")
    g("tag", "nightly", newer)
    check(run("beta").stdout.strip() == "v1.5.0-beta.2", "a tag that is no version does not count")
    g("checkout", "-q", newer)
    out = run()
    check(out.returncode == 0 and "usage" in out.stdout, "with no arguments (CI's tools loop) it prints usage and passes")
finally:
    shutil.rmtree(work, ignore_errors=True)

print("release_plan: %d checks passed" % checks)
