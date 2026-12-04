import json
import os
import sys
import tempfile
import unittest

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import results  # noqa: E402

LOG = [
    ("a", "2026-10-29T10:00:00+03:00", "Merge pull request #109 from Tuntii/docs/readme-oss"),
    ("b", "2026-10-30T10:00:00+03:00", "Merge pull request #110 from Tuntii/feat/jsonenc-types"),
    ("c", "2026-10-30T10:05:00+03:00", "chore(release): 1.14.0 [skip ci]"),
]


def ok(h, setup, base=100):
    return {"hash": h, "setup": setup, "status": "ok", "ir": {"baseline": base}, "rps": {"baseline": 1}}


class ResultsTest(unittest.TestCase):
    def test_release_commits_dropped_and_version_attached(self):
        commits = results.select_commits(LOG)
        self.assertEqual([c["hash"] for c in commits], ["a", "b"])
        self.assertEqual(commits[1]["version"], "v1.14.0")
        self.assertNotIn("version", commits[0])

    def test_pending_skips_same_setup_only(self):
        commits = results.select_commits(LOG)
        have = [ok("a", "1")]
        self.assertEqual(results.pending(commits, have, "1"), ["b"])
        self.assertEqual(results.pending(commits, have, "2"), ["a", "b"])

    def test_publish_prefers_complete_newer_setup(self):
        commits = results.select_commits(LOG)
        have = [ok("a", "1"), ok("b", "1"), ok("a", "2", 90), ok("b", "2", 80)]
        out = results.publish(commits, have)
        self.assertEqual(out["setup"], "2")
        self.assertEqual([c["hash"] for c in out["commits"]], ["b", "a"])
        self.assertEqual(out["commits"][0]["ir"]["baseline"], 80)
        self.assertEqual(out["commits"][0]["version"], "v1.14.0")

    def test_publish_falls_back_while_new_setup_incomplete(self):
        commits = results.select_commits(LOG)
        have = [ok("a", "1"), ok("b", "1"), ok("a", "2")]
        self.assertEqual(results.publish(commits, have)["setup"], "1")

    def test_publish_partial_newest_setup_when_none_complete(self):
        # the very first backfill: show what is measured so far, one setup only
        commits = results.select_commits(LOG)
        out = results.publish(commits, [ok("a", "1"), ok("a", "2", 90)])
        self.assertEqual(out["setup"], "2")
        self.assertEqual([c["hash"] for c in out["commits"]], ["a"])

    def test_publish_none_without_results(self):
        self.assertIsNone(results.publish(results.select_commits(LOG), []))

    def test_publish_compares_setups_as_numbers(self):
        commits = results.select_commits(LOG)[:1]
        have = [ok("a", "9"), ok("a", "10", 5)]
        self.assertEqual(results.publish(commits, have)["setup"], "10")

    def test_publish_drops_commits_not_on_main(self):
        commits = results.select_commits(LOG)
        have = [ok("a", "1"), ok("b", "1"), ok("gone", "1")]
        hashes = [c["hash"] for c in results.publish(commits, have)["commits"]]
        self.assertNotIn("gone", hashes)

    def test_failed_commit_published_with_status(self):
        commits = results.select_commits(LOG)
        have = [ok("a", "1"), {"hash": "b", "setup": "1", "status": "build_failed"}]
        out = results.publish(commits, have)
        self.assertEqual(out["commits"][0]["status"], "build_failed")
        self.assertNotIn("ir", out["commits"][0])

    def test_add_replaces_same_hash_and_setup(self):
        have = [ok("a", "1", 100), ok("a", "2", 100)]
        have = results.add(have, ok("a", "1", 50))
        self.assertEqual(len(have), 2)
        self.assertEqual([r["ir"]["baseline"] for r in have if r["setup"] == "1"], [50])

    def test_run_failed_is_retried_up_to_three_attempts(self):
        commits = results.select_commits(LOG)[:1]
        fail = {"hash": "a", "setup": "1", "status": "run_failed"}
        have = []
        for want in (["a"], ["a"], []):
            have = results.add(have, dict(fail))
            self.assertEqual(results.pending(commits, have, "1"), want)
        self.assertEqual(have[0]["attempts"], 3)

    def test_ok_after_run_failed_is_final(self):
        commits = results.select_commits(LOG)[:1]
        have = results.add([], {"hash": "a", "setup": "1", "status": "run_failed"})
        have = results.add(have, ok("a", "1"))
        self.assertEqual(results.pending(commits, have, "1"), [])

    def test_build_failed_is_not_retried(self):
        commits = results.select_commits(LOG)[:1]
        have = results.add([], {"hash": "a", "setup": "1", "status": "build_failed"})
        self.assertEqual(results.pending(commits, have, "1"), [])

    def test_render_page_writes_the_table_for_readers_without_scripts(self):
        template = open(os.path.join(os.path.dirname(os.path.abspath(__file__)), "page", "index.html"), encoding="utf-8").read()
        page = {"setup": "2", "commits": [
            {"hash": "b" * 40, "date": "2026-12-04T10:00:00+03:00", "subject": "perf: <fast>", "version": "v2.0.3",
             "status": "ok", "ir": {"baseline": 4227, "json": 392181}, "rps": {}},
            {"hash": "a" * 40, "date": "2026-12-03T10:00:00+03:00", "subject": "x", "status": "build_failed"},
        ]}
        out = results.render_page(template, page)
        self.assertIn('<th class="num">baseline</th><th class="num">json</th>', out)
        self.assertIn('<td class="num">4 227</td><td class="num">392 181</td>', out)
        self.assertIn("perf: &lt;fast&gt;", out)
        self.assertIn('<span class="badge">v2.0.3</span>', out)
        self.assertIn('colspan="2">build failed</td>', out)
        self.assertIn('<span id="count">2</span>', out)
        self.assertNotIn("Could not load", out.split("<script")[0])
        self.assertIn('<tbody id="rows"></tbody>', results.render_page(template, None))

    def test_chart_svg_shows_the_change_since_the_first_commit(self):
        mk = lambda h, b, v=None: {"hash": h * 40, "date": "2026-12-04T10:00:00+03:00", "subject": "s",
                                   "status": "ok", "ir": {"baseline": b}, "rps": {}, **({"version": v} if v else {})}
        page = {"setup": "2", "commits": [mk("c", 4000, "v2.0.0"), {"hash": "b" * 40, "status": "build_failed"}, mk("a", 8000)]}
        svg = results.chart_svg(page)
        self.assertIn(">-50%</text>", svg)
        self.assertIn("since v1.0.0", svg)
        self.assertIn(">v2.0.0</text>", svg)
        self.assertIn("2 commits", svg)
        self.assertIsNone(results.chart_svg({"setup": "2", "commits": [mk("a", 1)]}))
        self.assertIsNone(results.chart_svg(None))

    def test_write_json_atomic_leaves_no_temp(self):
        with tempfile.TemporaryDirectory() as d:
            p = os.path.join(d, "results.json")
            results.write_json_atomic(p, {"x": 1})
            self.assertEqual(os.listdir(d), ["results.json"])
            with open(p) as f:
                self.assertEqual(json.load(f), {"x": 1})


if __name__ == "__main__":
    unittest.main()
