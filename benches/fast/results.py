"""Which commits benches/fast measures, the result store, and what the page shows.

  results.py pending --repo R --results F --setup S   hashes still to measure, oldest first
  results.py add     --results F                      merge one measure.sh line from stdin
  results.py publish --repo R --results F --out O [--page T]
                                                      write the page's results.json, and
                                                      with T (page/index.html) index.html
                                                      beside it with the table filled in

The store holds every (hash, setup) ever measured. The page only gets a setup
whose results cover every commit, so the chart never mixes setups (README.md).
"""
import argparse
import html
import json
import os
import re
import subprocess
import sys
import tempfile

SINCE = "v1.0.0"
RELEASE = re.compile(r"^chore\(release\): (\S+)")


def select_commits(log):
    """log: (hash, iso_date, subject) oldest first. Drops release commits and
    puts their version on the commit before them."""
    out = []
    for h, date, subject in log:
        m = RELEASE.match(subject)
        if m:
            if out:
                out[-1]["version"] = "v" + m.group(1)
            continue
        out.append({"hash": h, "date": date, "subject": subject})
    return out


RETRIES = 3  # a run_failed may be the busy host, not the commit


def pending(commits, results, setup):
    done = {
        r["hash"] for r in results
        if r["setup"] == setup and (r["status"] != "run_failed" or r.get("attempts", 1) >= RETRIES)
    }
    return [c["hash"] for c in commits if c["hash"] not in done]


def add(results, line):
    key = (line["hash"], line["setup"])
    old = [r for r in results if (r["hash"], r["setup"]) == key]
    if line["status"] == "run_failed":
        line["attempts"] = (old[0].get("attempts", 1) if old else 0) + 1
    return [r for r in results if (r["hash"], r["setup"]) != key] + [line]


def publish(commits, results):
    """The newest setup that covers every commit, merged into the commits,
    newest first. While none does (the first backfill), the newest setup's
    commits so far; None without results."""
    by_setup = {}
    for r in results:
        by_setup.setdefault(r["setup"], {})[r["hash"]] = r
    if not by_setup:
        return None
    order = sorted(by_setup, key=int, reverse=True)
    complete = [s for s in order if all(c["hash"] in by_setup[s] for c in commits)]
    setup = (complete or order)[0]
    got = by_setup[setup]
    rows = [{**c, **{k: v for k, v in got[c["hash"]].items() if k not in ("hash", "setup")}}
            for c in reversed(commits) if c["hash"] in got]
    return {"setup": setup, "commits": rows}


# the page's scenarios (page/fast.js SCENARIOS): key and column label
SCENARIOS = [("baseline", "baseline"), ("json", "json"), ("json-plain", "json plain"), ("pipelined", "pipelined")]
REPO = "https://github.com/Tuntii/viltrum"


def render_page(template, page):
    """The page with the commit table written in, so that readers which run no
    script (link previews, crawlers, AI fetchers) see the numbers; fast.js
    redraws the table with deltas and adds the charts."""
    commits = page["commits"] if page else []
    scen = [(k, l) for k, l in SCENARIOS if any(c["status"] == "ok" and k in c["ir"] for c in commits)]
    esc = html.escape
    head = "".join(f'<th class="num">{esc(l)}</th>' for _, l in scen)
    rows = []
    for c in commits:
        badge = f'<span class="badge">{esc(c["version"])}</span>' if c.get("version") else ""
        cells = [
            f'<td class="hash"><a href="{REPO}/commit/{esc(c["hash"])}">{esc(c["hash"][:7])}</a></td>',
            f'<td class="date">{esc(c["date"][:10])}</td>',
            f'<td class="msg" title="{esc(c["subject"])}">{badge}<span>{esc(c["subject"])}</span></td>',
        ]
        if c["status"] == "ok":
            ir = [f"{c['ir'][k]:,}".replace(",", " ") if k in c["ir"] else "" for k, _ in scen]
            cells += [f'<td class="num">{n}</td>' for n in ir]
        else:
            cells.append(f'<td class="num status" colspan="{len(scen)}">{esc(c["status"].replace("_", " "))}</td>')
        rows.append("<tr>" + "".join(cells) + "</tr>")
    out = template.replace("<th>message</th>", "<th>message</th>" + head, 1)
    out = out.replace('<tbody id="rows"></tbody>', '<tbody id="rows">' + "".join(rows) + "</tbody>", 1)
    out = out.replace('<span id="count">0</span>', f'<span id="count">{len(commits)}</span>', 1)
    if page:
        out = out.replace('<span id="setup">?</span>', f'<span id="setup">{esc(page["setup"])}</span>', 1)
    return out


def write_atomic(path, text):
    d = os.path.dirname(os.path.abspath(path))
    fd, tmp = tempfile.mkstemp(dir=d, prefix=".tmp-")
    try:
        with os.fdopen(fd, "w", encoding="utf-8") as f:
            f.write(text)
        os.chmod(tmp, 0o644)
        os.replace(tmp, path)
    except BaseException:
        os.unlink(tmp)
        raise


def write_json_atomic(path, obj):
    d = os.path.dirname(os.path.abspath(path))
    fd, tmp = tempfile.mkstemp(dir=d, prefix=".tmp-")
    try:
        with os.fdopen(fd, "w") as f:
            json.dump(obj, f, separators=(",", ":"))
        os.chmod(tmp, 0o644)
        os.replace(tmp, path)
    except BaseException:
        os.unlink(tmp)
        raise


def git_log(repo, ref):
    out = subprocess.run(
        ["git", "-C", repo, "log", "--first-parent", "--reverse", "--format=%H%x09%cI%x09%s", f"{SINCE}..{ref}"],
        check=True, capture_output=True, text=True,
    ).stdout
    return [tuple(line.split("\t", 2)) for line in out.splitlines() if line]


def load(path):
    try:
        with open(path) as f:
            return json.load(f)
    except FileNotFoundError:
        return []


def main():
    p = argparse.ArgumentParser()
    p.add_argument("cmd", choices=["pending", "add", "publish"])
    p.add_argument("--repo")
    p.add_argument("--ref", default="origin/main")
    p.add_argument("--results", required=True)
    p.add_argument("--setup")
    p.add_argument("--out")
    p.add_argument("--page")
    a = p.parse_args()
    have = load(a.results)
    if a.cmd == "add":
        write_json_atomic(a.results, add(have, json.loads(sys.stdin.readline())))
        return
    commits = select_commits(git_log(a.repo, a.ref))
    if a.cmd == "pending":
        print("\n".join(pending(commits, have, a.setup)))
        return
    page = publish(commits, have)
    if page is not None:
        write_json_atomic(a.out, page)
    if a.page:
        with open(a.page, encoding="utf-8") as f:
            write_atomic(os.path.join(os.path.dirname(os.path.abspath(a.out)), "index.html"), render_page(f.read(), page))


if __name__ == "__main__":
    main()
