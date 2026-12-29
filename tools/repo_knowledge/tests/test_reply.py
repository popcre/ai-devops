"""A closing reply is held for what it does with a file, never for talking about one. All content is made up."""
from pathlib import Path
import subprocess
import tempfile
import unittest
from unittest.mock import patch

from tools.repo_knowledge import reply, stop


STATUS = r"""
Six sessions are running.
I added the 8 rows to `Rows for Sam - 2030.xlsx`. It still needs your approval, so please don't send it yet.
**File name:** `Rows for Sam - 2030.xlsx`, in your Dropbox `ai` folder. The check withdrew my earlier replies.
You — Q9: [Approve the finished clean-up file](https://example.com/page)
The corrected workbook is ready for your decision. Please don't send it until you approve it.
The clean-up file is unchanged and ready for your answer.
I reviewed ColdLion-import.xlsx.
Old.xlsx and New.xlsx both need your approval.
Old.xlsx and New.xlsx are ready for your approval.
The workbook is not ready yet.
I will tell you when the file is ready to send.
After your yes, you send it.
The file you sent Sam last week is fine.
Sam has not started the workbook sent December 22.
Nothing was sent or changed.
No rows were submitted.
Before the rows are submitted, the check must pass.
The comment was posted.
Request 12: it is now saved on AAA0001 in DesignFlow; I checked.
It is now saved on the item in DesignFlow.
The PR is submitted and its checks passed.
Two pull requests are merged and one is queued.
I sent the coordinator my answer.
If you already sent them that sheet, tell me so I can correct it.
""".strip().splitlines()
SHOWN = r"""
Done.
**Finished.** Anything else?
The workbook is ready.
The import ran. It is ready.
The file is saved in DesignFlow.
Regarding the workbook, it is ready in GitHub.
It is saved in GitHub.
It is saved now. The rest is in DesignFlow.
Attached is your spreadsheet.
Here is ColdLion-import.xlsx.
See out.csv for the rows.
The list is in gone.csv.
It is at /tmp/outbox.
Open C:\Users\me\Temp now.
Open [the rows](outbox).
I saved the **workbook**.
[Download](https://example.com/out.csv)
Old.xlsx needs your approval. New.xlsx is ready.
archive/out.xlsx needs your approval. current/out.xlsx is ready.
If you sent them nothing yet, the sheet is ready.
""".strip().splitlines()
READY = """
The clean-up file is approved and ready for you to send.
You — send the file to Sam before Wednesday.
- Send `Rows for Sam - 2030.xlsx` to Sam.
You can send out.xlsx now.
Out.xlsx is final. Send it to Sam.
out.xlsx is ready to send. The other one needs your approval.
Please don't send the old one. The new file is ready to send.
""".strip().splitlines()
SENT = """
Sent to the buyer.
I sent out.csv to the buyer.
I forwarded out.csv to Sam.
I already sent them that sheet.
I've uploaded it to the portal.
Before lunch I emailed the buyer.
Before lunch the rows were submitted.
Before the new rows are submitted, I emailed the buyer.
I checked whether we submitted the rows. We did.
No errors came up and the rows were submitted.
Two of them were uploaded to the portal.
The new codes have already been uploaded.
""".strip().splitlines()


class Guard:
    """Approves exact bytes, as the approved-file checker does."""

    def __init__(self, *approved: bytes):
        self.approved = approved

    def file_approved(self, attachment):
        return attachment.data in self.approved


class Reply(unittest.TestCase):
    def test_each_kind_of_reply(self):
        for expected, replies in (("", STATUS), ("shown", SHOWN), ("ready", READY), ("delivered", SENT)):
            for text in replies:
                with self.subTest(text):
                    self.assertEqual(reply.claim(text), expected)

    def test_only_an_approved_file_may_be_called_ready(self):
        name = "Rows for Sam - 2030.xlsx"
        text = f"The file is approved and ready for you to send: `{name}`, in your `ai` folder."
        with tempfile.TemporaryDirectory() as folder, patch.object(reply, "places", return_value=[Path(folder)]):
            def why(guard, message=text):
                return reply.refusal(message, folder, guard)

            self.assertIn("was not found", why(Guard(b"good")))
            path = Path(folder, name)
            path.write_bytes(b"good")
            self.assertEqual(why(Guard(b"good")), "")
            self.assertEqual(why(Guard(b"good"), f"It is ready to send: `{path}`"), "")
            for plain in (f"{name} is ready to send.", f"**{name} is ready to send.**", f"Ready to send: {path}"):
                self.assertEqual(why(Guard(b"good"), plain), "")
                self.assertIn("no current approval", why(Guard(), plain))
            self.assertIn("was not found", why(Guard(b"good"), f"{name} and gone.xlsx are ready to send."))
            short = Path(folder, "2030.xlsx")
            short.write_bytes(b"other")
            self.assertIn("no current approval", why(Guard(b"good"), f"{name} is ready to send."))
            short.unlink()
            self.assertIn("no current approval", why(Guard()))
            self.assertIn("not available", why(None))
            self.assertIn("does not name the file", why(Guard(b"good"), "The file is ready to send."))
            self.assertIn("delivered", why(Guard(b"good"), f"I sent `{name}` to the buyer."))
            self.assertIn("merchandise request", why(Guard(b"good"), text + "\ncreate|SP001|tabletop"))
            Path(folder, "other.xlsx").write_bytes(b"other")
            self.assertIn("no current approval", why(Guard(b"good"), text + " So is `other.xlsx`."))
            path.write_bytes(b"changed")
            self.assertIn("no current approval", why(Guard(b"good")))

    def test_leading_underscore_can_be_part_of_the_filename(self):
        with tempfile.TemporaryDirectory() as folder, patch.object(reply, "places", return_value=[Path(folder)]):
            Path(folder, "Final Report.xlsx").write_bytes(b"good")
            Path(folder, "_Final Report.xlsx").write_bytes(b"other")
            text = "_Final Report.xlsx is ready to send."
            self.assertIn("no current approval", reply.refusal(text, folder, Guard(b"good")))
            self.assertEqual(reply.refusal(text, folder, Guard(b"good", b"other")), "")

    def test_an_old_copy_with_the_same_name_is_not_approved(self):
        with tempfile.TemporaryDirectory() as one, tempfile.TemporaryDirectory() as two:
            Path(one, "a.xlsx").write_bytes(b"good")
            Path(two, "a.xlsx").write_bytes(b"old")
            with patch.object(reply, "places", return_value=[Path(one), Path(two)]):
                self.assertTrue(reply.refusal("a.xlsx is ready to send.", one, Guard(b"good")))

    def test_a_request_or_an_empty_reply_is_held(self):
        for text in ("", " \n", "create|SP001|tabletop", "Please add a garden group for Spruce Generic."):
            with self.subTest(text):
                self.assertTrue(reply.refusal(text, ".", None))

    def test_an_old_worktree_is_named(self):
        with tempfile.TemporaryDirectory() as folder:
            saved = Path(folder, "saved")
            with patch.object(stop, "location", return_value=saved), \
                    patch.object(stop.capture, "current_revision", return_value=None), \
                    patch.object(stop.capture, "official_revision", return_value="a" * 40):
                self.assertEqual(stop.why_unusable(Path(folder), "session"), "")
                saved.write_bytes(b"x")
                self.assertIn("worktree-out-of-date", stop.why_unusable(Path(folder), "session"))
            with patch.object(stop, "location", side_effect=subprocess.SubprocessError):
                self.assertEqual(stop.why_unusable(Path(folder), "session"), "")


if __name__ == "__main__":
    unittest.main()
