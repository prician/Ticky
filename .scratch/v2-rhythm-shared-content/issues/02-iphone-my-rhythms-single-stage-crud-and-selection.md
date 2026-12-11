# 02: iPhone My Rhythms single-stage CRUD and selection

**What to build:** iPhone My Rhythms single-stage CRUD and selection. This ticket must cut through model, behavior, UI and tests as one independently demoable or verifiable vertical slice.

**Blocked by:** 01: Single-stage rhythm drives iPhone metronome tab

**Status:** ready-for-agent

- [ ] The 节奏 tab lists saved single-stage rhythms with name, type and BPM summary.
- [ ] A user can create, edit, left-swipe delete and select a single-stage rhythm.
- [ ] Selecting a rhythm while idle updates the current rhythm without automatically starting playback.
- [ ] Attempting to switch rhythms while playing or paused is blocked and shows the specified toast.
- [ ] Deleting the current rhythm falls back to the nearest available rhythm or the default 180 BPM rhythm.
- [ ] Tests cover rhythm CRUD, selection, deletion fallback and the active-session guard.
