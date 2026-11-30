# Native floating-window interactions

## Implemented UI / original evidence mapping

`AxsOpenSplitWindow` is a real `UIView`, not a `UIWindow`. The parent owns the passthrough root, focus ordering and backend session. The only content source is the supplied backend `presentationView`: it remains a native subview at `sceneSize` logical points, inside a uniformly transformed host. No web view, app screenshot, cloned app UI or fake successful scene is supplied.

Read-only reference: `modules-prefs/Resources/SplitSettings.plist` first footer; `modules-core/owner-chain/TOJROwner.m` (region graph, stacking, colors, .35-second long press, scale range and orientation table); `modules-core/runtime-state/TOJRRuntimeGeometry.m` (finite geometry, parent-space hit tests). This is an independent functional implementation, not complete original-method recovery.

| Region / action | Implemented behavior |
| --- | --- |
| Blue four corner regions, tap | Mini mode, then restore prior normal center and scale |
| Blue drag | Uniform visual resize, anchored to opposite corner; normal gesture range .2–3 |
| Green top/left, tap | Delegate requests fullscreen; UI never claims backend success |
| Green long press (.35s) | Four-way scene orientation 1→3→2→4→1; swaps logical width/height; delegate requests backend resize |
| Green or yellow/orange bottom/right, drag | Move and clamp to parent-supplied screen bounds |
| Yellow/orange tap | Delegate requests close; never terminates app process |
| Pinch | Uniform scale plus centroid movement; normal-mode touches must BOTH start on the exposed colored rim, never over remote content; mini can pinch anywhere |
| Mini | Keeps the real, scaled native view visible; only a clear restore/move cover and title label receive touches. Tap restores; drag moves; restore returns to captured normal position |
| Focus | A real hit requests parent focus/front ordering without replacing the returned remote hit view. Border/shadow reflect parent focus state |
| Screen clamp | Includes exposed rim; parent calls `axs_opensplit_constrainToBounds:` on root layout/safe-area changes |

Rim uses green/orange alpha .35 and blue .55, with thickness `max(30*scale,15)` and 15%-corner geometry. Like the reference owner chain, the interaction ring sits **behind** the native content. Only its exposed exterior part is touchable: it does not steal app-edge input. A small screen may fit below the normal .2 gesture minimum. The view itself never transforms; only the logical scene host does. Initial frame and mini restore seed use the parent's read-only `axs_opensplit_initialScale()`, finite-clamped to .2…1 (fallback .62). Restored layout takes precedence. Parent centers and clamps the window; it must not multiply the backend logical sceneSize by initialScale. Clamp fits the resulting content plus rim, not an earlier oversized rim.

## Delegate and persistence contract

All frozen public methods/properties and five delegate selectors are preserved. All calls are main-thread-only. Pure visual resize/move/mini does not resize backend content. Only rotate or restoring a different scene size/orientation emits `requestsContentSize:orientation:`. The UI installs the requested logical geometry before this synchronous callback; its frozen return type remains `void`, not BOOL. The parent must apply backend changes and handle failure; UI cannot infer backend success. The inspected parent manager already keeps `acceptedLayout`, re-applies it on resize failure and uses `restoringLayout` to suppress recursive backend requests/persistence. This is source-level verification, not an on-device failure test. UI emits its final layout notification after the callback, so a synchronous rollback is what gets captured. Parent integration subsequently added a pending-content gate: a submitted native resize is not a confirmed layout. Only the backend's verified `com.axs.opensplit.session-layout-confirmed` event commits new content geometry. Async failure closes the invalid session while preserving the last confirmed cache; it is not claimed as a successful native rollback. Fullscreen/close/session lifetime and foreground scene restoration stay with parent/backend.

`layoutRepresentation` returns a property-list-safe version-1 dictionary: `version`, `bundleIdentifier`, `sceneWidth`, `sceneHeight`, `orientation`, `mini`, `scale`, `centerX`, `centerY`, `restoreScale`, `restoreCenterX`, `restoreCenterY`. Centers are normalized relative to current constrain bounds; logical size is independent of visual scale. No defaults, disk writes, original preference domain, authorization or device identity are accessed.

