import os
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

import notes


class ReleaseNotesTest(unittest.TestCase):
  def test_summary(self):
    changes = ["fix: 부팅 오류 수정\n\nFix boot issues", "부팅 오류 수정 (1.0.68)", "시험 보강", "화면 표시 변경 @everyone"]
    text = notes.render(changes, 5, "1.0.68", "a"*40, "b"*40)
    self.assertIn("KovaLink 1.0.68", text)
    self.assertEqual(text.count("1.0.68"), 1)
    self.assertIn("janpoo6427/kovalink/compare/", text)
    self.assertEqual(text.count("부팅 오류 수정"), 1)
    self.assertIn("화면과 알림", text)
    self.assertIn("커밋 5개", text)
    for value in ["Merge", "시험 보강", "@", "Fix boot"]:
      self.assertNotIn(value, text)

  def test_limit(self):
    changes = [f"{topic} {i} " + "🚗"*200 for topic in notes.TOPICS for i in range(10)]
    self.assertLessEqual(len(notes.render(changes, 60, "1.0.68", "a"*40, "b"*40).encode("utf-16-le")), 4000)

  @patch("notes.play.git")
  def test_range(self, git):
    git.side_effect = ["a"*40, "104", "version: 1.0.68+70", "b"*40 + "\tVPN 연결 개선\n" + "c"*40 + "\tFix display"]
    self.assertEqual(notes.changes_for_range("a"*40, "d"*40), (["VPN 연결 개선", "Fix display"], 104, "1.0.68"))

  @patch("notes.play.git")
  def test_invalid_range(self, git):
    with self.assertRaises(SystemExit):
      notes.changes_for_range("HEAD", "b"*40)
    git.assert_not_called()
    git.return_value = "c"*40
    with self.assertRaises(SystemExit):
      notes.changes_for_range("a"*40, "b"*40)

  @patch("notes.github")
  def test_rerun(self, api):
    with patch.dict(os.environ, GITHUB_RUN_ATTEMPT="2", GITHUB_RUN_ID="10"):
      for status in ("failure", "success"):
        api.return_value = {"jobs": [{"steps": [{"name": "Post release notes", "conclusion": status}]}]}
        self.assertEqual(notes.already_posted(), status == "success")

  @patch("builtins.print")
  @patch("notes.request")
  def test_delivery(self, api, _print):
    with tempfile.TemporaryDirectory() as tmp, patch.dict(os.environ, GITHUB_EVENT_NAME="workflow_dispatch",
        DISCORD_WEBHOOK="https://discord.com/api/webhooks/123/test", GITHUB_REF="refs/heads/release", RUNNER_TEMP=tmp):
      api.return_value = {"type": 1, "channel_id": notes.CHANNEL, "id": "1", "name": "KovaLink Release"}
      notes.discord(False)
      with self.assertRaises(SystemExit):
        notes.discord(True)
      os.environ["GITHUB_EVENT_NAME"] = "push"
      api.return_value["channel_id"] = "wrong"
      with self.assertRaises(SystemExit):
        notes.discord(True)
      self.assertTrue(all(not c.kwargs for c in api.call_args_list))
      api.return_value["channel_id"] = notes.CHANNEL
      Path(tmp, "notes.txt").write_text("test")
      notes.discord(True)
      self.assertEqual(api.call_args.kwargs["payload"], {"content": "test", "allowed_mentions": {"parse": []}})
      self.assertTrue(api.call_args.args[0].endswith("?wait=true"))
