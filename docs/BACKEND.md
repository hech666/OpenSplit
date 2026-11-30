# Native scene backend

## Delivered scope and ownership

The frozen `AxsOpenSplitSceneSession.h` interface is unchanged. Implementation lives only in `Sources/AxsOpenSplitSceneSession.m` and backend-private `Headers/AxsOpenSplitSceneNative.h`. This is independently written Objective-C/ARC, not a binary wrapper. It does not access original preferences, authorization, licensing, device identifiers, or session services. No other worker's files were changed.

The completed narrow route is:

1. Resolve the requested installed app using `SBApplicationController.sharedInstance` / `applicationWithBundleIdentifier:`.
2. Resolve `SBDeviceApplicationSceneEntity.defaultEntityWithApplicationForMainDisplay:` → `sceneHandle` → `sceneIfExists`, verifying handle.sceneIdentifier against scene.identifier, the manager registry and a live matching process. Only then try a base-identifier candidate, checked legacy mainScene, or an ABI-checked scenesMatchingPredicate: result with exactly one live matching UIKit scene. Multiple unselected scenes are rejected. If none is live, issue SpringBoard's `launchApplicationWithIdentifier:suspended:NO` once and repeat discovery every 150 ms for up to 8 s; this may briefly foreground the app. The timeout now includes separate route and PID failure diagnostics.
3. Check scene identifier, process bundle identity/PID and exclusive OpenSplit scene ownership. Capture an immutable copy of current scene settings before any changes.
4. Obtain the actual native `uiPresentationManager`, create a uniquely named presenter, preflight its lifecycle, activate it, and require a real native UIView from `presentationView`. There is no empty-view or screenshot fallback.
5. Submit mutable settings with `setForeground:YES` and the logical `setFrame:`. Wait for the actual settings completion (5 s maximum), revalidate scene/presenter/process, and read back the native frame before reporting open success.
6. Return only that native view; the parent/window owns containment, moving, display scaling and interaction chrome.

These are conditional, runtime-ABI-checked routes, not proof of iOS16.6.1 operation. The 0.1.0 device report is a real failure before hosting, and motivated the 0.1.1 handle route. The factory and handle selectors are supported by original disassembly; scenesMatchingPredicate: is supported by RuntimeBrowser's FBSceneManager declaration and used only if the actual runtime exposes its checked object ABI. No unverified private enumeration-block ABI, KVC/ivar access, synthesized scene ID or original plugin binary is used. Newer headers are not passed off as target-version runtime validation.

## Lifecycle and errors

Every used private call is checked for availability and Objective-C return/argument ABI. Object, block, BOOL and CGRect encodings are distinguished. `pid` is read with NSInvocation accepting only the actual int or NSInteger signature, avoiding an ABI guess. Main-thread enforcement remains active in release builds. Native exceptions in discovery/presentation/update submission become errors. Frame readback and liveness checks contain native exceptions.

The session retains its application, scene, settings snapshot, manager and presenter for the lease. Epoch checks prevent closed/open-cancelled/obsolete resize callbacks from reattaching a view. Opening has a single pending completion; fullscreen delivery is once-guarded. There is no manufactured transaction, scene destruction, process termination or assertion invalidation belonging to the system. The only `kill` call is the POSIX `kill(pid, 0)` liveness probe, never a signal that kills a process.

Close is idempotent: cancel epochs/timer, deactivate and invalidate **only our presenter**, detach its view, restore captured settings using the evidenced native update API and await acknowledgement up to 3 s. Fullscreen restores first, then requests native launch/activation and polls `_accessibilityFrontMostApplication.bundleIdentifier` up to 4 s; acceptance of launch alone is not called fullscreen success. Closing during restoration/verification cancels queued fullscreen activation.

Settings restoration uses the captured full immutable snapshot. This preserves the entry state but can overwrite independent settings changes made by SpringBoard during the lease; no narrower foreground getter contract was proven here. A restore that is not acknowledged quarantines that scene identifier against new OpenSplit leases, avoiding a late old restore clobbering a new lease. Quarantine is removed only by the real acknowledgement (otherwise it lasts until SpringBoard exits). Restore errors are logged and published as `com.axs.opensplit.session-restore-failed`, object=session, userInfo.error. Deallocation has a best-effort main-queue native cleanup safety net, not a substitute for explicit close.

## Parent integration / invalidation

All public operations must be called on main. Open with full portrait logical screen size; do not feed display-scaled sizes. Frame/orientation changes use the ABI-checked long-long `setInterfaceOrientation:` with four UIKit orientations and readback. Resize's frozen synchronous BOOL means **native update submitted**, not asynchronous acknowledgement; failure/timeout/readback mismatch invalidates the session. The manager promotes content dimensions into the confirmed cache only on the separate real acknowledgement.

