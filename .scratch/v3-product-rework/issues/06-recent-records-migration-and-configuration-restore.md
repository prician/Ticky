# 06: Recent records, migration and configuration restore

**What to build:** A polished iPhone record list containing the latest 15 workouts, migrated v2 history/configurations, and a `按此配置开始` action that restores configuration without starting automatically.

**Blocked by:** 01: V3 session core and execution snapshot
02: iPhone fixed cadence and two-tab shell
03: iPhone stage training configuration and execution

**Status:** ready-for-agent

- [ ] The record tab keeps at most 15 local records and removes the oldest local item when the 16th is saved, without deleting Health App history.
- [ ] Cards use a pure white rounded surface, a restrained outline and shadow, a mint/teal/yellow left color strip, and monochrome SF Symbols.
- [ ] Each card shows date/time, total duration, distance, active energy and average pace, with `--` for unavailable values.
- [ ] The Health App prompt appears only when at least 15 records exist and uses the exact text `完整记录在「健康」中查看`; it opens Health when tapped.
- [ ] There is no record detail page and no separate restart button; `按此配置开始` only restores BPM/timer or migrated stage configuration and returns to standby.
- [ ] The action is blocked during an active workout with `请先结束当前运动后再切换配置`.
- [ ] Migration removes rhythm names and custom stage names, converts the selected single-stage rhythm to fixed cadence, converts the selected multi-stage rhythm to at most five stages, and preserves old records as v3 cards.
- [ ] Tests cover 15-record eviction, migration boundaries and restore-without-autostart; one iPhone UI test covers card rendering and the Health prompt threshold.
