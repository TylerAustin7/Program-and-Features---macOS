# Feature audit and remediation — 2026-11-30

Scope: the AppKit preference pane, app discovery and action menus, search/filter/sort and list/grid rendering, authorization/Trash handling, launch-registration repair, standalone purchase demo, Installer plug-in, and package builder. This review combines source inspection with the repeatable checks in `Verification/`. It is not an exhaustive review of third-party package internals or a certification of every macOS host behavior.

## Current feature verification status

| Feature | Evidence | Remaining verification |
| --- | --- | --- |
| App discovery and metadata | Native fixtures cover damaged/flat/wrapped iOS-on-Mac apps, changed metadata, bundle types, naming fallbacks and links across locations. | Cross-version discovery on supported Macs; iOS devices are outside the standard Mac application roots. |
| Search, filters and sorting | Native checks cover search/location behavior, loading state, deduplication and all three sort modes with tie breaking. | Real-host interaction and accessibility. |
| Resizing, list/grid and loading more | Geometry checks cover two plain-host sizes, three scrolling viewport sizes, nested scrolling, long labels, icon controls, focus, Show more scroll preservation and visible-app anchoring across layout/column changes. | Visual and accessibility checks in System Settings across supported releases. |
| Open and Show in Finder | Workspace-intercepted tests cover asynchronous launch errors/success, stale targets, detached/hidden views and revealing valid shortcuts. | Real launch, Finder and Gatekeeper/error interactions. |
| Uninstall | Exact command tested with ordinary credentials on temporary fixtures, including identity mismatch, cancellation, quoting and collisions, plus mocked operation-entry/cancellation state, temporary wrapped-app success/shortcut cleanup and result suppression after navigation. | Administrator authorization, App Management permissions, cross-volume moves and disposable installed-app trash/restore. |
| Repair Launch Registration | Current executable-path fixtures and task implementation review. | Actual registration behavior on supported OS versions; repair does not replace damaged files. |
| Optional standalone purchases | Ten injected Swift Testing cases pass; real product IDs remain unconfigured. | StoreKit/App Store products and verified transaction behavior in a standalone app. |
| Installer migration | Extracted plug-in tests exercise layout, navigation, directory-scan failures and simulated success/failure/backup conditions. | Full installation/upgrade in the real Installer host. |
| Packaging | Local package creation, expansion, signatures, whole-bundle payload/build matching, compiled architecture agreement, declared OS/product/domain/order checks and invalid signing/output arguments. | Real Developer ID signing and notarization. |

## Findings and changes

