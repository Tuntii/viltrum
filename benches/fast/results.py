"""Which commits benches/fast measures, the result store, and what the page shows.

  results.py pending --repo R --results F --setup S   hashes still to measure, oldest first
  results.py add     --results F                      merge one measure.sh line from stdin
  results.py publish --repo R --results F --out O [--page T]
                                                      write the page's results.json, and
                                                      with T (page/index.html) index.html
                                                      beside it with the table filled in,
                                                      and chart.svg (README, og:image)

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


def num(n):
    return f"{n:,}".replace(",", " ")


def chart_svg(page, key="baseline"):
    """A 1200x630 card of one scenario's Ir/request over every measured commit,
    oldest left: the README's image and, as PNG, the page's og:image. None
    while fewer than two commits are measured."""
    ok = [c for c in reversed(page["commits"]) if c["status"] == "ok" and key in c["ir"]] if page else []
    if len(ok) < 2:
        return None
    vals = [c["ir"][key] for c in ok]
    first, last = vals[0], vals[-1]
    pct = (last - first) / first * 100
    x0, x1, y0, y1 = 72, 1128, 540, 340  # plot box: left, right, bottom, top
    lo, hi = min(vals), max(vals)
    x = lambda i: x0 + i * (x1 - x0) / (len(vals) - 1)
    y = lambda v: y0 - (v - lo) * (y0 - y1) / ((hi - lo) or 1)
    pts = " ".join(f"{x(i):.1f},{y(v):.1f}" for i, v in enumerate(vals))
    # a datasheet figure, like the site: black print on white, narrow type
    font = "font-family=\"'Archivo Narrow', 'Arial Narrow', 'Liberation Sans Narrow', 'DejaVu Sans Condensed', Arial, sans-serif\""
    marks = []
    for i, c in enumerate(ok):
        v = c.get("version", "")
        if v.endswith(".0.0"):  # majors only: the rest would crowd the axis
            marks.append(f'<line x1="{x(i):.1f}" y1="{y1 - 16}" x2="{x(i):.1f}" y2="{y0}" stroke="#111111" stroke-width="2" stroke-dasharray="6 6"/>'
                         f'<text x="{x(i):.1f}" y="{y1 - 26}" fill="#111111" font-size="20" font-weight="600" text-anchor="middle">{html.escape(v)}</text>')
    grid = "".join(f'<line x1="{x0}" y1="{gy:.1f}" x2="{x1}" y2="{gy:.1f}" stroke="#c4c4c4" stroke-width="1"/>'
                   for gy in (y1, (y0 + y1) / 2, y0))
    # ImageMagick draws the PNG: no tspan, no letter-spacing, an ASCII sign
    sign = "-" if pct < 0 else "+"
    date = html.escape(ok[-1]["date"][:10])
    return f"""<svg xmlns="http://www.w3.org/2000/svg" width="1200" height="630" viewBox="0 0 1200 630" {font}>
<rect width="1200" height="630" fill="#ffffff"/>
<rect x="2" y="2" width="1196" height="626" fill="none" stroke="#111111" stroke-width="4"/>
<text x="72" y="82" fill="#111111" font-size="36" font-weight="600">Viltrum</text>
<text x="1128" y="82" fill="#4a4a4a" font-size="24" text-anchor="end">Performance characteristics</text>
<line x1="2" y1="112" x2="1198" y2="112" stroke="#111111" stroke-width="3"/>
<text x="72" y="218" fill="#111111" font-size="96" font-weight="600">{sign}{abs(pct):.0f}%</text>
<text x="72" y="262" fill="#4a4a4a" font-size="26">instructions per request since {SINCE} ({num(first)} to {num(last)}), {key}</text>
{grid}{''.join(marks)}
<polyline points="{pts}" fill="none" stroke="#111111" stroke-width="4" stroke-linejoin="round" stroke-linecap="round"/>
<circle cx="{x(len(vals) - 1):.1f}" cy="{y(last):.1f}" r="9" fill="#ffffff" stroke="#111111" stroke-width="4"/>
<line x1="2" y1="568" x2="1198" y2="568" stroke="#111111" stroke-width="2"/>
<text x="72" y="606" fill="#4a4a4a" font-size="20">callgrind, one worker, one keep-alive connection · {len(vals)} commits · {date}</text>
<text x="1128" y="606" fill="#111111" font-size="20" font-weight="600" text-anchor="end">v.rustapi.cloud/fast</text>
</svg>
"""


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
        www = os.path.dirname(os.path.abspath(a.out))
        with open(a.page, encoding="utf-8") as f:
            write_atomic(os.path.join(www, "index.html"), render_page(f.read(), page))
        svg = chart_svg(page)
        if svg:
            write_atomic(os.path.join(www, "chart.svg"), svg)


if __name__ == "__main__":
    main()
