# 13: iPhone v2.1 metronome presentation and session timer

**What to build:** On iPhone, the 节拍 tab omits the Ticky brand title and visible sync status while retaining background sync. User-visible cadence uses spm, heavy-light remains fixed without a control, and single-stage rhythms offer 关 / 15 / 20 / 30 shortcuts above the existing custom timer entry. Multi-stage rhythms have no total-duration timer.

**Blocked by:** G soft electronic tick (commit 2e7135d, completed)

**Status:** implemented

- [x] The 节拍 tab has no visible Ticky title or sync-status row, and configuration sync still operates.
- [x] User-visible cadence is spm, including the default 180 spm, while domain behavior continues using BPM.
- [x] Single-stage and multi-stage editing and execution expose no control to disable or select heavy-light; behavior remains fixed two-beat heavy-light.
- [x] Single-stage timer shortcuts set off, 15, 20 or 30 minutes, and the custom 1–180 minute entry remains below them.
- [x] Multi-stage rhythms expose no total-duration timer.
- [x] Public-behavior and iPhone UI tests cover the changed external behavior.