| Area | Finding | Resolution |
| --- | --- | --- |
| Discovery and refresh | A refresh requested during an active scan was discarded. After an operation, the displayed list could remain stale. | Requests now queue one follow-up scan, and stale scan results are discarded before publication. |
| Discovery | A folder-only `.app` should not be listed, but a damaged application must remain available for removal. | Discovery now validates application bundle metadata and directory status without requiring its executable to exist. Uninstall accepts damaged bundles; launch-registration repair still requires an executable. |
| Layout | The preference pane could inherit an oversized host document, clipping the right-hand controls. | It tracks the enclosing clip viewport. Regression checks cover oversized host documents, viewport scrolling, three window sizes, My applications and long names. |
| Cards | Long labels could influence card widths. | Labels are constrained to their card and allowed to truncate. |
| Appearance | Cached layer colors did not respond to a host appearance change. | Semantic background and border colors are resolved again on effective appearance changes. |
| Empty results | The cached grid-column count was stale after rendering an empty result set. | The layout state is updated before either the empty or populated rendering path. |
| Uninstall | Source validity was checked before the authorization dialog, but not against the originally confirmed file identity. | The confirmed filesystem device/inode is captured and rechecked before the operation and by the authorized command after the prompt. System/host protections remain. |
| Uninstall errors | Separate sequential stdout/stderr reads could block if the error pipe filled. A missing Trash URL could theoretically return an empty error. | Output is drained through one pipe; missing Trash now always produces an error. Cancellation preserves the selected app. |
| Unfinished update code | The header exposed missing update/filter action implementations, a fake App Store ID, guessed Homebrew cask names and an invalid Sparkle AppleScript. | Removed the unsupported public hooks and dormant implementations. No update capability is advertised in the actual menu. |
| Header consistency | The `.m` redeclared the class instead of importing its header; properties and dependency imports disagreed. | The implementation imports one minimal header and keeps implementation state private. The unused MASShortcut import is removed. |
| Purchase verification | Dormant receipt code parsed receipts without calling cryptographic validation. | Replaced it with StoreKit-verified entitlement iteration; unverified/revoked purchases cannot grant access. This was optional demo code, not an established live premium gate in the preference pane. |
| Purchase refresh | The old method discarded the entitlement sequence and fetched an app transaction instead of synchronizing purchase status. | Refresh reads verified entitlements; an explicit Restore Purchases action calls `AppStore.sync()`. |
| Purchase host and configuration | Placeholder product IDs and `Bundle.main` could refer to the System Settings host rather than a standalone product. | Placeholders are rejected, unconfigured builds show an explicit unavailable state, and StoreKit calls reject non-app/plug-in hosts. Real product IDs must be supplied by a standalone app. |
| Purchase state | Concurrent refreshes could duplicate work; failures replaced meaningful status without a clear refresh lifecycle. | Added an in-progress guard, explicit errors, and retention of the last verified snapshot on a fetch failure. Non-renewing subscriptions are not granted permanent access without a duration policy. |
| Installer upgrades | A system-wide install could be hidden by an older user-specific pane. | The custom step appears after the Install stage and permits a consent-gated backup only when Installer reports success. Failed or unfinished installations leave the user copy intact. No privileged install script modifies user files. |
| Installer content | A fixed-height custom pane did not provide a scrolling fallback for wrapped content. | The step uses a scrolling document and is checked at compact and larger sizes. |
| Distribution | Signing flags could create a package around an unverified/development-signed payload. | Payload signatures are verified. Distribution mode requires both identities, a Developer ID Application payload, and no `get-task-allow` entitlement. Local development packages remain explicitly identified. |
| Verification | Earlier host checks lived only in temporary files. | Native regression checks and a ten-test Swift Testing suite are now stored in `Verification/`. |

## Second-pass findings and fixes

A second review found additional edge cases that the first pass did not cover:

| Finding | Fix and evidence |
| --- | --- |
| Damaged applications disappeared from discovery and could not be uninstalled. | Metadata-based app recognition now accepts a damaged bundle; a fixture proves it is recognized while an empty folder merely named `.app` is rejected. |
| Pre-install migration could hide the old working pane even if the new installation failed or was cancelled. | Migration is now a post-install step, and the backup action checks `installStarted` and `installSucceeded`. Tests prove that unfinished/failed installs preserve the original, while a successful install allows its backup. |
| Show more could reset the app list while rebuilding its rows. | The viewport position is captured and restored after layout; a regression check preserves a nonzero offset. |
| Failed Open actions produced no feedback. | An explicit error explains repair/reinstall options. Alerts are skipped safely when the hosting window is gone. |
| Icon storage grew without a bound, and pending icon operations retained the pane. | A 256-entry `NSCache` replaces the dictionary; queued icon blocks use a weak pane reference. |
| Repair's short title implied more than the operation performs. | The menu now says Repair Launch Registration. |
| A renamed input bundle could be packaged under a filename different from the one the migration UI detects. | The payload always uses the canonical Program and Features.prefPane filename. |

The second-pass Xcode build reports no warnings. The expanded native regression suite and regenerated package checks pass, including the new failure-before-migration and damaged-application cases. The standalone purchase source is unchanged since its eight-test pass.

## Third-pass findings and fixes

| Finding | Fix and evidence |
| --- | --- |
| Removing a linked application could leave a broken link in the discovered location. | After successful uninstall, remove the original link only when it remains a symbolic link with the same raw target. Ordinary user permissions apply. Fixtures prove target preservation and rejection of replaced links and regular files. |
| Cancelling a purchase refresh could still publish a late entitlement result. | Check cancellation before and after asynchronous work. A regression test proves the previous verified state is retained. |
| Purchase configuration required both premium and subscription identifiers. | Either configured product is sufficient. Both single-product configurations are tested. |
| Renamed or multiple obsolete user panes escaped migration detection. | Match preference panes by the packaged bundle identifier, refresh detection after each backup and offer the next matching copy. Temporary fixtures exercise renamed and repeated backups. |
| Rebuilding cards discarded keyboard focus. | Restore focus to the same app's More button, fall back to search when it disappears, and focus the first newly added card after keyboard-triggered Show more. A native window fixture verifies focus survives filtering. |
| Malformed metadata types and equal-name sort ties lacked explicit handling. | Validate metadata value types and use paths to break equal-name sort ties. |

