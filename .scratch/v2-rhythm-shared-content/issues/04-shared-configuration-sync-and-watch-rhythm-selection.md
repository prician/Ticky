# 04: Shared configuration sync and Watch rhythm selection

**What to build:** Shared configuration sync and Watch rhythm selection. This ticket must cut through model, behavior, UI and tests as one independently demoable or verifiable vertical slice.

**Blocked by:** 02: iPhone My Rhythms single-stage CRUD and selection

**Status:** ready-for-agent

- [ ] Rhythm definitions and the current selection are shared between iPhone and Apple Watch using versioned configuration data.
- [ ] Incoming configuration is merged by rhythm identity with last-write-wins semantics and deletion tombstones; input is not whole-payload replacement.
- [ ] The Watch standby page shows the current rhythm name and BPM.
- [ ] Tapping the rhythm name opens a selection page and selecting a rhythm returns to standby without auto-starting.
- [ ] Configuration updates received while either side is playing or paused do not alter the active session snapshot, BPM, stage progress or timing.
- [ ] Offline local changes survive and converge after the transport becomes available again.
- [ ] Tests use an in-memory transport to verify merge behavior, deletion convergence and active-session isolation.
