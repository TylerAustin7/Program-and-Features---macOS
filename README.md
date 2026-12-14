# Program and Features for macOS

A macOS preference pane for browsing and managing installed applications, with search, location filters, sorting, list and grid layouts, and application actions.

The pane includes an About button and GitHub update checking with cancellable installer downloads. Downloaded packages open in macOS Installer for review and authorization.

## Build

Open `Program and Features.xcodeproj` in Xcode and build the **Program and Features** target. Configure signing for your own development team when building on another Mac. Swift package dependencies are resolved by Xcode.

See [Packaging/README.md](Packaging/README.md) for building a `.pkg`, signing, and distribution instructions. See [Verification/README.md](Verification/README.md) for repeatable checks and remaining manual validation.

## GitHub updates

`PFUpdateRepository` in `Program and Features/Info.plist` points to `TylerAustin7/Program-and-Features---macOS`. Publish stable GitHub Releases using numeric version tags such as `v1.0.1`, newer than the installed `CFBundleShortVersionString`. Attach exactly one universal `.pkg` installer to each release. Source archives alone do not provide an installable update.

Sign and notarize installer packages for public distribution as described in the packaging guide. Users review and authorize installation through macOS Installer, then reopen System Settings to load the updated pane.

## License

See [CHANGELOG.md](CHANGELOG.md) for release notes and screenshots. The release workflow requires configured Developer ID signing and notarization credentials, builds and verifies a universal installer, and attaches the package, screenshots, changelog, and SHA-256 checksums to a GitHub Release. See [Packaging/README.md](Packaging/README.md) for credential configuration. The product is labeled Development Beta.

![Installed applications in list view]<img width="963" height="710" alt="List" src="https://github.com/user-attachments/assets/c2c9b176-44ed-42ec-9fcc-e3a899c0e5b7" />
)

![Installed applications in grid view]<img width="963" height="710" alt="Grid" src="https://github.com/user-attachments/assets/4f517d82-27f3-4913-80b6-f47110019841" />
)

[MIT](LICENSE)
