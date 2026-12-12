# 15: G accent tail fade

**What to build:** The G electronic soft heavy accent keeps the reference sound's natural tail decay instead of ending while the tail is still audible. The final samples still reach zero so iPhone and Watch playback do not introduce a truncation pop, and the existing heavy-light cadence remains unchanged.

**Blocked by:** G soft electronic tick (commit 2e7135d, completed)

**Status:** implemented

- [x] The heavy accent's audible tail lasts at least 34ms, matching the G reference's decay length closely enough to avoid a clipped-tail feel.
- [x] Every rendered G tick ends at zero without changing its leading transient.
- [x] Heavy-light timing and relative volume remain unchanged; heavy still has the longer duration.
- [x] The renderer test reproduces the truncated heavy tail before the fix and passes after it.
