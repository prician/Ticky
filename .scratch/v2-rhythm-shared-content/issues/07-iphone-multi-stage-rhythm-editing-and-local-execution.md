# 07: iPhone multi-stage rhythm editing and local execution

**What to build:** iPhone multi-stage rhythm editing and local execution. This ticket must cut through model, behavior, UI and tests as one independently demoable or verifiable vertical slice.

**Blocked by:** 02: iPhone My Rhythms single-stage CRUD and selection
03: iPhone single-stage session records

**Status:** ready-for-agent

- [ ] A user can create a named multi-stage rhythm with at least one stage.
- [ ] Each stage supports name, positive duration, BPM and ordering; stages can be added, removed and reordered.
- [ ] The editor validates the rhythm and saved definitions use the same rhythm object model as single-stage rhythms.
- [ ] Selecting a multi-stage rhythm lets iPhone execute it locally with automatic stage switching and BPM changes.
- [ ] The execution page shows current stage name, stage remaining time and total execution time.
- [ ] Pause freezes stage timing, execution timing and stage progress; resume continues from the same point.
- [ ] When the final stage ends, the session stops automatically and creates one completed record containing the multi-stage snapshot.
- [ ] Tests cover editor validation, stage composition, automatic switching, pause semantics and record generation.
