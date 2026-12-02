<p align="center">
  <img src="docs/images/icon.png" width="112" alt="Awwthenticator icon">
</p>

<h1 align="center">Awwthenticator</h1>

<p align="center">Two-factor codes in your Mac's menu bar.</p>

<p align="center">
  <img src="docs/images/accounts.png" width="380" alt="Account list with codes and time remaining">
</p>

Awwthenticator generates the same codes as Google Authenticator. Open it from the menu bar or with Control-Option-A, type to search, and press Return to copy.

## Features

- Add accounts by scanning your screen, using the camera, choosing an image, or entering a setup key
- Import from and export to Google Authenticator
- Time-based and counter-based codes, 6 to 8 digits, with SHA-1, SHA-256, or SHA-512
- Optional lock with Touch ID or your Mac password
- Full keyboard control

<p align="center">
  <img src="docs/images/add.png" width="340" alt="Add account screen">
  <img src="docs/images/settings.png" width="340" alt="Settings screen">
</p>

## Install

Requires macOS 14 or later and Xcode.

```sh
git clone https://github.com/SR7D3V/awwthenticator.git
cd awwthenticator
./scripts/build.sh
```

This builds the app and installs it in `/Applications`.

The build uses your Apple signing certificate. You can create one for free in Xcode under Settings > Accounts > Manage Certificates. To build without one, run `SIGN_IDENTITY=- ./scripts/build.sh`. macOS will then ask for Keychain access again after each rebuild.

## Shortcuts

| Keys | Action |
| --- | --- |
| Control-Option-A | Open or close from any app |
| Up, Down | Select an account |
| Return | Copy the code |
| Option-Up, Option-Down | Reorder |
| Command-N | Add an account |
| Command-V | Import a copied QR code or link |
| Command-, | Settings |
| Escape | Go back or close |

## Security

- Setup keys are stored in the macOS Keychain and aren't synced to iCloud.
- The app is sandboxed and has no network access.
- The lock hides codes in the app. It doesn't add encryption beyond the Keychain.
- Keys exist only on your Mac. Export your accounts to a phone to keep a backup.

Export supports 6- and 8-digit codes with a 30-second interval, which is all Google's format can store.

## Development

```sh
swift test                    # run the tests
./scripts/build.sh debug      # build to .build/debug-app
open -n .build/debug-app/Awwthenticator.app --args --demo   # run with sample accounts
```

| Path | Contents |
| --- | --- |
| `Sources/AuthCore` | Code generation, link parsing, Google transfer format, Keychain storage |
| `Sources/Awwthenticator` | Menu bar panel, screens, camera, and lock |
| `scripts/icon` | App icon renderer |
| `Tests` | RFC 4226 and RFC 6238 test vectors, parsing, and storage |

## Credits

[Press Start 2P](https://fonts.google.com/specimen/Press+Start+2P) is licensed under the [SIL Open Font License](Resources/Fonts/OFL.txt).

Not affiliated with Google.