A common-run-loop main timer every 0.75 s checks the scene registered under the captured real identifier (never a newly selected default), matching process/PID, `kill(pid,0)` death, presenter and native-view identity. `active` performs the same validation when read on main, so a parent heartbeat is also useful. On detected loss it closes and immediately posts Foundation notification `com.axs.opensplit.session-invalidated`, object=the exact session, userInfo.error=NSError, on main. The parent should remove its window/record. Fullscreen failure after presenter detach also posts this notification, preventing a now-empty chrome window. This is actual polling, **not an asserted reliable OS death callback**. A live but hung/suspended process or stale remote surface cannot be conclusively detected by this route. Lock/home/disable policy belongs to the parent; parent must call close.

Focused remote keyboard routing was not established by the recovered presenter methods. `setFocused:YES` emits an explicit once-per-session NSError diagnostic via `com.axs.opensplit.session-focus-unavailable` and NSLog instead of claiming keyboard focus. It does not redirect global keyboard ownership. Touch content is the native remote view, but device-level touch/keyboard behavior remains untested. No additional process assertion or custom input-forwarding bridge was invented.

## Provenance / signature evidence

Read-only reference root: `/var/minis/workspace/opensplit/reference/TrollOpen-2.0.2-Partial-Source-20261129-1246/TrollOpen-2.0.2-Partial-Source/`.

- `modules-core/scene-chain/TOJBScenePresentation.m`: non-Medusa native presenter route (recovered b6aa8..b6ef4), lifecycle, real presentationView. Unique own presenter ID is independent ownership, not reuse of the original window class.
- `modules-core/attach-chain/TOJRAttachNative.m`: scene.clientProcess, bundle/PID validation, foreground mutation (b7740).
- `modules-core/scene-chain/TOJBSceneParameters.m`: CGRect `setFrame:` ABI and scene settings copying.
- `modules-core/attach-state-chain/TOJRAttachReplay.m`: `updateSettings:withTransitionContext:completion:`, completion is void (^)(void), settings copy/update.
- `modules-core/assertion-chain/TOJRSwitcherSnapshot.m`: settings `frame` getter evidence.
- Local Theos headers under `/var/minis/shared/toolchains/theos/vendor/include/`: `SpringBoard/SBApplicationController.h`, `SpringBoard/SBApplication.h:27` (mainScene), `SpringBoard/SpringBoard.h:25,33` (BOOL launch/suspended, frontmost app), `FrontBoard/FBScene.h`, `FrontBoard/FBProcess.h` (NSInteger pid). These are installed header declarations, not a claim of Apple SDK-public status or iOS16-specific validation. The 0.1.1 review additionally retrieved the primary nst/iOS-Runtime-Headers declarations for FBSceneManager, FBScene, FBProcess and FBSSceneSettings through GitHub's contents API. Those headers are not labeled as iOS16.6.1 validation. Original create.asm at 0xb88f4–0xb8910 names SBDeviceApplicationSceneEntity/defaultEntityWithApplicationForMainDisplay:, and 0xb7cfc dispatches sceneIfExists. Runtime exact-signature checks remain mandatory, not substitutes for a device test.

Read applicable skill references: conventions, building, jailbreak-adaptation. No downloaded code was executed or vendored.

## Historical worker verification (0.1.0 development, 2026-11-30)

This historical object check is not evidence for 0.1.1. Current production-source compile records and cloud results must be checked separately; see SCENE-FIX-0.1.1.md and the run artifacts.

Modern wrapper `/var/minis/shared/toolchains/arm64e-modern/clang++` reports Alpine clang 21.1.2. SDK directory is named `iPhoneOS16.5.sdk`, but its `SDKSettings.json` identifies **iOS16.4**. Target is arm64e/iOS16.0; no warning suppression.

```
clang++ -target arm64e-apple-ios16.0 \
  -isysroot /var/minis/shared/toolchains/sdks/iPhoneOS16.5.sdk \
  -fobjc-arc -Wall -Wextra -Werror -IHeaders \
  -c Sources/AxsOpenSplitSceneSession.m -o /tmp/axs-opensplit-backend/AxsOpenSplitSceneSession.o
```

Final object compilation exited 0 with **zero diagnostics**. `file` identifies Mach-O 64-bit arm64e, PAC00. Logs are retained at `/tmp/axs-opensplit-backend/compile.log` and `compile-final.log`; subsequent final-check log is `verification.log`. Backend source archive/hash manifest is in the same temporary verification directory. This worker did not link the full tweak, build a deb, install, run an iOS binary, respring, commit, publish or claim runtime success. Parent owns whole-project compile/link/package verification.
