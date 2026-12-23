"""Which release a run of release.yml makes (issue #600): the addon reaches the stores on Mondays only,
unless it is an important hotfix (Daniel's rule, 2026-12-15).

    python3 tools/release_plan.py version [hotfix] the next stable version, X.Y.Z: the next weekly, or a hotfix's
    python3 tools/release_plan.py beta             the next beta tag, vX.Y.0-beta.N (of the next weekly); nothing
                                                   when a later commit's version already holds this commit
    python3 tools/release_plan.py decide           beta, stable or none (reads the env below)

`decide` reads EVENT (github.event_name), HOTFIX_REASON (the dispatch input), HOTFIX_PR (the merged pull
request's "#n: title" when it carries the `hotfix` label) and NOW (an ISO time, for tests; default now). It
prints `channel=...`, `kind=...` (weekly or hotfix) and `reason=...` lines for $GITHUB_OUTPUT, and exits 1 with the reason on stderr when a
stable release is asked for outside Monday without a hotfix reason.

- push to main: a beta, or a stable release at once when the merged pull request is labelled `hotfix`;
- schedule (Mondays): a stable release when anything was merged since the last one;
- workflow_dispatch: a stable release on a Monday, or on any day with a hotfix reason.

Versions (Daniel, 2026-12-15, issue #622): the Monday release is the next minor (2.16.14 -> 2.17.0; a breaking
change, the next major), a hotfix the next patch (2.17.0 -> 2.17.1), and the betas between are the next weekly's,
counted from the latest stable: 2.17.0-beta.N, and after 2.17.0 or 2.17.1, 2.18.0-beta.N.

Monday is Monday in Brasília (UTC-3, no daylight saving since 2019), so a dispatch on Sunday night there is
not taken for Monday. Tested by tools/release_plan_test.py.
"""
import datetime
import os
import re
import subprocess
import sys

STABLE = re.compile(r"^v(\d+)\.(\d+)\.(\d+)$")
VERSION = re.compile(r"^v\d+\.\d+\.\d+(-beta\.\d+)?$")
BRASILIA = datetime.timezone(datetime.timedelta(hours=-3))
MONDAY = 0
# A version bump commit is release.yml's own: it is not something to release.
HOUSEKEEPING = re.compile(r"^chore: bump version to ")


def git(*args):
    return subprocess.run(["git"] + list(args), capture_output=True, text=True, check=True).stdout


def latest_stable(tags):
    """The highest vX.Y.Z among the tags, beta and other suffixed tags skipped; None if there is none."""
    found = [tuple(int(p) for p in m.groups()) for m in (STABLE.match(t.strip()) for t in tags) if m]
    return "v%d.%d.%d" % max(found) if found else None


def next_version(latest, subjects, hotfix=False):
    """The version after `latest` (vX.Y.Z or None). A hotfix is the next patch; the weekly release is the next
    minor, or the next major when a commit since `latest` is a breaking change."""
    major, minor, patch = (int(p) for p in STABLE.match(latest or "v0.0.0").groups())
    if hotfix:
        return "%d.%d.%d" % (major, minor, patch + 1)
    if re.search(r"^(feat|feature)(\(.+\))?!:|BREAKING CHANGE", "\n".join(subjects), re.I | re.M):
        return "%d.0.0" % (major + 1)
    return "%d.%d.0" % (major, minor + 1)


def next_beta(version, tags):
    """vVERSION-beta.N, N one past the highest beta of that version (1 for the first)."""
    rx = re.compile(r"^v%s-beta\.(\d+)$" % re.escape(version))
    taken = [int(m.group(1)) for m in (rx.match(t.strip()) for t in tags) if m]
    return "v%s-beta.%d" % (version, max(taken, default=0) + 1)


def shipped_in(tags):
    """The version tags, beta or stable, cut from a commit after HEAD: each already holds HEAD's code. Two merges
    a minute apart reach the beta job in the order their lints finish, so the older one can come last, and a
    beta cut then would give older code the higher number. A tag on HEAD itself does not count: a re-run cuts
    the same code again."""
    head = git("rev-parse", "HEAD").strip()
    return [t for t in tags if VERSION.match(t) and git("rev-parse", "%s^{commit}" % t).strip() != head]


def unreleased(subjects):
    """The subjects that are something to release (the bump commits are not)."""
    return [s for s in subjects if s.strip() and not HOUSEKEEPING.match(s)]


def decide(event, now, reason, hotfix_pr, pending):
    """(channel, reason) for a run. channel is beta, stable or none; raises ValueError when a stable
    release is asked for outside Monday with no hotfix reason."""
    reason = (reason or "").strip()
    monday = now.astimezone(BRASILIA).weekday() == MONDAY
    if event == "push":
        if hotfix_pr:
            return "stable", "hotfix: PR %s" % hotfix_pr.strip()
        return "beta", ""
    if event == "schedule":
        if not monday:
            return "none", "the schedule ran outside Monday in Brasília"
        if not pending:
            return "none", "nothing merged since the last stable release"
        return "stable", "Monday release"
    if event == "workflow_dispatch":
        if not pending:
            return "none", "nothing merged since the last stable release"
        if reason:
            return "stable", "hotfix: %s" % reason
        if monday:
            return "stable", "Monday release"
        raise ValueError(
            "The addon is released on Mondays only. Outside Monday, run this again with the reason for the "
            "hotfix in 'hotfix_reason', or merge the fix with the 'hotfix' label.")
    return "none", "no release on %s" % event


def subjects_since(latest):
    log = git("log", "--pretty=format:%s", *(["%s..HEAD" % latest] if latest else []))
    return log.splitlines()


def main(argv):
    cmd = argv[1] if len(argv) > 1 else ""
    # CI's lint runs every tools/*.py with no arguments, and a failure there stops the release.
    if cmd not in ("version", "beta", "decide"):
        print("usage: python3 tools/release_plan.py version|beta|decide")
        return 0
    tags = git("tag", "--list").splitlines()
    latest = latest_stable(tags)
    subjects = subjects_since(latest)
    if cmd == "version":
        print(next_version(latest, subjects, hotfix=argv[2:3] == ["hotfix"]))
    elif cmd == "beta":
        shipped = shipped_in(git("tag", "--contains", "HEAD").splitlines())
        if shipped:
            sys.stderr.write("No beta: this commit is already in %s.\n" % ", ".join(shipped))
        else:
            print(next_beta(next_version(latest, subjects), tags))
    else:
        now = os.environ.get("NOW")
        now = datetime.datetime.fromisoformat(now) if now else datetime.datetime.now(datetime.timezone.utc)
        try:
            channel, reason = decide(os.environ.get("EVENT", ""), now, os.environ.get("HOTFIX_REASON"),
                                     os.environ.get("HOTFIX_PR"), unreleased(subjects))
        except ValueError as err:
            sys.stderr.write("%s\n" % err)
            return 1
        # One line each: a reason typed with a newline must not add an output of its own.
        print("channel=%s" % channel)
        print("kind=%s" % ("hotfix" if reason.startswith("hotfix:") else "weekly"))
        print("reason=%s" % " ".join(reason.split()))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
