# 05: Live workout metrics and HealthKit writeback

**What to build:** Live distance, active energy, pace and heart-rate presentation on iPhone and Watch, plus permission handling, HealthKit workout writeback and safe failure behavior.

**Blocked by:** 02: iPhone fixed cadence and two-tab shell
03: iPhone stage training configuration and execution
04: Watch two-page standby and standalone workout

**Status:** ready-for-agent

- [ ] The 2×2 workout grid is ordered left-to-right, top-to-bottom as distance, dynamic kilocalories, pace and real-time heart rate.
- [ ] Values and Apple-style units appear above labels; the heart-rate label includes a monochrome heart icon, and unavailable values show `--` instead of `0`.
- [ ] HealthKit permission is requested before the first new workout and denial does not block the countdown or workout.
- [ ] Workouts are written as running activities with start/end time, duration, distance, active energy and heart-rate data when available.
- [ ] One initiating device is marked as the HealthKit writer so later sync work can prevent duplicate health records.
- [ ] A write failure keeps the local workout record, shows `无法写入健康数据`, and does not interrupt metronome playback.
- [ ] Tests use an injected workout-data/HealthKit adapter and verify presentation assembly, `--` fallback and write failure; no automated test performs a real HealthKit write.
