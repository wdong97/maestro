"""Tests for bin/cb's handle healing, session backfill and revive. Run: python3 -m unittest discover tests"""

import argparse
import importlib.machinery
import importlib.util
import io
import json
import os
import sys
import tempfile
import time
import unittest
from contextlib import redirect_stdout
from pathlib import Path
from unittest import mock

ROOT = Path(__file__).resolve().parent.parent
REG = tempfile.mkdtemp(prefix="cb-test-registry-")  # never the live registry
os.environ.update(CB_REGISTRY=REG, CB_CONFIG=os.devnull, CB_MACHINE="wsl01")
loader = importlib.machinery.SourceFileLoader("cb", str(ROOT / "bin" / "cb"))
spec = importlib.util.spec_from_loader("cb", loader)
cb = importlib.util.module_from_spec(spec)
loader.exec_module(cb)
cb.QUEUE_DIR = Path(REG) / "queue"  # lock files stay in the temp dir
cb.IS_MAC = False  # the tests model the WSL box, whatever host runs them

RECORDED = json.loads((ROOT / "tests" / "fixtures" / "cb_terminal_list.json").read_text())
TERMS = {t["handle"]: t for t in RECORDED["result"]["terminals"]}


def entry(label, terminal, session="", agent="", **more):
    return {"label": label, "machine": "wsl01", "terminal": terminal, "scope": "test",
            "session": session, "agent": agent, **more}


class ResolveTerminal(unittest.TestCase):
    def test_live_handle_is_kept(self):
        self.assertEqual(cb.resolve_terminal(entry("wsl01/builder", "term_new-orch"), TERMS, set()),
                         ("term_new-orch", ""))

    def test_stale_handle_one_title_match(self):
        handle, how = cb.resolve_terminal(entry("wsl01/orchestrator", "term_old"), TERMS, set())
        self.assertEqual((handle, how), ("term_new-orch", "found by tab title"))

    def test_disconnected_handle_counts_as_stale(self):
        handle, how = cb.resolve_terminal(entry("wsl01/builder", "term_old-dead"), TERMS, set())
        self.assertEqual(handle, "term_new-builder")

    def test_two_title_matches_never_guess(self):
        handle, how = cb.resolve_terminal(entry("wsl01/twin", "term_old"), TERMS, set())
        self.assertIsNone(handle)
        self.assertIn("2 tabs", how)

    def test_zero_matches(self):
        handle, how = cb.resolve_terminal(entry("wsl01/vanished", "term_old-dead", "s1"), TERMS, set(),
                                          lambda h: None)
        self.assertIsNone(handle)
        self.assertIn("no tab titled", how)

    def test_falls_back_to_session_id(self):
        handle, how = cb.resolve_terminal(entry("wsl01/renamed", "term_old", "s1"), TERMS, set(),
                                          {"term_new-noid": "s1"}.get)
        self.assertEqual((handle, how), ("term_new-noid", "found by agent session id"))

    def test_empty_session_id_never_matches_by_session(self):
        handle, _ = cb.resolve_terminal(entry("wsl01/renamed", "term_old", ""), TERMS, set(), lambda h: "")
        self.assertIsNone(handle)

    def test_title_and_session_pointing_at_different_tabs_never_guess(self):
        handle, how = cb.resolve_terminal(entry("wsl01/builder", "term_old", "s1"), TERMS, set(),
                                          {"term_new-noid": "s1"}.get)
        self.assertIsNone(handle)
        self.assertIn("not guessing", how)

    def test_handle_held_by_another_entry_is_skipped(self):
        handle, _ = cb.resolve_terminal(entry("wsl01/orchestrator", "term_old"), TERMS, {"term_new-orch"})
        self.assertIsNone(handle)