Restore validates the whole dictionary before mutation: matching bundle, exact version, real finite NSNumber (not strings/NSNull/bools for numeric fields), size 64…4096 points, integer orientation 1…4 consistent with size, scale .01…3, finite normalized centers −4…5, boolean/0-or-1 mini. Invalid dictionaries are ignored atomically. Valid offscreen positions are clamped; mismatched aspect ratios/orientations are not silently accepted. Unknown keys are ignored. Apply after adding to parent and setting constrain bounds. Layout notifications occur after completed gestures/actions or an effective external clamp, not every pan frame.

## Explicit differences / not implemented

- The original footer also describes yellow long-press killing the background process, corner long-press restart/aspect/layout commands, velocity-triggered fullscreen/close, mini offscreen swipe-to-close, configurable aspect ratios, edge docking and original multi-screen policies. **None are implemented or claimed here.** Closing only asks parent/backend to restore and release its session.
- Colored regions are always visible (reference toggles debug visibility). Their exterior half remains reachable while native content retains all interior touches. The bottom/right uses the original owner source's `systemOrangeColor` (.35), corresponding to the footer's yellow strip.
- Pinch deliberately starts only on chrome in normal mode; app pinch/scroll/tap remain unmodified. Original pinch thresholds/velocity/every-app gesture behavior are not claimed.
- Mini long side defaults to ≤140 points and scale ≤.18; restored mini state may differ within validated scale .01…3. Mini has no screenshot fallback, process suspension guarantee, kill gesture or automatic offscreen close.
- No runtime device is attached. Native remote-view event routing, rotation acceptance, accessibility, keyboard and multi-window foreground behavior require on-device verification. This unit alone is not an end-to-end scene-open success claim.

## Actual build check

Actual strict Objective-C arm64e compile succeeded (exit 0, empty diagnostics), using:

```sh
/var/minis/shared/toolchains/arm64e-modern/clang++ \
  -target arm64e-apple-ios16.0 \
  -isysroot /var/minis/shared/toolchains/sdks/iPhoneOS16.5.sdk \
  -x objective-c -fobjc-arc -fblocks -O2 -Wall -Wextra -Werror \
  -c Sources/AxsOpenSplitWindow.m -o /tmp/AxsOpenSplitWindow.final.arm64e.o
```

Compiler: Alpine clang 21.1.2, actual SDK metadata `Version=16.4`, `DisplayName=iOS 16.4`, `CanonicalName=iphoneos16.4` despite path 16.5. No blanket warning suppression. Final compile at 2026-11-30 11:38:34 +0800 exited 0 with a zero-byte diagnostic log. Object header verified: Mach-O 64-bit `MH_OBJECT`, cputype `0x0100000c`, cpusubtype `0x80000002` (ARM64E). Symbol table verifies `_OBJC_CLASS_$_AxsOpenSplitWindow` is defined and `_axs_opensplit_initialScale` is the expected strong undefined parent function. Object size 113104 bytes; SHA-256 `e24332bfbcb001a00eaeea3bd5b31127d6aa422d5eac41597a42671691c24d97`. Source SHA-256 `f4fd426ec73097cbbb01f7e679fe79118cc45d8a034607592e2b964e7384815b`; no source changes after this compile. UI-only compile is **not** whole-project linkage, package build, cloud build, install or runtime testing. Temporary artifacts: `/tmp/AxsOpenSplitWindow.final.arm64e.o`, `/tmp/AxsOpenSplitWindow.final.compile.log`. A deterministic 20000-case Python geometry-model test passed; it does not execute UIKit. No binaries were installed or executed.

Parent root hit-testing must call each window's `hitTest:withEvent:` or `pointInside:withEvent:`, not reject merely against its frame; exposed colored handles extend outside the content frame by half a touch thickness. Parent is also responsible for safe-area clamping after layout changes, backend resize error handling, session close/fullscreen, persistence storage and focus/front order.
