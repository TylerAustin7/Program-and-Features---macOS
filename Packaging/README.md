# macOS Installer plug-in

`InstallerPlugin/PFInstallerSection.m` supplies an `InstallerSection` and a programmatic `InstallerPane` for macOS Installer. The section appears as **App management** after the standard Install stage. Backup/migration is permitted only after Installer reports successful installation, so cancellation or failure leaves an existing user copy intact. The pane explains the features and how to open Program and Features after installation. It does not collect credentials; macOS Installer manages authorization and the payload transaction. The optional backup action moves an obsolete user copy only after successful installation and explicit consent.

## Build

Build **Program and Features** in Xcode first. Then pass the built preference pane to the packaging command:

```sh
python3 Packaging/build-installer.py '/absolute/path/to/Program and Features.prefPane'
```

The command compiles the separate Installer plug-in using the selected Xcode toolchain, matches the payload's architectures and minimum macOS version, and embeds the plug-in using `productbuild --plugins`. There is no Installer plug-in target template in this Xcode installation, so the packaging command builds the bundle independently of the preference-pane target.

Output: `dist/Program and Features.pkg`. A custom `--output` must be outside the input preference-pane bundle; direct and symbolic-link paths into the input are rejected before packaging to protect signed resources. Open it in macOS Installer to review the custom step. Completing installation installs the pane at `/Library/PreferencePanes/Program and Features.prefPane` for all users. The package is not installed automatically by the build command.

Bundle relocation is disabled so Installer does not redirect the payload to an existing user-specific copy. After successful installation, if Installer finds a user-specific copy with the matching bundle identifier (including a renamed copy), the custom step offers a user-approved backup to activate the system-wide version. Continue remains available if you choose to keep the old copy or the backup fails; the old copy may still hide the system version until you move it yourself. If you choose backup, the old pane is moved to `~/Library/Application Support/Program and Features/Backups`; it is not deleted. Detection refreshes after each backup so multiple obsolete copies can be handled. If the user-pane directory cannot be checked, the step shows a diagnostic and permits continuing with a manual check later; an absent directory is treated as an ordinary empty result. Command-line installations do not run UI plug-ins, so administrators must resolve user-specific copies separately when deploying that way.

## Distribution signing

The default output is a local development package. For distribution, first build a Release preference pane signed with Developer ID Application, then provide the matching signing identities:

```sh
python3 Packaging/build-installer.py '/absolute/path/to/Release/Program and Features.prefPane' \
  --application-identity 'Developer ID Application: Your Name (TEAMID)' \
  --installer-identity 'Developer ID Installer: Your Name (TEAMID)'
```

Both identities are required together for a signed distribution build. The script verifies the supplied payload signature, requires Developer ID Application signing, and rejects debugging entitlements in distribution mode. The first identity signs the plug-in, and the second signs the product package. The script preserves the supplied payload's signature. Notarize and staple the resulting package using your organization's configured Apple notarization credentials before public distribution.

## Verification

The generated development package was expanded with `pkgutil --expand-full` and checked for its plug-in section order, plug-in code signature, system installation domain, and preference-pane payload. A native host check loaded the extracted principal class, created its first pane, and checked navigation and content sizing. The stored regression runner also verifies consent-gated user-copy backup and navigation. Completing an install through the real macOS Installer remains a manual check.

References: the selected macOS SDK's `InstallerPlugins.framework` headers define `InstallerSection`, `InstallerPane`, and their loading lifecycle; the local `productbuild(1)` manual documents `--plugins`. Apple also describes these plug-ins as code loaded by an Installer host process in [this Developer Technical Support discussion](https://developer.apple.com/forums/thread/799002).
