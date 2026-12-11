# 11: Super Slow Jog and Running recommendation templates

**What to build:** Super Slow Jog and Running recommendation templates. This ticket must cut through model, behavior, UI and tests as one independently demoable or verifiable vertical slice.

**Blocked by:** 07: iPhone multi-stage rhythm editing and local execution

**Status:** ready-for-agent

- [ ] The multi-stage editor bottom area shows only two ordinary capsule buttons: 超慢跑 and 跑步.
- [ ] Tapping 超慢跑 pre-fills a three-stage rhythm using 160 BPM, 180 BPM and 160 BPM for 10, 30 and 10 minutes.
- [ ] Tapping 跑步 pre-fills a three-stage rhythm using 170 BPM, 180 BPM and 170 BPM for 10, 30 and 10 minutes.
- [ ] Template selection pre-fills the editor but does not automatically save, select or start the rhythm.
- [ ] All pre-filled names, stages, durations, BPMs and accent settings remain freely editable.
- [ ] Tests cover both prefill payloads and the absence of automatic save, selection and playback.