The third-pass Xcode build, Swift 6 source typecheck, ten Swift Testing tests and expanded native/package checks pass. The development package was regenerated. Native tests use temporary fixtures; no installed application was uninstalled and no administrator prompt was invoked.

## Fourth-pass findings and fixes

| Finding | Fix and evidence |
| --- | --- |
| Optional migration blocked Installer's Continue until the old copy was moved. A backup permission failure could trap users after successful installation. | Continue now remains available; backup is optional and the notice explains that the old copy may still hide the new version. Native tests verify that continuing preserves the user copy. |
| A delayed backup click could use a missing or replaced selection. NSBundle could cache stale product metadata. | Guard missing selections and reread Info.plist before moving anything. Fixtures cover repeated clicks and replacement by an unrelated product. |
| Adding a UUID could exceed the filesystem filename limit for long app names. | Bound the descriptive prefix by UTF-8 bytes while preserving composed characters. Native checks and actual temporary-file moves cover near-limit ASCII and Unicode filenames. |
| Supplying only an Application signing identity bypassed the documented requirement for both identities. | Reject either incomplete signing pair before packaging; the runner checks both argument combinations. |
| Copying a completed package directly over an existing output could leave it incomplete if copying failed. | Copy into a staging directory beside the destination, then atomically replace the package. |

The fourth-pass Xcode build and expanded native/package regression suite pass. All ten purchase-state tests also pass. The package remains a development artifact; real authorization and installation flows retain the live-test limits below.

## Fifth-pass findings and fixes

| Finding | Fix and evidence |
| --- | --- |
| NSBundle cached old metadata after an app was replaced or updated while Settings stayed open. | Recognition and scan name/version data now read current Info.plist from disk, supporting Contents and flat bundles. Localized names still read InfoPlist.strings. A native regression failed against the old binary, then passed after replacing APPL metadata with BNDL and refreshing the version. |
| An occupied Trash destination directory caused mv to nest the selected app inside it. | Reject existing destinations, including broken symbolic links, before moving. Require source absence and a real destination directory before returning success. Temporary fixtures reproduce the original failure and now verify directory, file and broken-link collisions preserve both entries. |

The fifth-pass Xcode build, expanded native/package checks and all ten purchase tests pass. The development package and installed pane have been refreshed. The source identity is still checked before moving; post-move checks verify the outcome without requiring inode preservation across volumes. These checks reduce errors but do not eliminate the concurrent filesystem mutation limits described below. No actual installed apps are removed by verification.

## Sixth-pass findings and fixes

| Finding | Fix and evidence |
| --- | --- |
| Global discovery deduplication discarded user-directory links when the target was already found in another root. My applications could incorrectly be empty for those apps. | Preserve each discovered entry with its canonical target and deduplicate only after applying location/search filters. All locations shows one target, while My applications uses the original user link. A temporary two-root discovery fixture reproduced the loss, then passed after the fix. |
| Refresh retained icons cached before an application update; old icon operations could also complete after cards were rebuilt. | Clear icon cache on publication of a completed scan and accept icon callbacks only for the current render generation and a surviving image view. A deterministic scanner drives the actual asynchronous refresh lifecycle; its stale-cache assertion failed before the fix and passes afterward. |

Discovery was extracted into a synchronous worker method so native fixtures exercise the same scanner as the background refresh. File actions retain the original entry path and continue validating the resolved target. The review also revisited purchase state and package/migration code; no additional confirmed defects were found there in this pass. Clang static analysis completed without diagnostics for both Objective-C implementations. The Xcode build, Swift 6 typecheck, expanded native/package suite and all ten purchase tests pass; the development package and installed pane are refreshed. The native run-loop harness logged a HIServices XPC connection error, so actual icon appearance still needs a live-host check even though cache lifecycle assertions passed. This is not proof of absence of bugs, nor a substitute for the live-host checks below.

## Seventh-pass findings and fixes