class Helpers(unittest.TestCase):
    def test_bare_shell_prompt(self):
        for line in ("wdong@box:~/w$", "user@mac dir %", "root@box:/#"):
            self.assertTrue(cb.SHELL_PROMPT.match(line), line)
        for line in ("wdong@box:~$ echo 100%", "wdong@box:~$ ls", "db=#", ">>>", "\u276f", "Failed to connect to bus"):
            self.assertFalse(cb.SHELL_PROMPT.match(line), line)

    def test_codex_resume_last_is_not_a_session_id(self):
        argv = [b"codex", b"resume", b"--last"]
        self.assertEqual(cb._session_id(1, "codex", argv, {}), ("", ""))
        self.assertEqual(cb._session_id(1, "codex", [b"codex", b"resume", b"abc"], {}), ("", "abc"))

    def test_launch_id_never_overwrites_a_saved_session(self):
        e = entry("wsl01/x", "t", "B", "claude", cwd="/w")
        self.assertFalse(cb.backfill(e, {"agent": "claude", "session": "", "launched": "A", "cwd": "/w"}))
        e = entry("wsl01/x", "t", "", "", cwd="")
        self.assertTrue(cb.backfill(e, {"agent": "claude", "session": "", "launched": "A", "cwd": "/w"}))
        self.assertEqual(e["session"], "A")

    def test_launch_flags_keep_mode_drop_session_and_orca_pane(self):
        codex = ["--no-daemon", "-c", "shell_environment_policy.set.ORCA_TERMINAL_HANDLE='term_old'",
                 "-c", "disable_paste_burst=true", "resume", "01a2"]
        self.assertEqual(cb.launch_flags("codex", codex), ["--no-daemon", "-c", "disable_paste_burst=true"])
        claude = ["--permission-mode", "plan", "--effort", "medium", "--resume", "ea90"]
        self.assertEqual(cb.launch_flags("claude", claude), ["--permission-mode", "plan", "--effort", "medium"])

    def test_backfill_changes_identity_together(self):
        e = entry("wsl01/x", "t", "old", "claude", cwd="/old")
        self.assertTrue(cb.backfill(e, {"agent": "codex", "session": "new", "cwd": ""}))
        self.assertEqual((e["agent"], e["session"], e["cwd"]), ("codex", "new", ""))
        e = entry("wsl01/x", "t", "old", "claude", cwd="/old")
        self.assertFalse(cb.backfill(e, {"agent": "codex", "session": "", "cwd": "/new"}))


