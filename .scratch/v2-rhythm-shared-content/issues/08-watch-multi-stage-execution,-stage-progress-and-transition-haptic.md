# 08: Watch multi-stage execution, stage progress and transition haptic

**What to build:** Watch multi-stage execution, stage progress and transition haptic. This ticket must cut through model, behavior, UI and tests as one independently demoable or verifiable vertical slice.

**Blocked by:** 04: Shared configuration sync and Watch rhythm selection
05: Watch single-stage execution and record return
07: iPhone multi-stage rhythm editing and local execution

**Status:** ready-for-agent

- [ ] Apple Watch can independently execute the selected multi-stage rhythm.
- [ ] The Watch execution page shows current BPM, total execution time, current stage name and stage remaining time.
- [ ] Digital Crown changes only the current session BPM and does not modify the saved multi-stage rhythm or sync the live value.
- [ ] Swipe-left stage progress exposes all stages and the current stage.
- [ ] Each stage transition produces exactly one haptic event and the new stage starts from its configured BPM.
- [ ] Pause freezes stage timing, execution timing and stage progress; resume continues from the same point.
- [ ] The final stage ends the Watch session and creates a multi-stage record.
- [ ] Tests cover stage execution, progress exposure, one-shot haptic triggering, pause semantics and record creation; real-device haptics require manual verification.
