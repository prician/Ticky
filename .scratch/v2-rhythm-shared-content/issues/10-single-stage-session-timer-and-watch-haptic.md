# 10: Single-stage session timer and Watch haptic

**What to build:** Single-stage session timer and Watch haptic. This ticket must cut through model, behavior, UI and tests as one independently demoable or verifiable vertical slice.

**Blocked by:** 05: Watch single-stage execution and record return

**Status:** ready-for-agent

- [ ] Single-stage execution can choose timer off, 5, 10, 15, 20, 30 minutes or a custom duration from 1 to 180 minutes.
- [ ] When the timer expires, only that device stops its local metronome; the other device continues independently.
- [ ] A Watch timer expiry produces one haptic event.
- [ ] Timer remaining time freezes on pause and resumes with the session.
- [ ] Multi-stage execution never exposes an additional total-duration timer.
- [ ] The timer is session-local and is never written into rhythm definitions or shared configuration.
- [ ] Tests cover timer options, expiry, pause/resume, local-session isolation and hidden multi-stage timer.
