# 03: iPhone stage training configuration and execution

**What to build:** A complete iPhone flow for enabling and editing stage cadence training, applying presets, running the ordered stages and handling completion.

**Blocked by:** 01: V3 session core and execution snapshot

**Status:** ready-for-agent

- [ ] The `阶段步频训练` setting page has an enable switch beside the title, supports 2–5 stages, and never permits fewer than 2 stages.
- [ ] Each stage is shown as `阶段 1`, `阶段 2`, and so on with vertically arranged time and cadence fields; duration is 1–120 minutes and BPM is 60–240.
- [ ] Stage names, type selection, reordering, drag-and-drop, per-stage accent settings and total-timer settings are absent.
- [ ] First enable creates two default stages: 10 minutes at 170 spm and 30 minutes at 180 spm.
- [ ] The `跑步预设` action replaces the current stages with 10 minutes at 170 spm, 30 minutes at 180 spm and 10 minutes at 170 spm without an extra confirmation.
- [ ] When stage training is enabled, the home value follows the first or currently playing stage, shows an `N 个阶段 · 共 XX 分钟` summary, and hides fixed-cadence controls and single-stage timing.
- [ ] During pause, cadence changes are labeled `仅本段`; the next stage returns to its preset BPM, and final-stage completion uses the shared continue-or-finish decision.
- [ ] One iPhone UI test covers editing, preset replacement and stage execution; no duplicate boundary tests are added beyond the shared session suite.
