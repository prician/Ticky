# 06: Watch recent selection and five recent-use rhythms

**What to build:** Watch recent selection and five recent-use rhythms. This ticket must cut through model, behavior, UI and tests as one independently demoable or verifiable vertical slice.

**Blocked by:** 04: Shared configuration sync and Watch rhythm selection
05: Watch single-stage execution and record return

**Status:** ready-for-agent

- [ ] The Watch selection page shows at most six candidates: one recent selection plus up to five recent-use rhythms.
- [ ] Recent selection appears even when that rhythm has not produced a session record.
- [ ] Recent-use rhythms are derived from real records by rhythm identity, ordered most recent first and de-duplicated.
- [ ] Single-stage and multi-stage rhythms are mixed in one list when multi-stage support is available.
- [ ] Recent-use derivation is not stored as a separate shared object.
- [ ] Choosing the recent selection and choosing a recent-use rhythm both return to standby without starting.
- [ ] Tests cover the one-plus-five rule, record-derived ordering, de-duplication and the no-record recent selection case.
