# 01: V3 session core and execution snapshot

**What to build:** A shared v3 workout session core that clearly separates fixed cadence from stage cadence training, creates immutable execution snapshots, and supports the session behavior reused by iPhone and Watch.

**Blocked by:** None (can start immediately)

**Status:** ready-for-agent

- [ ] Fixed cadence and stage cadence training are separate modes; stage training has 2–5 ordered stages with only duration and BPM.
- [ ] Starting a workout creates an immutable execution snapshot containing mode, stages, initial BPM and the optional single-stage timer.
- [ ] Stage playback advances without a total timer and pauses for a continue-or-finish decision after the final stage.
- [ ] BPM can change only while paused; a stage change affects only the current stage, and the next stage resumes its preset BPM.
- [ ] The single-stage timer works only in fixed cadence mode with `off / 5 / 10 / 15 / 20 / 30 / custom`, remains silent in the UI, and freezes while paused.
- [ ] Automated coverage is limited to public session behavior and boundary rules; no UI tests are added in this ticket.