| Finding | Fix and evidence |
| --- | --- |
| Compatibility inference accepted a bundle declaring a non-application package type when its filename ended in .app and it had an executable. | An explicit package type must be APPL; compatibility inference applies only when that key is absent. A BNDL fixture with a runnable file reproduced the incorrect recognition before the fix. Damaged APPL bundles remain removable. |
| Repair validation used NSBundle's cached executableURL, so an update that renamed the executable could reject an otherwise valid application. A searchable directory could also pass the previous executable permission check. | Resolve the current CFBundleExecutable filename from disk using the matching macOS or flat bundle layout, and require a regular file with executable permission. Reject path components that escape the expected executable directory. The helper is used by repair and legacy app recognition. Fixtures prime NSBundle with the old executable, replace it with a differently named file, and verify current lookup; directory, invalid-path, flat-layout and missing-execute-bit cases are checked. No fixture executable is run. |

The review revisited scan scheduling, location filtering, actions, package creation and migration state. The Xcode build, both Objective-C static analyses, native/package regressions and all ten purchase tests pass. The development package and installed pane are refreshed. Remaining live-host and distribution limitations are unchanged.

## Eighth-pass findings and fixes

| Finding | Fix and evidence |
| --- | --- |
| Open used the general URL-opening Boolean result and could not report a later application-launch failure. | Use the app-specific openApplicationAtURL:configuration:completionHandler: API and present its actual error with repair/reinstall guidance. Apple documents that the completion runs on a concurrent queue, so error UI is explicitly dispatched to the main queue. |
| A stale card could open a path that had been replaced by a non-app; a delayed launch error could outlive the pane's window attachment. | Revalidate the resolved target before requesting launch, hold the pane/window weakly and suppress reporting if the pane is no longer in the captured window. |

A new LaunchSmokeCheck harness intercepts the workspace boundary without starting applications. It checks delayed failure details, success without an error alert, main-thread reporting, pane detachment, malformed menu data and targets whose metadata disappears. The preference pane's static analysis completes without diagnostics. The Xcode build, expanded native/package suite and all ten purchase tests pass. The development package and installed pane are refreshed. This pass also reviewed the existing scan, repair, purchase and Installer paths; their live-test limits below still apply.