class Registry(unittest.TestCase):
    def setUp(self):
        for f in Path(REG).glob("*.json"):
            f.unlink()
        self.patches = [mock.patch.object(cb, "sync"), mock.patch.object(cb, "REMOTES", {}),
                        mock.patch.object(cb, "run_orca", side_effect=AssertionError("no Orca calls"))]
        for p in self.patches:
            p.start()

    def tearDown(self):
        for p in self.patches:
            p.stop()

    def stored(self, label):
        return json.loads((Path(REG) / f"{label.replace('/', '__')}.json").read_text())

    def test_stale_handle_is_healed_and_saved(self):
        cb.save(entry("wsl01/orchestrator", "term_old", "s1", "claude"))
        with mock.patch.object(cb, "terminals", return_value=TERMS), \
                mock.patch.object(cb, "_local_agent", return_value=None):
            entries, _ = cb.live_roster()
        self.assertEqual(entries[0]["state"], "idle")
        self.assertIn("registry updated", entries[0]["heal"])
        self.assertEqual(self.stored("wsl01/orchestrator")["terminal"], "term_new-orch")
        self.assertNotIn("state", self.stored("wsl01/orchestrator"))
        cb.sync.assert_called_with("push")

    def test_ambiguous_title_is_reported_not_saved(self):
        cb.save(entry("wsl01/twin", "term_old"))
        with mock.patch.object(cb, "terminals", return_value=TERMS), \
                mock.patch.object(cb, "_local_agent", return_value=None):
            entries, _ = cb.live_roster()
        self.assertEqual(entries[0]["state"], "gone")
        self.assertTrue(entries[0]["ambiguous"])
        self.assertEqual(self.stored("wsl01/twin")["terminal"], "term_old")

    def test_no_terminal_list_heals_nothing(self):
        cb.save(entry("wsl01/orchestrator", "term_old"))
        with mock.patch.object(cb, "terminals", return_value=None):  # Orca did not answer
            entries, _ = cb.live_roster()
        self.assertTrue(entries[0]["ambiguous"])
        self.assertEqual(self.stored("wsl01/orchestrator")["terminal"], "term_old")

    def test_zero_terminals_is_gone_not_ambiguous(self):
        cb.save(entry("wsl01/orchestrator", "term_old"))
        with mock.patch.object(cb, "terminals", return_value={}):  # Orca answered: no tabs at all
            entries, _ = cb.live_roster()
        self.assertEqual(entries[0]["state"], "gone")
        self.assertFalse(entries[0]["ambiguous"])

    def test_title_match_running_another_session_is_rejected(self):
        cb.save(entry("wsl01/orchestrator", "term_old", "s1", "claude"))
        other = {"agent": "claude", "session": "s2", "cwd": "/w"}
        with mock.patch.object(cb, "terminals", return_value=TERMS), \
                mock.patch.object(cb, "_local_agent", return_value=other):
            entries, _ = cb.live_roster()
        self.assertEqual(self.stored("wsl01/orchestrator")["terminal"], "term_old")
        self.assertEqual(self.stored("wsl01/orchestrator")["session"], "s1")

    def test_dry_run_roster_writes_nothing(self):
        cb.save(entry("wsl01/orchestrator", "term_old"))
        with mock.patch.object(cb, "terminals", return_value=TERMS), \
                mock.patch.object(cb, "_local_agent", return_value=None):
            entries, _ = cb.live_roster(write=False)
        self.assertEqual(entries[0]["terminal"], "term_new-orch")
        self.assertEqual(self.stored("wsl01/orchestrator")["terminal"], "term_old")
        cb.sync.assert_not_called()

    def test_heal_does_not_undo_a_concurrent_unregister(self):
        cb.save(entry("wsl01/orchestrator", "term_old"))
        path = Path(REG) / "wsl01__orchestrator.json"
        with mock.patch.object(cb, "terminals", side_effect=lambda m: path.unlink() or TERMS), \
                mock.patch.object(cb, "_local_agent", return_value=None):
            cb.live_roster()
        self.assertFalse(path.exists())

    def test_empty_session_is_backfilled(self):
        cb.save(entry("wsl01/builder", "term_new-builder"))
        seen = {"agent": "claude", "session": "s9", "cwd": "/w"}
        with mock.patch.object(cb, "terminals", return_value=TERMS), \
                mock.patch.object(cb, "_local_agent", return_value=seen):
            entries, _ = cb.live_roster()
        self.assertEqual(entries[0]["state"], "idle")  # Orca lost the identity; the process runs
        self.assertEqual({k: self.stored("wsl01/builder")[k] for k in seen}, seen)

    def test_register_stores_codex_session_over_inherited_claude(self):
        env = {"ORCA_TERMINAL_HANDLE": "term_x", "CODEX_THREAD_ID": "c1", "CLAUDE_CODE_SESSION_ID": "k1"}
        with mock.patch.dict(os.environ, env), mock.patch.object(cb, "run_orca", return_value=""), \
                redirect_stdout(io.StringIO()):
            cb.cmd_register(argparse.Namespace(label="wsl01/reg", scope="s", session=None))
        saved = self.stored("wsl01/reg")
        self.assertEqual((saved["agent"], saved["session"], saved["cwd"]), ("codex", "c1", os.getcwd()))


