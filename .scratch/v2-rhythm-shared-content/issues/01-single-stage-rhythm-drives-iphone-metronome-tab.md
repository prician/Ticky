# 01: Single-stage rhythm drives iPhone metronome tab

**What to build:** Single-stage rhythm drives iPhone metronome tab. This ticket must cut through model, behavior, UI and tests as one independently demoable or verifiable vertical slice.

**Blocked by:** None (can start immediately)

**Status:** ready-for-agent

- [ ] iPhone launches into a three-tab shell with the 节拍 tab present, while 节奏 and 记录 may remain minimal placeholders.
- [ ] The existing MVP BPM is migrated into one default single-stage rhythm without losing a valid stored BPM.
- [ ] The 节拍 tab displays the current single-stage rhythm and can actually play, pause, resume and end sound ticks.
- [ ] A started session uses an immutable rhythm snapshot and excludes paused time from execution duration.
- [ ] Core and iPhone behavior are covered by public-behavior tests, and the first vertical slice is demoable on a real or simulated iPhone.