The API's asynchronous status and callback contract are documented in [Apple's application-launch reference](https://developer.apple.com/documentation/appkit/nsworkspace/openapplication%28at%3Aconfiguration%3Acompletionhandler%3A%29). The previous openURL: API is not being described as deprecated; the new API provides the application-specific completion needed here.

## Ninth-pass findings and fixes

| Finding | Fix and evidence |
| --- | --- |
| Changing search/filter/layout during discovery replaced the loading count and empty-state message with a completed zero-app result. | Both status displays retain the discovery state until scan publication. A native test reproduced the misleading completed-empty state before the fix, while existing completed-result checks still cover normal filtering. |
| A late launch error could still be reported when the pane remained attached to its window but was hidden, including through a hidden ancestor. | Launch completion now checks effective view visibility as well as window attachment. Workspace-intercepted regression tests reproduce the hidden-pane failure and check both directly hidden views and hidden containers without launching applications. |

The Xcode build, preference-pane static analysis, expanded native/package regression suite and all ten purchase tests pass. The development package and installed pane are refreshed. The review also revisited scan publication, file actions and Installer backup state. No additional confirmed defect was found in those paths during this pass. System Settings host behavior, real authorization, full Installer upgrades and signing retain the release limits below.

## Tenth-pass findings and fixes

| Finding | Fix and evidence |
| --- | --- |
| A malformed, empty or whitespace-only CFBundleDisplayName masked a valid CFBundleName, causing incorrect labels and corresponding name-search/sort behavior. | Evaluate each localized/base name candidate in priority order and accept only a nonblank string before falling back to the directory name. Scanner fixtures reproduced the incorrect fallback and now cover numeric, empty and whitespace-only display names. |

The Xcode build, both Objective-C static analyses, expanded native/package checks and all ten purchase tests pass. The development package and installed pane are refreshed. This pass revisited file-operation validation, discovery and package creation. The current feature matrix above makes the automated/live-test boundary explicit rather than treating a local build as release certification.

## Eleventh-pass findings and fixes

| Finding | Fix and evidence |
| --- | --- |
| Installer treated a failed user-pane directory scan as a successful empty scan, hiding the migration notice even though an old copy could still mask the new version. | Preserve non-missing-directory enumeration errors and show a diagnostic with a manual-check fallback. Continue remains available and backup stays hidden when no matching copy is known. A non-directory fixture reproduced the hidden error; tests also verify that a genuinely absent directory remains a normal empty result. |
| The native layout harness started an uncontrolled scan of the developer Mac alongside fixture-driven refresh tests, and one run timed out with a misleading stale-cache message. | Isolate layout initialization from the live scan, retain a separate deterministic scanner for actual asynchronous scheduling, and distinguish timeout from stale-cache failure. The real queued-refresh implementation is still exercised explicitly. No timeout threshold was relaxed. |

The preference-pane build and Installer static analysis pass. The package is regenerated with the updated plug-in. Main preference-pane source did not change in this pass; there is no need to replace the identical installed pane. The expanded native/package suite passes twice consecutively after harness isolation, and all ten purchase tests pass. The remaining live-host and release checks still apply.

## Twelfth-pass findings and fixes

| Finding | Fix and evidence |
| --- | --- |
| The list/grid toggle reused the filter handler, resetting loaded rows to 60 and scrolling to the top. Column-changing window resizes rebuilt cards without preserving the visible app. | Layout changes now have their own handler, preserving the loaded limit and anchoring the viewport to the same app and relative offset. Resizing uses the same path when column count changes; viewport bounds still clamp at document edges. A regression reproduced the lost rows and reset scroll, then verified that 70 loaded apps remain and the same app offset survives both a toggle and resize. |

The Xcode build, preference-pane static analysis, expanded native/package suite and all ten purchase tests pass. The package is regenerated and the installed development pane is refreshed. This pass also revisited refresh and file-operation paths; remaining real-host, authorization, accessibility, Installer-upgrade and signing checks below are still required.

## Thirteenth-pass findings and fixes

| Finding | Fix and evidence |
| --- | --- |
| Shortcut cleanup reported a failure when Finder or another operation had already removed the link. | Treat ENOENT as completed cleanup while preserving errors for inaccessible, changed or replacement entries. A repeated-cleanup fixture reproduced the false warning before the fix; replacement-file/link checks remain in place. |
| Operation entry rechecked directory identity after confirmation but did not recheck bundle validity or repair executability before showing progress and handing off work. | Revalidate canonical path, protected status, identity, current app metadata and repair executability at entry. The Trash worker retains its own later validation; it already rejected invalid bundles before invoking osascript. A fixture changes APPL to BNDL without replacing the directory and verifies rejection before the intercepted worker is called. |
| The new operation-state test initially trapped when AppKit ordered a progress sheet in the CLI harness. | Keep real sheet presentation/dismissal behind narrow private methods and intercept those UI boundaries in the native harness. The test now checks operation state without ordering sheets or requesting authorization. A valid damaged-app fixture reaches the mocked worker, and cancellation clears busy state, keeps selection and leaves files intact. |

The Xcode build, preference-pane static analysis, expanded native/package regressions and all ten purchase tests pass. The package and installed development pane are refreshed. The progress-sheet test boundary is not live AppKit/authorization validation. The existing System Settings, authorization and filesystem-concurrency release limits remain. This pass also reviewed the current purchase and Installer paths; no additional confirmed issue was found there.

## Fourteenth-pass findings and fixes

| Finding | Fix and evidence |
| --- | --- |
| A pane in a plain, non-scrolling host used that parent's dimensions for its actual frame but still reported a fixed 720×560 fitting size. A smaller host could receive an inconsistent preferred layout size. | Report the enclosing clip viewport when present, otherwise the plain parent bounds, with the pane's own bounds as a safe fallback before attachment. A native regression reproduced a 480×400 frame with a 720×560 fitting size before the fix; it now checks matching sizes in two plain-host sizes alongside the existing nested-scroll tests. |

The Xcode build, preference-pane static analysis, expanded native/package checks and all ten purchase tests pass. The package and installed development pane are refreshed. This extends coverage to the non-scrolling host arrangement without claiming that every System Settings version has been exercised. Remaining live-host, authorization, accessibility, Installer-upgrade and signing checks still apply.

## Fifteenth-pass audit and verification improvements

No additional product defect was confirmed in this pass. Two verification gaps were closed:

- All three sort modes now have explicit native order assertions, including numeric names, equal-name path tie breaking and equal modification dates.
- Before loading bundles, the runner verifies source/payload signatures and requires matching Info.plist and executable hashes. A deliberately mutated temporary executable is rejected, proving that a stale or differing installer cannot silently pass checks against another build. This checks artifact consistency, not distribution authenticity or notarization.

The Xcode build, expanded native/package regressions and all ten purchase tests pass. Existing development artifacts matched; no installed pane replacement or package rebuild was necessary. Live-host, authorization, accessibility, Installer upgrade and distribution-signing limits remain.

## Sixteenth-pass findings and fixes

Discovery used `fileExistsAtPath:` to skip missing application roots. That Boolean also hides access and path-resolution failures, so some failed locations could disappear without the existing incomplete-scan warning. Root inspection now retains filesystem errors, skips only recognized missing-path errors, validates directory status and records a failed enumerator.

A disposable fixture covers a regular-file root, a root beneath that file (ENOTDIR) and a genuinely absent root. The previous installed development pane failed because it omitted the blocked child root from diagnostics; the rebuilt pane passes and preserves the ordinary absent-folder behavior. This reproduces a path-resolution failure, not an actual permission-denied scenario.

The Xcode build, Objective-C static analysis, native/package suite and all ten purchase tests pass. The development installer is rebuilt and its payload matches the tested pane. No installed application was removed or administrator prompt invoked. Live System Settings, accessibility, authorization, Installer upgrades and distribution signing remain unverified as described below.

## Seventeenth-pass findings and fixes

The Finder reveal action passed its menu data straight to `fileURLWithPath:` and Finder. Unlike Open, it did not report an app removed or replaced after scanning; malformed action data could also reach a Foundation argument exception. Reveal now validates a nonempty string and current application metadata, reports unavailable targets and uses the same injectable workspace boundary as Open. It reveals the original listed shortcut, preserving that existing behavior.

Native workspace-intercepted tests cover an ordinary app, a valid shortcut, missing/empty/non-string menu data, a removed app and a broken shortcut. Invalid targets produce diagnostics without requesting Finder. These tests do not exercise Finder's live UI. Source review also revisited purchase state, packaging, viewport observation and operation completion; no additional confirmed defect was found there.

The Xcode build, both Objective-C static analyses, expanded native/package suite and all ten purchase tests pass. The development installer is rebuilt; real authorization, System Settings accessibility, Installer upgrades and distribution signing remain release checks.

## Eighteenth-pass findings and fixes

Operation completion always scheduled a result sheet on its original window, even after its pane had been hidden or detached. Unlike asynchronous launch errors, repair/uninstall results could therefore interrupt a different Settings page. Completion now checks that the pane is still attached to the original window and visible before reporting its result. Busy-state cleanup, shortcut cleanup and successful-uninstall refresh still occur before that presentation check.

The native harness reproduces the failure against the earlier installed development pane using a mocked worker error; it performs no uninstall or authorization. The fixed pane passes hidden-pane, hidden-ancestor and detached-pane cases, preserves selection/files and clears busy state. A visible-pane case confirms that actual errors are still reported. Real sheet ordering and host navigation remain live tests.

The Xcode build, preference-pane static analysis, expanded native/package regressions and all ten purchase tests pass. The development installer is rebuilt and matches the tested binary. The current matrix was also corrected to distinguish tested sort modes and artifact matching from source-reviewed architecture selection. Remaining live-host, accessibility, authorization, Installer upgrade and distribution-signing limits still apply.

## Nineteenth-pass audit and verification improvements

No new product defect was confirmed after reviewing discovery, operation completion and Installer migration edge cases. A packaging verification gap was fixed: matching only Info.plist and the executable could accept a package with different UI resources or dependency resources. Both bundles could have valid individual signatures while still representing different builds.

The runner now compares complete bundle manifests before loading code: regular-file SHA-256 digests, directories and literal symbolic-link targets must all match. Unsupported filesystem entries fail verification. A disposable resource copy is modified and rejected without being loaded; the existing executable-mismatch fixture remains. This proves artifact consistency, not Developer ID authenticity or notarization.

The Xcode build, expanded native/package suite and all ten purchase tests pass. Existing development artifacts match in full, so no package rebuild or installed-pane replacement was needed. Live-host, accessibility, administrator authorization, real Installer upgrades and distribution signing remain outstanding release checks.

## Twentieth-pass audit and verification improvements

No additional product defect was confirmed during this pass's review of refresh/layout state, app actions, operation completion and Installer migration. Expanded the real extracted Installer plug-in harness to cover backup destination failure and recovery: a regular file blocks directory creation, original pane metadata and existing backups remain intact, Continue stays available and a later retry with a valid destination succeeds. A unique version marker verifies that the recovered backup contains the tested source metadata. An inconsistent simulated state (succeeded without started) also leaves the source unchanged and hides migration controls.

These are temporary-filesystem tests with simulated Installer state, not an actual system installation or real backup-failure sheet test. The Xcode build, Installer static analysis, expanded native/package suite and all ten purchase tests pass. The package continues to match the built pane in full; no product rebuild beyond the Xcode validation or installed-pane replacement was needed. The existing live-host, accessibility, authorization, Installer upgrade and signing limits remain.

## Twenty-first-pass findings and fixes

Wrapped iOS-on-Mac applications expose their metadata in the contained app referenced by `WrappedBundle`, rather than in a top-level Info.plist. The previous validator did not recognize that outer bundle. A read-only inspection found 254 such containers in /Applications on this Mac. The old installed development pane fails the new wrapped-app recognition fixture.

Metadata, localized-name resources and executable lookup now use a contained wrapped app when ordinary macOS/flat metadata is absent. The resolved link must name a direct `.app` child of the outer bundle's own `Wrapper` directory; escaping links are rejected. Listed paths and all management actions retain the outer app. Scanning also explicitly skips descendants at every `.app` boundary instead of relying only on filesystem package classification, preventing enumeration of inner app bundles.

Native fixtures verify current names/version, executable lookup, a single outer discovery record, damaged APPL wrappers and rejection of an external WrappedBundle link. An initial fixture assertion was corrected to compare resolved paths because macOS enumerated `/private/tmp` while its input used `/tmp`; this was a test-path issue. A read-only live scan recognizes 253 of the 254 wrapped containers as outer apps, with 450 total /Applications records and no failed roots. The remaining container lacks both an APPL package type and its declared executable and remains excluded by the existing legacy-app validation policy. These are Mac-installed mobile apps; this does not enumerate an iPhone/iPad.

The Xcode build, preference-pane static analysis, expanded native/package suite and all ten purchase tests pass. The rebuilt development package matches the tested bundle in full. No installed app was launched, repaired, uninstalled or changed. Real wrapped-app launch, launch-registration repair, administrator authorization and uninstall remain live checks, along with the existing System Settings accessibility, Installer upgrade and signing limits. DocumentationSearch could not create its local encoder; this fix is based on inspected local bundle structure and executable fixtures, not an assumed public WrappedBundle API contract.

## Twenty-second-pass audit and verification improvements

No additional product defect was confirmed in this pass's review of wrapped-bundle containment, metadata fallback and post-confirmation operation state. Closed a verification gap in the successful completion path: the intercepted worker now optionally moves only temporary wrapped-app fixtures to a temporary destination, rather than testing only cancellation and failure.

The expanded action harness confirms that Open receives the canonical outer wrapper, Finder receives the listed outer path and the operation worker receives the outer wrapper instead of the internal app. After a simulated successful move, it verifies preserved inner metadata at the destination, unchanged-shortcut cleanup, cleared selection, one refresh request and cleared busy state. Hidden-pane success suppresses the result while visible-pane success reports it. Reload is intercepted so these state tests cannot initiate a live scan of the developer's Mac.

The Xcode build, expanded native/package suite and all ten purchase tests pass. The package remains identical to the tested pane; product source and installed applications were unchanged in this pass. These are ordinary-user temporary moves behind a mocked worker, not verification of administrator authorization, macOS Trash semantics, a real app launch or real result-sheet presentation. Existing live-host, accessibility, Installer upgrade and signing release checks remain.

## Twenty-third-pass findings and fixes

The package builder accepted an output path inside its signed input preference pane. Since its final staging step replaces that path, a custom output could overwrite an input resource after signature verification and payload copying. The builder now resolves input/output links and rejects the input bundle itself or any output beneath it before reading metadata or invoking build tools.

Regression fixtures cover the input root, an existing resource path and a path through a symbolic-link alias. Each fails with a clear argument error and preserves a sentinel resource. A separate positive packaging run writes to an external temporary directory and verifies the original pane's signature afterward. No deliberately destructive package build was run against a real pane.

The Xcode build, expanded native/package suite, positive packaging run and all ten purchase tests pass. Existing distributed development artifacts still match the tested pane; the temporary positive-test package is cleaned up. No additional runtime app defect was confirmed during metadata/refresh review. Live System Settings, authorization, accessibility, real Installer upgrades and Developer ID/notarization remain release checks.

## Twenty-fourth-pass audit and verification improvements

No new runtime defect was confirmed during source review of discovery/wrapper boundaries, pane resize observation, app-action state and Installer configuration. Closed a compatibility-verification gap by inspecting the generated artifacts: `lipo` must report identical nonempty architecture sets for the payload and Installer plug-in, and the distribution's host architectures must match. Declared minimum macOS versions, managed product identifier, version and system-only installation domains must also agree across payload, plug-in metadata and distribution XML. The OS check compares declarations; it does not inspect every Mach-O deployment command or exercise an older operating system.

The Xcode build, both Objective-C static analyses, expanded native/package suite and all ten purchase tests pass. The existing package matches the tested pane in full; no product source change or installed-pane replacement was necessary. Real System Settings/Installer hosts, accessibility, administrator authorization, cross-volume Trash behavior and Developer ID/notarization remain release checks.

## Verified behavior

- Xcode builds the preference pane; its build log reports no warnings.
- The first-pass live, read-only discovery run found 548 runnable applications and passed search, descending-sort and grid checks. The second pass additionally verifies damaged-bundle recognition with fixtures rather than excluding those bundles.
- The three standalone Swift files typecheck under Swift 6 with the selected SDK.
- Ten Swift Testing tests pass: missing/placeholder configuration, entitlement removal, fetch errors, explicit restore, restore cancellation, concurrent refresh, single-product configuration, cancelled-refresh publication and rejecting the System Settings host context.
- Native regression checks pass for layout, filtering, long names, icon controls, queued refresh and uninstall command fixtures. Tests cover spaces, quotes, shell characters, non-ASCII text, newlines, file preservation, changed identity and cancellation without requesting administrator credentials.
- The `.pkg` is expanded and checked for its fixed system destination, disabled relocation, preference-pane payload, plug-in signature and section ordering.
- The extracted Installer section loads, preserves its first pane, supports navigation, backs up a temporary user copy and fits compact/larger content areas.

## Remaining release and live-test limits

- The generated package is a local development artifact. Real Developer ID identities and notarization credentials are not configured by this audit. Signing/notarization cannot be fabricated or inferred from a successful local build.
- The optional account demo has no real App Store product IDs and is not the installed-app-management interface. Purchases remain explicitly unconfigured. Real StoreKit transaction/signature behavior still requires a standalone app with configured products and StoreKit/App Store testing.
- Actual administrator prompts, macOS App Management permissions, trashing/restoring a disposable installed app, and full Installer installation/upgrade need interactive testing. No real installed apps were removed during these checks.
- The authorized Trash path uses Apple's administrator AppleScript mechanism and an inode check; it is not a dedicated privileged helper. The checks do not prove resistance to every adversarial concurrent filesystem mutation. The filename tests establish quoting correctness for the exercised cases, not a general security certification.
- Moving a bundle to Trash preserves its support files and documents. It does not run a vendor uninstaller, remove drivers/agents, unregister Homebrew casks or provide Finder's original-location Put Back metadata. Manual restoration by moving the bundle out of Trash remains available. Package-managed applications may need their package manager for a complete uninstall.
- Repair rebuilds launch registration through the bundled `lsregister` tool. It does not repair damaged app files. This utility path should be checked on every supported macOS release.
- Command-line package installs bypass Installer UI plug-ins. Fleet administrators must handle obsolete per-user copies separately. The GUI backup step runs in the Installer plug-in's user context; behavior under the actual Installer remote host still requires an installation test.
- VoiceOver, keyboard focus, translations and cross-version/System Settings UI behavior have not been certified. Third-party dependency source was consulted where used; this was not an exhaustive dependency vulnerability scan.

## Apple references

- [Executable filename metadata](https://developer.apple.com/documentation/bundleresources/information-property-list/cfbundleexecutable)
- [Apple bundle content layouts](https://developer.apple.com/documentation/bundleresources/placing-content-in-a-bundle)
- [StoreKit current entitlements](https://developer.apple.com/documentation/storekit/transaction/currententitlements)
- [Explicit App Store synchronization](https://developer.apple.com/documentation/storekit/appstore/sync%28%29)
- [Administrator AppleScript command behavior](https://developer.apple.com/library/archive/documentation/AppleScript/Conceptual/AppleScriptLangGuide/reference/ASLR_cmds.html)
- [Installer plug-in host discussion](https://developer.apple.com/forums/thread/799002)

Implementation and reproducible commands: `Verification/README.md` and `Packaging/README.md`.
