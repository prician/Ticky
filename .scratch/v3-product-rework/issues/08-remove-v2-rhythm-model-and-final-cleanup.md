# 08: Remove the v2 rhythm model and complete final cleanup

**What to build:** Remove the obsolete v2 rhythm product model and all remaining rhythm-era code, tests and documentation without breaking migrated data or the finished v3 flows.

**Blocked by:** 01: V3 session core and execution snapshot
02: iPhone fixed cadence and two-tab shell
03: iPhone stage training configuration and execution
04: Watch two-page standby and standalone workout
05: Live workout metrics and HealthKit writeback
06: Recent records, migration and configuration restore
07: Cross-device workout sync and takeover

**Status:** ready-for-agent

- [ ] Runtime and user-facing code no longer exposes rhythm lists, current rhythm, single-stage rhythm, multi-stage rhythm, stage names, stage reordering, stage types or per-stage accent configuration.
- [ ] Obsolete rhythm storage, selection and synchronization paths are removed; only the smallest versioned migration decoder needed for old saved data may remain.
- [ ] Old accent-setting code paths are removed while the approved fixed two-beat playback behavior remains unchanged.
- [ ] The project glossary and active product documentation use `固定步频`, `阶段步频训练`, `阶段`, `执行快照` and `运动记录`.
- [ ] Legacy v2 tests are deleted or rewritten against the v3 public seams rather than kept as duplicate rhythm tests.
- [ ] iPhone and Watch targets build successfully, migrated data still loads, and the full existing automated suite passes.
- [ ] No broad snapshot tests are added for this cleanup ticket; verification is compilation, targeted migration regression and the existing v3 flow tests.
