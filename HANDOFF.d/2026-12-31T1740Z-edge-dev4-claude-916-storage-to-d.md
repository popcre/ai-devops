---
issue: 4304
status: OPEN
owner: next session on 916 (written on claude/4304-storage-review)
---

# Handoff: move three storage folders to D: on 916

Written December 31, 2026, by Claude on edge-dev4. It continues task 4 of [the coordinator handoff](https://github.com/popcre/ai-devops/blob/5ec8c23f/HANDOFF.d/2026-12-31T0325Z-edge-dev4-claude-close-nested-scaledown-bulk.md).

## 0. Business decisions only the owner can make

None now. One may come up: if the GoodSync job for documents still wants to delete files or shows conflicts after its cause is known, ask Albert one question in "Questions for Albert". Recommendation: keep both copies.

Already settled, do not ask again: storage goes on D: (December 29), and about 916, "D: always stays plugged in" (December 30).

## 1. What this is

This repository holds the tools and rules for POP Creations' AI sessions. 916 is one of Albert's Windows computers. Three programs keep files there: Dropbox, GoodSync (copies folders between places) and Google Drive.

## 2. What we set out to do, and why

Carry out [the storage ruling](https://github.com/popcre/ai-devops/blob/main/docs/owner-rulings.md) of December 29: storage goes on D:, and C: is kept for speed. The work is on [issue 4304](https://github.com/popcre/ai-devops/issues/4304).

## 3. Current state

- edge-dev is finished. 46 GB was reviewed and about 16 GB of it was cleared. [The list is on the issue](https://github.com/popcre/ai-devops/issues/4304#issuecomment-8261166422).
- 916 was only read, over remote access. Nothing was moved or changed there.
- No code was changed. The guide [docs/disk-space.md](https://github.com/popcre/ai-devops/blob/main/docs/disk-space.md) got two new rows.

## 4. What did not work

- The folder settings cannot be reached remotely: they exist only on 916's screen, and the app on edge-dev4 cannot start a session there.
- "Up to date" is not one step away for GoodSync. Its documents job holds back 13,363 changes, more than its 50% safety limit.
- Drive E: does not show in a remote session on 916, because it is made at sign-in by a startup file. It does exist on the screen session.

## 5. Findings

- Only about 148 GB of the 668 GB in Dropbox is on the disk; the rest is online-only.
- Google Drive's list of synced folders is empty. Its old 133 GB folder is an ordinary folder now and may be the only copy.
- All of GoodSync's audio files except 6, and all of its pictures except 13, are also in Dropbox with the same size. About 10,600 document files are only on 916.

## 6. Exact next steps

Paste this prompt into a new Claude chat on 916. Each step in it names its own proof.

````text
You are on Albert's computer 916. Finish the 916 part of https://github.com/popcre/ai-devops/issues/4304: move three storage folders from C: to D:, and prove each one. Start now. Use computer use for the settings windows, because they exist only on this screen.

RULES
- Owner ruling, December 29 and 30, 2026 (popcre/ai-devops docs/owner-rulings.md, "D: drive is for storage, never for speed"): storage goes on D:. About 916 I said: "D: always stays plugged in."
- A folder that a sync program watches is moved only with that program's own setting. Never drag it, and never replace it with a link: the program can read that as a deletion.
- Never approve a sync that deletes files. Never delete a C: copy until its D: copy is proved complete.
- The repository is public: put no private file names on the issue.
- Do one program at a time. If a sign-in is needed, ask me to log in.

FACTS (read-only check, December 31, 2026, about 12:25 PM EST; check again before acting)
- C: has 520 GB free of 1,880. D: is a Samsung T9 USB disk, NTFS, with 1,546 GB free of 1,863. All three folders fit.
- Windows user: ahazan2. Dropbox, GoodSync and Google Drive are all running.
- C:\Dropbox: 668 GB in total, but only about 148 GB is really on the disk. The rest (54,497 files) is online-only.
- C:\E Drive (479 GB): this is GoodSync's folder. The startup file "916 autorun.bat" shows it as drive E: with the line SUBST E: "C:\E Drive". GoodSync's jobs copy between Dropbox online (/Goodsync/...) and E:/Audio, E:/My Documents and E:/Pictures.
  - Audio (18 GB): last check December 30, 0 changes, 0 errors.
  - Pictures (451 GB): the job last ran December 18, 2025. All but 13 of its 42,391 files are also in Dropbox with the same size.
  - My Documents (10 GB): NOT in sync. GoodSync refuses to run it by itself: 13,363 changes wait, with 58 conflicts and 261 deletions on the Dropbox side. About 10,600 files (2 GB) exist only on this computer.
  - Three other jobs point at a disk called "My Passport" or at E:/Video, which are not there. Leave them alone.
- C:\GDrive (133 GB, 614 files): Google Drive no longer syncs this folder. Its list of synced folders is empty, it shows Drive as G: instead, and nothing at the top of C:\GDrive has changed since December 20, 2025. Only 1 of its 72 top-level names was found in G:\My Drive, so this may be the only copy. Never delete it as a duplicate.

STEPS
1. Dropbox: wait for "Up to date". Then Dropbox > Preferences > Sync > Dropbox folder location > Move, and choose D:\ (result: D:\Dropbox). Let it finish. Proof: Dropbox says "Up to date", C:\Users\ahazan2\AppData\Local\Dropbox\info.json shows D:\Dropbox, and the file count matches the count taken before the move. Online-only files must stay online-only.
2. GoodSync:
   a. Write down the settings of the Audio, My Documents and Pictures jobs, then switch off their automatic runs.
   b. Copy (do not move) C:\E Drive to D:\E Drive with robocopy, including the hidden _gsdata_ folders and the original dates. Compare file counts and sizes.
   c. In each of the three jobs, use GoodSync's own folder setting to change the E:/ side to D:\E Drive\Audio, D:\E Drive\My Documents or D:\E Drive\Pictures.
   d. Analyze each job without syncing. Audio and Pictures should show almost nothing. If either shows deletions or mass copying, stop and find out why.
   e. My Documents: work out what its waiting changes are. Copying files that exist only on this computer up to Dropbox is fine. For the deletions and conflicts, find the cause first. If a real choice about my files remains, ask me one question in "Questions for Albert" and leave that job off until I answer.
   f. Restore the automatic settings. Change the SUBST line in "916 autorun.bat" to "D:\E Drive", and re-point E: now, so everything that uses E: keeps working.
   g. When the jobs report no pending changes, remove C:\E Drive (Recycle Bin or rename first; permanent removal only after a fresh comparison with D:).
3. Google Drive: open its Preferences and confirm that My Drive is set to "Stream files" and that no folder on this computer is synced.
   - If C:\GDrive is not listed, no program watches it: copy it to D:\GDrive, compare every file by hash, then remove the C: copy (recoverable first). Also check whether these 614 files are anywhere in Drive online, and tell me if they are not.
   - If C:\GDrive is listed after all, use Google Drive's own folder-location setting instead.
   - The small Drive cache (about 5 GB) stays on C:; it is for speed.
4. Restart each program once and check again that all three report up to date with D:.

DONE WHEN: Dropbox and GoodSync report up to date with their folders on D:, Google Drive reports up to date and its old folder is on D:, and C: has the space back. Then tick the two 916 boxes on issue 4304 with the proof (sizes, counts and status text, no file names) and close it if the edge-dev box is ticked. If anything is unfinished, leave it open and say exactly what is left. Finish with the wrap-up skill.
````

You'll know it worked when all three programs report up to date, their folders are on D:, and both 916 boxes on issue 4304 are ticked.

## 7. Constraints

- Never move a synced folder by hand or replace it with a link. The program can read that as a deletion.
- Delete a C: copy only after its D: copy is proved complete.
- This repository is public: no private file names.

## 8. Access

A Claude chat on 916 itself, signed in to Windows as the user already on its screen. Remote access from edge-dev4 works for read-only checks. If a program asks for a sign-in, Albert does it. No passwords were used.

## 9. Open questions and risks

- D: is a USB disk. If it is ever unplugged, the programs may stop or report missing files. Albert accepted this on December 30.
- Why the documents job fell out of sync is not known. Do not let it delete anything before that is clear.
- The numbers are from December 31, 2026, about 12:30 PM EST, and must be checked again before the moves.