class ReviveDryRun(unittest.TestCase):
    """revive --dry-run over the recorded post-restart terminal list; nothing is typed or created."""

    def setUp(self):
        for f in Path(REG).glob("*.json"):
            f.unlink()
        for e in [entry("wsl01/orchestrator", "term_old1", "s-orch", "claude", cwd="/w"),
                  entry("wsl01/builder", "term_old2", "s-build", "claude", cwd="/w a", flags=["--effort", "high"]),
                  entry("wsl01/typing", "term_old3", "s-type", "claude"),
                  entry("wsl01/twin", "term_old4", "s-twin", "claude"),
                  entry("wsl01/vanished", "term_old-dead", "s-gone", "codex"),
                  entry("wsl01/noid", "term_new-noid")]:
            cb.save(e)
        screens = {"term_new-builder": (["$ claude", "Failed to connect to bus", "wdong@box:~/w$ "], ""),
                   "term_new-typing": (["wdong@box:~/w$ git sta"], "")}

        self.patches = [
            mock.patch.object(cb, "sync"), mock.patch.object(cb, "REMOTES", {}),
            mock.patch.object(cb, "terminals", return_value=TERMS),
            mock.patch.object(cb, "_local_agent", return_value=None),
            mock.patch.object(cb, "_agent_running", return_value=False),
            mock.patch.object(cb, "_read_input", side_effect=lambda t: screens.get(t["terminal"], (None, ""))),
            mock.patch.object(cb, "run_orca", side_effect=AssertionError("dry run must not call Orca")),
            mock.patch.object(cb, "QUEUE_DIR", Path(REG) / "queue"),
            mock.patch.object(cb, "_local_shell_idle", return_value=True),
        ]
        for p in self.patches:
            p.start()

    def tearDown(self):
        for p in self.patches:
            p.stop()

    def test_table(self):
        out = io.StringIO()
        with redirect_stdout(out):
            cb.cmd_revive(argparse.Namespace(labels=[], all=True, dry_run=True))
        rows = {line.split()[0]: line.split(None, 2)[1:] for line in out.getvalue().splitlines()}
        self.assertEqual(rows["wsl01/orchestrator"][0], "skipped")  # healed onto a running agent
        self.assertEqual(rows["wsl01/builder"][0], "would")
        self.assertIn("into term_new-builder: cd '/w a' && claude --effort high --resume s-build",
                      rows["wsl01/builder"][1])  # its own launch flags, no forced mode
        self.assertIn("someone may be typing", rows["wsl01/typing"][1])
        self.assertIn("not guessing", rows["wsl01/twin"][1])
        self.assertIn("titled wsl01/vanished: codex resume s-gone", rows["wsl01/vanished"][1])  # no flags known
        self.assertIn("resume s-gone", rows["wsl01/vanished"][1])
        self.assertIn("no saved session id", rows["wsl01/noid"][1])

    def test_other_machine_is_left_to_its_own_cb(self):
        cb.save({**entry("mac01/x", "term_gone", "s-mac", "claude"), "machine": "mac01"})
        out = io.StringIO()
        with mock.patch.object(cb, "REMOTES", {"mac01": "mac"}), redirect_stdout(out):
            cb.cmd_revive(argparse.Namespace(labels=["mac01/x"], all=False, dry_run=True))
        self.assertIn("run cb revive on mac01", out.getvalue())

    def test_busy_shell_is_not_typed_into(self):
        out = io.StringIO()
        with mock.patch.object(cb, "_local_shell_idle", return_value=False), redirect_stdout(out):
            cb.cmd_revive(argparse.Namespace(labels=["wsl01/builder"], all=False, dry_run=True))
        self.assertIn("someone may be typing", out.getvalue())

    def test_unknown_label_revives_nothing(self):
        with self.assertRaises(SystemExit):
            cb.cmd_revive(argparse.Namespace(labels=["wsl01/nope"], all=False, dry_run=True))


