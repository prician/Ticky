# 03: iPhone single-stage session records

**What to build:** iPhone single-stage session records. This ticket must cut through model, behavior, UI and tests as one independently demoable or verifiable vertical slice.

**Blocked by:** 01: Single-stage rhythm drives iPhone metronome tab
02: iPhone My Rhythms single-stage CRUD and selection

**Status:** ready-for-agent

- [ ] A real single-stage session produces one completed record only after the session ends.
- [ ] Records contain the executed rhythm snapshot, date, actual playing duration and completed status.
- [ ] Paused time is excluded from the recorded duration.
- [ ] The 记录 tab shows a reverse-chronological list using date, rhythm name or BPM, duration and 已完成.
- [ ] Tapping a record loads its rhythm snapshot as the current rhythm without changing tabs or auto-starting.
- [ ] Tapping a record while playing or paused is blocked with the common toast.
- [ ] Tests cover record creation, snapshot independence, duration calculation, list ordering and record-triggered rhythm loading.
