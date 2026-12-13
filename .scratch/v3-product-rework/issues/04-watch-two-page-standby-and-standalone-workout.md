# 04: Watch two-page standby and standalone workout

**What to build:** A watchOS product surface with swipeable standby/settings pages, read-only stage configuration, a start countdown, focused workout pages and a stage completion decision.

**Blocked by:** 01: V3 session core and execution snapshot

**Status:** ready-for-agent

- [ ] Watch standby has a running page and a horizontally paged settings page with an orientation-correct page indicator.
- [ ] The settings page contains the stage-training switch, running-preset summary, single-stage timer and a weak prompt to edit stages on iPhone; it does not allow stage editing, reordering or naming.
- [ ] Fixed cadence standby shows the large BPM and permits Digital Crown adjustment; stage-training standby shows `阶段训练` with the first-stage BPM and disables the Crown.
- [ ] The stage-training standby does not force a representative BPM, stage count or total duration.
- [ ] Starting a new Watch workout shows the same non-cancelable, haptic-free 3-second countdown; no countdown repeats at stage transitions.
- [ ] The workout data page follows the v3 black Apple-Workout-style layout, and the control page exposes current SPM plus pause/continue and end controls.
- [ ] The control page keeps SPM visible but non-adjustable while playing; after pause, Digital Crown adjustment is available.
- [ ] Final-stage or single-timer completion pauses the workout, produces one notification vibration, and presents the continue-or-finish decision.
- [ ] Watch layout, paging and haptics are verified manually on 40mm and 46mm devices; broad UI automation is not added.
