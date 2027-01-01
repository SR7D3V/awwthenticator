<p align="center">
  <img src="docs/images/icon.png" width="112" alt="Awwthenticator icon">
</p>

<h1 align="center">Awwthenticator</h1>

<p align="center">Two-factor codes in your Mac's menu bar.</p>

<p align="center">
  <img src="docs/images/accounts.png" width="380" alt="Account list with codes and time remaining">
</p>

Awwthenticator generates the same codes as Google Authenticator. Open it from the menu bar or with Control-Option-A, type to search, and press Return to copy. For a quick tour inside the app, open **Settings > Help**.

## Features

- Add accounts by scanning your screen, using the camera, choosing an image, or entering a setup key
- Import from and export to Google Authenticator
- Time-based and counter-based codes, 6 to 8 digits, with SHA-1, SHA-256, or SHA-512
- Numbered accounts you can drag into any order, with a cat that helps move them
- Optional lock with Touch ID or your Mac password
- Full keyboard control

## Using it

- **Copy a code:** click it, or choose it with Up and Down and press Return. The window closes after copying.
- **Add an account:** click **Add**, then scan your screen, use the camera, open an image, or type the setup key. You can also paste a QR code image or setup link with Command-V, or drop an image on the window.
- **Reorder:** click **Edit**, then drag an account by its grip. The others slide out of the way. From the keyboard, Option-Up and Option-Down move the chosen account.
- **Rename:** click **Edit**, then click the account.
- **Remove:** click **Edit**, click the account, then **Remove**. Choose **Yes**, then confirm with Touch ID or your Mac password. Turn off two-factor on the site first, or you may lose access.
- **Move to your phone:** open **Settings > Export accounts** and scan the codes in Google Authenticator under **Transfer accounts > Import accounts**.
- **Long names** scroll sideways so you can read them. With **Reduce motion** on in macOS, they're shortened instead, and nothing animates.

<p align="center">
  <img src="docs/images/add.png" width="340" alt="Add account screen">
  <img src="docs/images/settings.png" width="340" alt="Settings screen">
</p>

## Install

Requires macOS 14 or later. Works on Apple silicon and Intel.

1. Download the DMG from [Releases](https://github.com/SR7D3V/awwthenticator/releases/latest).
2. Open it and drag Awwthenticator to Applications.
3. Open Awwthenticator. macOS will block it, because it isn't signed with a paid Apple developer account. Click **Done**.
4. Go to **System Settings > Privacy & Security**, scroll down, and click **Open Anyway**.

The app has no Dock icon. Look for the cat in the menu bar.

After an update, macOS may ask to let Awwthenticator access data from other apps, and to use the Keychain. This is the app's own data from the previous version. Choose **Allow**, then enter your Mac password and choose **Always Allow**.

To check the download, compare this with the SHA-256 in the release notes:

```sh
shasum -a 256 ~/Downloads/Awwthenticator-*.dmg
```

### Build from source

Requires Xcode.

```sh
git clone https://github.com/SR7D3V/awwthenticator.git
cd awwthenticator
./scripts/build.sh
```

This builds the app and installs it in `/Applications`. It uses your Apple signing certificate, which you can create for free in Xcode under Settings > Accounts > Manage Certificates. To build without one, run `SIGN_IDENTITY=- ./scripts/build.sh`.

## Shortcuts

| Keys | Action |
| --- | --- |
| Control-Option-A | Open or close from any app |
| Up, Down | Select an account |
| Return | Copy the code |
| Option-Up, Option-Down | Move the chosen account |
| Command-N | Add an account |
| Command-V | Import a copied QR code or link |
| Command-, | Settings |
| Command-? | Help |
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
./scripts/build-dmg.sh        # build the installer to dist/
open -n .build/debug-app/Awwthenticator.app --args --demo   # run with sample accounts
```

## License

[MIT](LICENSE)

## Credits

[Press Start 2P](https://fonts.google.com/specimen/Press+Start+2P) is licensed under the [SIL Open Font License](Resources/Fonts/OFL.txt).

Not affiliated with Google.
