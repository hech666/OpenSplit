# Backend bounded review (2026-11-30)

Scope: preserve parent's 34,941-byte scene implementation and modern `_baseSceneIdentifier` -> `FBSceneManager.sceneWithIdentifier:` acquisition, modify backend implementation/private declarations/documentation only. Public interface unchanged; no manager/UI/build edits, GitHub writes, installation or iOS execution.

Initial material defects confirmed by read-back:

- `pollForScene` and `healthy` still called `SBApplication.mainScene` directly, bypassing parent's modern discovery and its ABI guards. A modern-only device could launch successfully then throw/fail permanently.
- Main documentation still claimed portrait-only, despite now-evidenced q-encoded orientation mutation/readback supporting four directions.
- Review is checking stale settings completions versus restore timeout/quarantine, caller dropping its final strong session reference, and restoring only the originally leased scene/process rather than an application replacement.

Expected final validation: actual modern clang arm64e/iOS16.0 object compile with ARC, `-Wall -Wextra -Werror`, retained diagnostics, source/object SHA256. No runtime success or modern iOS16 API availability is claimed by compilation. Keyboard focus forwarding remains unimplemented (diagnostic notification only), and stale/hung live surfaces are not reliably detectable through PID/presenter polling.

Status: worker review ended before final validation. Its last handoff retained unfinished dealloc guard captures. Parent integration completed identity-checked dealloc restoration and conservative late-write quarantine, added the real layout-ACK notification, and recompiled all six final project objects successfully with `-Wall -Wextra -Werror`. See `INTEGRATION.md`. This supersedes the worker's expected-final-validation statement; no whole-package/runtime success is implied here.
