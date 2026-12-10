# Changelog

## 1.0.1 — 2026-12-10

### Development Beta

- Added the CountriesXL logo, a branded installer banner, a development beta notice card, and copyright text.
- Added development beta and copyright notices to About.
- Required Developer ID Application and Developer ID Installer signing, notarization, stapling, and Gatekeeper validation in the release workflow.

- Added GitHub release checking, cancellable installer downloads, and macOS Installer handoff.
- Configured updates for TylerAustin7/Program-and-Features---macOS.
- Added an About icon button showing the preference pane version and build.
- Included installed-app search, location filters, sorting, list and grid layouts, and app management actions.
- Included fixes for viewport resizing, application discovery, wrapped apps, launch error reporting, and safe application operations.
- Included the native installer plug-in, packaging tooling, and repeatable verification checks.

### Updating an existing installation

Use **Check for Updates…**, then **Download and Install**. The package upgrades the pane at its existing system installation location. macOS Installer handles authorization and replacement. Reopen System Settings to load the new version. An older user-specific copy can be backed up using the installer’s post-install step.

### Distribution status

Local development packages are unsigned and are not notarized. The release workflow requires configured Developer ID certificates and notarization credentials before it can publish a distributable installer. Mac App Store installer certificates cannot be used for this GitHub distribution.

### Screenshots

The screenshots show the real AppKit preference-pane view in a standalone capture host, filtered to system applications. They do not depict the surrounding System Settings window.

![List view](Screenshots/list.png)

![Grid view](Screenshots/grid.png)

![CountriesXL installer plug-in](Screenshots/installer.png)
