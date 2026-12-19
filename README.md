# VaultX

**An iPhone app for the things that are only yours.** VaultX locks up photos, videos, passwords and notes behind a PIN or Face ID, and encrypts messages and calls between people who use it.

<p align="center">
  <img src="VaultX-demo.gif" width="300" alt="VaultX on an iPhone: choosing an encryption level, opening a saved password, locking photos in the vault, encrypting a message and picking a voice changer">
</p>

Built by [Candice Agard](https://www.linkedin.com/in/candiceagard/) with SwiftUI, CryptoKit, Firebase and WebRTC.

## What it does

- **Vault:** passwords, notes, cards and documents, encrypted before they are saved.
- **Photos and videos:** each file gets its own key. Videos are encrypted in pieces, so a long one never has to fit in memory.
- **Messages:** every message is encrypted on your phone with a new key. The server only holds the scrambled version.
- **Calls:** encrypted voice calls between two VaultX users, with an optional voice changer.
- **Encrypted texts:** lock a message with a passphrase and send it by regular SMS.
- **Your choice of lock:** pick an encryption level, or build your own from two ciphers.

## Wireframes

Six main screens, first as plain layout, then in VaultX's own colors.

| Lo-fi | Hi-fi |
|---|---|
| [![Lo-fi wireframes of six VaultX screens: create a PIN, home, vault, encrypt a message, private chat and encrypted call](docs/lo-fi-wireframes.png)](docs/lo-fi-wireframes.png) | [![The same six screens in full color](docs/hi-fi-wireframes.png)](docs/hi-fi-wireframes.png) |

## How the locks work

1. A random 256-bit master key protects the vault. It is made on the phone.
2. Your PIN never encrypts your files directly. It seals the master key, so you can change the PIN without touching anything you saved.
3. Face ID opens a separate copy of that key. The iPhone Keychain releases it only after Face ID succeeds, and drops it if the enrolled faces change.
4. After five wrong PINs, the app makes you wait, and the wait gets longer each time.

| Part | Built with |
|---|---|
| Vault and files | AES-256-GCM, with ChaCha20-Poly1305 as an optional second layer |
| Messages | Curve25519 key agreement, HKDF-SHA256, AES-256-GCM |
| Calls | WebRTC (DTLS-SRTP) and CallKit |
| Accounts and delivery | Firebase phone sign-in and Firestore |

## Where to look in the code

- [`AuthManager.swift`](VaultX/AuthManager.swift): the PIN, Face ID and the master key
- [`CryptoEngine.swift`](VaultX/CryptoEngine.swift): the encryption levels
- [`VaultStore.swift`](VaultX/VaultStore.swift): saving items, photos and videos
- [`E2ECrypto.swift`](VaultX/E2ECrypto.swift): message encryption
- [`CallManager.swift`](VaultX/CallManager.swift): calls
- [`firestore.rules`](firestore.rules): who can read and write what on the server

## Run it yourself

You need a Mac with Xcode, an iPhone on iOS 26.4 or later, and a free Firebase project.

1. Clone this repo and open `VaultX.xcodeproj`.
2. In Firebase, add an iOS app, turn on phone sign-in and create a Firestore database.
3. Download your own `GoogleService-Info.plist` into the `VaultX` folder. It is left out of this repo on purpose.
4. In `VaultX/Info.plist`, replace the URL scheme with the `REVERSED_CLIENT_ID` from your file.
5. Publish the rules in `firestore.rules`.
6. Choose your own signing team in Xcode and run it on your phone.

The vault works without an account. Messages and calls need two phones signed in.

## Where it stands

VaultX is in progress. It has not had an independent security review, so please don't trust it with real secrets yet.

- If someone gets hold of your private message key, they could open messages sent to you earlier. Changing keys over time, the way Signal does, is not built yet.
- Calls connect directly between phones, so some strict networks will block them.
