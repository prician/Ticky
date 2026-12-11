# 05: Watch single-stage execution and record return

**What to build:** Watch single-stage execution and record return. This ticket must cut through model, behavior, UI and tests as one independently demoable or verifiable vertical slice.

**Blocked by:** 03: iPhone single-stage session records
04: Shared configuration sync and Watch rhythm selection

**Status:** ready-for-agent

- [ ] Apple Watch can independently start, pause, resume and end the selected single-stage rhythm.
- [ ] Digital Crown changes the live BPM during playback without modifying the saved rhythm or syncing the live value.
- [ ] A completed Watch session creates a local record with the executed rhythm snapshot and actual duration.
- [ ] New Watch records are delivered to iPhone as append-only data and appear in the iPhone record list without duplication.
- [ ] Playback state, live BPM, pause commands and end commands are never sent across devices.
- [ ] Tests cover Watch session behavior, live BPM isolation, local record creation, append-only record delivery and de-duplication.
