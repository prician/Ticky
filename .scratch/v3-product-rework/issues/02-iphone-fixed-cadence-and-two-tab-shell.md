# 02: iPhone fixed cadence and two-tab shell

**What to build:** The iPhone app becomes a two-tab product with a direct fixed-cadence home flow, a 3-second start countdown, a focused workout screen and basic controls.

**Blocked by:** 01: V3 session core and execution snapshot

**Status:** ready-for-agent

- [ ] The iPhone has only the `首页` and `记录` tabs; the rhythm tab, rhythm list and current-rhythm concept are no longer user-visible.
- [ ] The home screen displays the fixed BPM directly, keeps the value and `spm` aligned, and retains the fixed-cadence speed and single-stage timer controls.
- [ ] Starting a new workout shows a non-cancelable 3-second circular countdown with no haptic and does not include countdown time in workout duration.
- [ ] The workout screen uses a black background, puts the App Icon at the upper left, the large total workout time below it, and the system time at the upper right.
- [ ] The workout screen shows a 2×2 placeholder data grid in the order distance, dynamic kilocalories, pace and real-time heart rate, with pause/continue and end controls at the bottom.
- [ ] While playing, BPM cannot be changed; after pausing, the iPhone exposes BPM adjustment and hides it again after continuing.
- [ ] One iPhone UI test validates the two-tab shell and the primary fixed-cadence start/pause/end flow; additional behavior stays in the shared session tests.
