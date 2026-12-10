# Repeatable checks

Build the preference-pane target in Xcode, then build the `.pkg` with `Packaging/build-installer.py`.

Run the native feature and packaging checks with the resulting artifacts:

```sh
python3 Verification/run-checks.py '/absolute/path/to/Program and Features.prefPane' 'dist/Program and Features.pkg'
```

Before loading either bundle, the runner verifies both pane signatures and compares the entire packaged pane with the tested build, including file hashes, directories and literal symbolic-link targets. Mutated disposable executable and resource copies prove that mismatched payloads are rejected; those copies are never loaded or executed. Sort fixtures explicitly check natural numeric ascending order, descending order, recent modification dates and equal-name/path tie breaking.

Layout initialization is isolated from live scans of the developer Mac; fixture discovery still uses the real scanner, and a separate deterministic scanner exercises actual asynchronous refresh scheduling. Timeout diagnostics are separate from stale-cache assertions.

These checks verify frame/fitting-size agreement in two plain-host sizes and simulate a pane embedded in an oversized scrolling document, resize the viewport, select My applications, use long app names, check control visibility, empty search and filtering while discovery is in progress, verify queued refresh requests, preserve keyboard focus across filtering, scroll position when loading more rows, and loaded rows plus the visible app offset across list/grid toggles and column-changing resizes, and distinguish a damaged app bundle from a folder-only `.app`. Metadata replacement, version changes, flat app bundles and fallback from invalid/blank display names to valid bundle names are also checked. Wrapped iOS-on-Mac fixtures verify contained metadata/version/executable lookup, a single outer app record, damaged wrapped APPL bundles and rejection of escaping WrappedBundle links. Actions retain the outer app path. Explicit non-application bundle types are rejected. Executable validation fixtures cover renamed executables after an update, flat layouts, directories, invalid path components and missing executable permission. Fixture executables are never run. Root diagnostics distinguish an absent directory from a regular-file root and a child blocked by that file. A two-root discovery fixture checks that My applications preserves a user link while All locations deduplicates its shared target. A deterministic scanner exercises the real asynchronous refresh lifecycle and verifies icon-cache invalidation. They compile and exercise the uninstall command with ordinary credentials against temporary fixtures, including unusual filenames, near-limit ASCII/Unicode filenames, changed file identity, occupied destination directories/files/broken links and cancellation. Link-cleanup fixtures check that changed links and replacement files remain untouched and that an already absent link is a successful no-op. They expand the installer, verify payload location, compiled payload/plug-in/distribution architecture agreement, declared OS minimums, managed product/version, system-only installation domains and plug-in code signature/section order, load its principal class, and test user-copy backup and navigation using temporary directories. The Installer state is simulated to prove that unfinished and failed installs cannot move an old copy, and that a successful install can. Renamed and multiple user panes are identified by bundle identifier. Tests also cover continuing without backup, repeated backup clicks, replacement by an unrelated product, a blocked backup destination with source preservation and successful retry, and rejecting a succeeded-without-started state. Installer checks also distinguish failed directory discovery from an absent directory and confirm that Continue remains available. Incomplete signing-identity pairs and direct/symlinked output paths into the input pane are rejected before packaging; disposable input resources remain unchanged. LaunchSmokeCheck intercepts the workspace boundary to verify asynchronous launch errors, successful completion, main-thread reporting, detached or hidden panes (including hidden ancestors) and stale/invalid targets. Finder reveal checks intercept the workspace to verify normal apps, preservation of listed shortcuts and rejection of malformed, removed or broken-link targets without opening Finder. It also intercepts worker and progress-sheet boundaries to verify changed metadata is rejected before handoff and cancellation clears operation state while preserving selection/files. Operation failure fixtures also verify result suppression for a hidden pane, hidden ancestor or detached view, while still clearing busy state and preserving selection/files; a visible-pane case retains error reporting. Successful wrapped-app fixtures also check outer targeting for Open/Finder/the operation worker, a temporary move, preserved inner metadata, shortcut cleanup, selection clearing, a refresh request and hidden/visible result behavior. The success worker moves only disposable directories; reload is intercepted. Real sheet presentation is not tested by that CLI harness. No installed applications are launched or uninstalled, and no administrator prompt is invoked.

Run the Swift Testing suite for optional standalone-app purchase state:

```sh
CLANG_MODULE_CACHE_PATH=/tmp/pf-swift-module-cache xcrun swift test \
  --package-path Verification/PurchaseChecks \
  --scratch-path /tmp/pf-purchase-checks --disable-sandbox
```

The tests inject entitlement snapshots and failures; they never contact the App Store. The ten tests cover configuration (including either product alone), access changes, restore behavior, cancellation, late results after cancellation, concurrent refresh and rejecting non-app hosts. Source symlinks ensure these tests compile the actual purchase source rather than copied implementations.

The SwiftUI demo can be typechecked independently because it is not the AppKit preference-pane interface:

```sh
xcrun swiftc -swift-version 6 -typecheck -target arm64-apple-macos26.0 \
  -module-cache-path /tmp/pf-swift-module-cache -Xfrontend -disable-sandbox \
  ReceiptValidator.swift PurchaseStatusManager.swift ContentView.swift
```

The sandbox flags apply only to local compiler/macro tooling. They do not change the shipped product's entitlements or runtime permissions. Use the appropriate target architecture for your development Mac.

Live checks still needed before release: System Settings across supported OS versions, VoiceOver and keyboard navigation in the real host, an administrator authorization/cancellation cycle, successful trash/restore of a disposable installed app, actual App Store products in a standalone app, full Installer installation/upgrade, Developer ID signing and notarization.

Optional source-level static analysis for the two Objective-C implementations:

```sh
xcrun clang --analyze -fobjc-arc -Xanalyzer -analyzer-output=text \
  'Program and Features/Program_and_Features.m' -o /tmp/program-features-analysis.plist
xcrun clang --analyze -fobjc-arc -Xanalyzer -analyzer-output=text \
  InstallerPlugin/PFInstallerSection.m -o /tmp/program-features-installer-analysis.plist
```

Static analysis is supplementary; it does not run System Settings, Installer, or administrator authorization.
