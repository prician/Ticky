# 07: Cross-device workout sync and takeover

**What to build:** A reliable iPhone-driven shared workout session that supports countdown handoff, synchronized controls and safe iPhone takeover of a Watch-only workout.

**Blocked by:** 02: iPhone fixed cadence and two-tab shell
03: iPhone stage training configuration and execution
04: Watch two-page standby and standalone workout
05: Live workout metrics and HealthKit writeback
06: Recent records, migration and configuration restore

**Status:** ready-for-agent

- [ ] iPhone starting a new workout sends the same 3-second countdown and full execution snapshot to Watch when available; missing Watch connectivity never blocks iPhone.
- [ ] In an iPhone-driven session, pause, continue, end and paused BPM changes synchronize in both directions between iPhone and Watch.
- [ ] Watch starting alone does not drive iPhone; when iPhone is idle it can join the running Watch workout without a second countdown or record.
- [ ] When iPhone joins a Watch workout, it adopts current elapsed time, stage and pause state and shows `已同步 Apple Watch 当前运动`.
- [ ] When a workout is active, opening the other device never creates a second session or a second elapsed-time origin.
- [ ] Ending is confirmed only on the initiating control surface, both devices end the same workout, and only the workout's designated device writes HealthKit.
- [ ] A Watch-standalone workout and its record synchronize to iPhone for the latest-15 list.
- [ ] Automated coverage is limited to countdown/snapshot handoff, bidirectional controls, takeover, single record and single HealthKit writer; real connectivity behavior is verified on paired devices.
