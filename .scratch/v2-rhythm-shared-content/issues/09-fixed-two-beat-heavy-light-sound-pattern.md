# 09: Fixed two-beat heavy-light sound pattern

**What to build:** Fixed two-beat heavy-light sound pattern. This ticket must cut through model, behavior, UI and tests as one independently demoable or verifiable vertical slice.

**Blocked by:** 07: iPhone multi-stage rhythm editing and local execution
08: Watch multi-stage execution, stage progress and transition haptic

**Status:** ready-for-agent

- [ ] The shared rhythm model supports exactly two accent settings: off and fixed two-beat heavy-light.
- [ ] Each stage can independently enable or disable heavy-light.
- [ ] Heavy and light beats use audibly different sounds in both iPhone and Watch execution.
- [ ] Each stage starts on the heavy beat when heavy-light is enabled and keeps alternation correct through live BPM changes.
- [ ] Live BPM changes remain local to the session and do not modify the saved rhythm definition.
- [ ] Tests cover stage configuration, beat alternation and live speed changes; sound distinctness and real-device playback require manual acceptance.