class StrayDraft(unittest.TestCase):
    """A short draft left unchanged for STALE_SECONDS is delivered over; real typing still wins."""

    def setUp(self):
        self.target = {"machine": "wsl01", "terminal": "term_draft"}
        cb._note_drafts(self.target, {"compose": "", "line": ""})
        self.screen = (["\u276f ", "\u2500" * 8], "")
        self.patches = [mock.patch.object(cb, "_agent_running", return_value=True),
                        mock.patch.object(cb, "_read_input", side_effect=lambda t: self.screen)]
        for p in self.patches:
            p.start()

    def tearDown(self):
        for p in self.patches:
            p.stop()

    def age_draft(self, seconds):
        path = cb._draft_file(self.target)
        seen = json.loads(path.read_text())
        path.write_text(json.dumps({k: {**d, "since": d["since"] - seconds} for k, d in seen.items()}))

    def test_claude_queued_placeholder_is_not_a_draft(self):
        self.screen = (["\u276f Press up to edit queued messages", "\u2500" * 8], "")
        self.assertIsNone(cb.input_state(self.target))

    def test_short_unchanged_compose_draft_is_stray_after_ten_minutes(self):
        self.screen = (["\u276f ", "\u2500" * 8], "sfSFa")
        self.assertEqual(cb.input_state(self.target), "someone is typing")
        self.age_draft(cb.STALE_SECONDS + 1)
        self.assertIsNone(cb.input_state(self.target))

    def test_changed_draft_restarts_the_clock(self):
        self.screen = (["\u276f "], "sfSF")
        cb.input_state(self.target)
        self.age_draft(cb.STALE_SECONDS + 1)
        self.screen = (["\u276f "], "sfSFa")
        self.assertEqual(cb.input_state(self.target), "someone is typing")

    def test_prompt_line_draft_is_never_stray(self):
        self.screen = (["\u276f a"], "")
        cb.input_state(self.target)
        self.age_draft(cb.STALE_SECONDS + 1)
        self.assertEqual(cb.input_state(self.target), "someone is typing")

    def test_fresh_draft_after_the_box_empties_does_not_inherit_the_old_age(self):
        self.screen = (["\u276f "], "a")
        cb.input_state(self.target)
        self.age_draft(cb.STALE_SECONDS + 1)
        self.screen = (["\u276f "], "")
        self.assertFalse(cb._on_line(self.target, "abc"))  # the box was seen empty
        self.screen = (["\u276f "], "a")
        self.assertEqual(cb.input_state(self.target), "someone is typing")

    def test_message_typed_after_a_stray_is_ours(self):
        self.screen = (["\u276f [cb#abc from x to y] hi"], "sfSFa")
        self.assertTrue(cb._on_line(self.target, "abc"))
        self.age_draft(cb.STALE_SECONDS + 1)
        self.assertEqual(cb.input_state(self.target, own="abc"), cb.STUCK)
        self.screen = (["\u276f a[Pasted text #1 +40 lines]"], "")
        self.assertIsNone(cb._on_line(self.target, "abc"))

    def test_long_or_spaced_draft_is_never_stray(self):
        for draft in ("abcdefghi", "fix it"):
            self.screen = (["\u276f "], draft)
            cb.input_state(self.target)
            self.age_draft(cb.STALE_SECONDS + 1)
            self.assertEqual(cb.input_state(self.target), "someone is typing", draft)

    def test_queue_held_behind_a_draft_is_stale(self):
        self.screen = (["\u276f "], "fix it")
        cb.input_state(self.target)
        rows = [{"id": "x", "text": "t", "target": self.target, "at": time.time() - cb.STALE_SECONDS - 60}]
        self.assertEqual(cb._stale_note(rows, self.target), "STALE 11m: held behind the draft 'fix it'")
        self.assertIsNone(cb._stale_note([{**rows[0], "at": time.time()}], self.target))
        self.screen = (["\u276f "], "")
        cb.input_state(self.target)  # box emptied: no longer held
        self.assertIsNone(cb._stale_note(rows, self.target))


if __name__ == "__main__":
    unittest.main()
