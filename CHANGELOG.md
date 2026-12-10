# Changelog

## 1.0.1 — 2026-12-10

- Added GitHub release checking, cancellable installer downloads, and macOS Installer handoff.
- Configured updates for TylerAustin7/Program-and-Features---macOS.
- Added an About icon button showing the preference pane version and build.
- Included installed-app search, location filters, sorting, list and grid layouts, and app management actions.
- Included fixes for viewport resizing, application discovery, wrapped apps, launch error reporting, and safe application operations.
- Included the native installer plug-in, packaging tooling, and repeatable verification checks.

### Updating an existing installation

Use **Check for Updates…**, then **Download and Install**. The package upgrades the pane at its existing system installation location. macOS Installer handles authorization and replacement. Reopen System Settings to load the new version. An older user-specific copy can be backed up using the installer’s post-install step.

### Distribution status

The automated package is an unsigned development build and is not notarized. Developer ID Installer signing and Apple notarization remain necessary for a trusted public distribution build.

### Screenshots

The screenshots show the real AppKit preference-pane view in a standalone capture host, filtered to system applications. They do not depict the surrounding System Settings window.

![List view](Screenshots/list.png)

![Grid view](Screenshots/grid.png)
