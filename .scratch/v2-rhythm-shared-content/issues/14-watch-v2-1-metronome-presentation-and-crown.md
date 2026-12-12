# 14: Watch v2.1 metronome presentation and crown

**What to build:** On Apple Watch, standby shows the cadence value and a smaller baseline-aligned spm on one line without heavy-light copy. Digital Crown adjusts BPM only while idle. Single-stage execution shows exercise time without timer countdown, while multi-stage execution retains stage progress. Layout keeps primary controls visible on 40mm and 46mm devices. Existing audio-route and timer behavior is preserved.

**Blocked by:** G soft electronic tick (commit 2e7135d, completed)

**Status:** ready-for-agent

- [ ] Standby cadence uses one-line spm presentation and no heavy-light copy.
- [ ] Digital Crown changes BPM only while idle; playing and paused crown input cannot change the active-session BPM.
- [ ] Single-stage playing and paused views show exercise time but not timer remaining time; multi-stage stage name and stage remaining time remain available.
- [ ] Primary controls fit and remain usable on 40mm and 46mm devices.
- [ ] Audio routing still attempts the system-selected speaker route without a preflight headphone requirement and reports only actual failures.
- [ ] Existing session-local timer pause, background expiry and exactly-one-haptic behavior is preserved; the Watch timer selection page is unchanged.
- [ ] Public-behavior tests cover externally observable changes; real audio, crown, haptics and device-size layout remain manual acceptance.
