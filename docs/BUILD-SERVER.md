# Building HopPlay on the Dash build server

Routine compilation and unit tests run on **Dash**, a Windows build machine on the owner's LAN. GitHub stays the source of truth, and GitHub Actions stays the publisher of releases and an independent check. Set up 2026-12-07.

Full host details, layout and script guarantees are documented in the FSMToolbox repository (`docs/android/BUILD-SERVER.md`). This page covers what is specific to HopPlay.

## Toolchain

- Gradle **8.9** through this repository's wrapper (`gradlew` / `gradlew.bat`), the same version CI pins. The wrapper pins the distribution's official SHA-256.
- JDK 17 (Temurin); Android platform `android-35`; build-tools 34.0.0.
- Builds use `-Pffmpeg=true`, as CI does.

## Commands (single line, PowerShell on Dash)

Routine build at an explicit branch or commit (unit tests plus both ABI APKs, debug-signed, **not distributable**):

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File D:\BuildServer\scripts\android-build.ps1 -Repo HopPlay -Ref main
```

Distributable build, signed with the permanent key (`-VersionCode` must exceed every earlier distributed build and every `v*-build.N` tag):

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File D:\BuildServer\scripts\android-build.ps1 -Repo HopPlay -Ref main -Release -VersionCode <N>
```

Outputs: logs in `D:\BuildServer\logs`; APKs named `HopPlay-<version>[-vc<code>]-<sha7>-<timestamp>-app-<abi>-debug.apk` in `D:\BuildServer\artifacts\HopPlay[\release]`, with a `.sha256` file. The exit code is Gradle's own; see the script header in `tools/build-server/android-build.ps1` for the others.

First verified build: branch `build/gradle-wrapper-dash` @ `0dc5185`: exit 0, 18/18 unit tests, arm64-v8a and armeabi-v7a APKs, 191 s on a cold cache.

## Signing

The permanent identity is the existing `hopplay-release.jks` used by GitHub Actions (secrets `HOPPLAY_KEYSTORE_BASE64`, `HOPPLAY_STORE_PASSWORD`, `HOPPLAY_KEY_ALIAS`, `HOPPLAY_KEY_PASSWORD`, set 2026-11-14). **Never generate a replacement:** devices with HopPlay installed accept updates only from this key.

### Custody

The keystore, its passwords and backups are the product owner's. No development agent creates, holds or types them. GitHub secrets cannot be read back, so the owner places the original `.jks` on Dash.

### One-time setup on Dash (owner, single lines)

1. Copy the existing keystore into the restricted signing directory (only the build account, SYSTEM and Administrators can read it):
   `Copy-Item E:\hopplay-release.jks D:\BuildServer\signing\hopplay-release.jks`
2. Store its passwords, DPAPI-encrypted for the build account. The script checks them and prints the public certificate SHA-256:
   `powershell -NoProfile -ExecutionPolicy Bypass -File D:\BuildServer\scripts\new-signing-credentials.ps1 -App HopPlay`
3. Commit the printed fingerprint as `signing/release-certificate.sha256`. It must match the signer of the APKs already published on GitHub Releases.

### Backups (owner)

Keep two independent encrypted copies of `hopplay-release.jks`, outside Dash and GitHub: the password manager (attachment, next to both passwords) and an offline encrypted medium. Test each copy; it must show the approved SHA-256:

`& "$env:JAVA_HOME\bin\keytool.exe" -list -v -keystore E:\hopplay-release.jks`

### Rules enforced

- Dash and CI both refuse to sign or publish without `signing/release-certificate.sha256`, and fail if any APK's signer differs (checked with `apksigner`).
- Dash also checks the keystore before building, checks package `com.hopplay` and the versionCode with `aapt2`, and rejects a log containing credential text.
- **Version codes:** one sequence. CI uses `max(run number, highest v*-build.N tag + 1)`; Dash requires a code above every tag and ledger entry. A Dash-distributed build gets the same `v<version>-build.<code>` tag on GitHub (created from GitHub, never pushed from Dash).
- **Before distributing a new build,** prove it updates the previous one in place with data kept, on a USB-connected phone:
  `powershell -NoProfile -ExecutionPolicy Bypass -File D:\BuildServer\scripts\verify-update.ps1 -Package com.hopplay -OldApk <previous.apk> -NewApk <new.apk>`
