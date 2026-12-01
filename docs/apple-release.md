# Signed Apple releases

The manual **Apple signed release** workflow builds a stable repository tag into an iOS Store package with its Watch app and widgets, a macOS Store package, and a universal Developer ID macOS DMG. Store packages can be uploaded to App Store Connect for TestFlight processing. The DMG contains an app with a stapled notarization ticket, and the DMG itself is signed, notarized and stapled.

The workflow uses GitHub-hosted `macos-26` runners and the checked-in Xcode project. It runs shared Apple tests before signing. It hashes the completed distributables and attests the final stapled DMG. Choose the channels and upload options when dispatching the workflow. The default options retain signed artifacts in Actions for 30 days. [GitHub macOS runners](https://docs.github.com/en/actions/reference/runners/github-hosted-runners), [Apple notarization](https://developer.apple.com/documentation/security/notarizing-macos-software-before-distribution)

## Apple setup

Use an active Apple Developer team with explicit identifiers for the six targets. The iOS and macOS apps share `io.airkeep`. The other identifiers are `io.airkeep.widgets`, `io.airkeep.watch`, `io.airkeep.watch.widgets` and `io.airkeep.macwidgets`. Enable the shared `group.io.airkeep` App Group and shared Keychain access for the profiles. The iOS, Watch and macOS apps also need production Push Notifications. Add macOS as a platform on the iOS App Store Connect record and complete the required configuration, including privacy information, before submitting for review. Verify the bundled privacy manifest against the data collected by the deployed service and the release configuration. [Add platforms](https://developer.apple.com/help/app-store-connect/create-an-app-record/add-platforms/)

Export the Store signing identities and their private keys together as a password-protected PKCS#12 file. Include **Apple Distribution** and **Mac Installer Distribution** identities. Export a **Developer ID Application** identity and its private key as a separate password-protected PKCS#12 file. The direct macOS app and widget targets enable the hardened runtime in the project. The Store and Developer ID profiles must carry the actual registered App Group. [Apple distribution certificates](https://developer.apple.com/help/account/certificates/certificates-overview), [Developer ID distribution](https://help.apple.com/xcode/mac/current/en.lproj/dev033e997ca.html)

Download distribution provisioning profiles for each Store target and ZIP them together. Include both the iOS and macOS profiles for `io.airkeep`. Download Developer ID profiles for the macOS app and widget and ZIP them separately. Use explicit bundle identifiers. The preparation script selects profiles by platform and validates the team, bundle identifier, App Group, expiration and distribution channel. It rejects development and registered-device profiles. It maps the selected profile UUIDs to their individual targets and generates manual-signing export options in private runner storage.

Create a **team App Store Connect API key** with permission to upload the Store apps and use the notarization service. Record its key ID and issuer ID and retain its `.p8` private key. Team keys support `notarytool`. Individual keys have different capabilities. [Creating API keys](https://developer.apple.com/documentation/AppStoreConnectAPI/creating-api-keys-for-app-store-connect-api), [Uploading builds](https://developer.apple.com/help/app-store-connect/manage-builds/upload-builds)

## GitHub configuration

Create an environment named `apple-release` and configure the following environment variables.

| Variable | Value |
| --- | --- |
| `APPLE_TEAM_ID` | Ten-character Apple Developer team identifier |
| `APPLE_BUNDLE_ID_PREFIX` | Registered identifier prefix, normally `io.airkeep` |
| `APPLE_APP_GROUP` | Optional registered App Group override, defaults to `group.` followed by the identifier prefix |

Configure these environment secrets.

| Secret | Contents |
| --- | --- |
| `APPLE_STORE_CERTIFICATES_BASE64` | Base64-encoded PKCS#12 containing Apple Distribution and Mac Installer Distribution identities and private keys |
| `APPLE_STORE_CERTIFICATES_PASSWORD` | Password for the Store PKCS#12 |
| `APPLE_STORE_PROFILES_BASE64` | Base64-encoded ZIP containing all six Store distribution provisioning profiles |
| `APPLE_DEVELOPER_ID_CERTIFICATE_BASE64` | Base64-encoded Developer ID Application PKCS#12 including its private key |
| `APPLE_DEVELOPER_ID_CERTIFICATE_PASSWORD` | Password for the Developer ID PKCS#12 |
| `APPLE_DEVELOPER_ID_PROFILES_BASE64` | Base64-encoded ZIP containing the macOS app and widget Developer ID profiles |
| `APP_STORE_CONNECT_KEY_ID` | API key identifier |
| `APP_STORE_CONNECT_ISSUER_ID` | API issuer UUID |
| `APP_STORE_CONNECT_KEY_BASE64` | Base64-encoded `.p8` API private key |

For a single channel, configure the certificate and profiles for that channel along with the shared team, bundle and API-key settings. Encode files without line breaks. On macOS, `base64 -i path/to/file | tr -d '\n' | pbcopy` places the encoded value on the clipboard for entering a secret. Keep the original files and their passwords in private storage.

Signing uses a temporary runner Keychain. The preparation script writes private files with restrictive permissions, and the release script removes its Keychain, installed profiles and private files when it exits. The signed output directory contains distributables and checksums. The direct macOS artifact also contains its attestation bundle. Artifact upload selects that output directory.

The workflow uses OpenID Connect for GitHub attestations. Repository settings and the GitHub plan must support artifact attestations. The build job grants `id-token` and `attestations` write access. Publishing the DMG uses a separate job with `contents` write access. [GitHub artifact attestations](https://docs.github.com/en/actions/how-tos/secure-your-work/use-artifact-attestations/use-artifact-attestations)

## Publish a coordinated release

### Prepare the version bump

From the repository root on a clean release branch based on `main`, run the version bump and regenerate the lockfiles and Xcode project. Use `patch`, `minor`, or `major` for the intended increment. This example bumps `0.5.4` to `0.5.5`.

```sh
uvx bump-my-version==1.8.1 bump patch
uv lock --directory agent
uv lock --directory server
npm install --prefix web --package-lock-only --ignore-scripts
xcodegen generate --spec apple/project.yml
uv run --no-project python scripts/check-version.py --tag v0.5.5
```

Review and commit the version and generated file changes, then merge the release PR into `main`. Use the version in `.bumpversion.toml` as the tag version.

### Tag and publish

Tag the merged release commit. Replace `MERGED_PR_COMMIT_SHA` with its SHA and `v0.5.5` with the version you prepared.

```sh
git fetch origin main
git tag -a v0.5.5 MERGED_PR_COMMIT_SHA -m 'Airkeep 0.5.5'
git push origin v0.5.5
```

The tag starts the container image builds and the PyPI package workflow. After the relay and dashboard images are published, **Container images** calls **Publish Airkeep release**. That workflow verifies the image digests against the tagged commit and builds the ESP32 firmware and universal Developer ID DMG. The direct Mac build uses the container workflow's run number.

The workflow checks the firmware and DMG checksums and verifies the attestation for the final stapled DMG before uploading the assets to the shared GitHub release. It publishes the release after all uploads succeed, then dispatches the web installer deployment. Verify the published GitHub release and check the PyPI and container workflow runs for the tag.

If publication fails, rerun the failed jobs from the tag's **Container images** run. To recover manually, run `gh workflow run release.yml --ref vX.Y.Z -f build_number=N` with the original container workflow run number after both release images are available.

## Build for TestFlight or test a Mac rebuild

1. Merge the intended release source to `main`, update the coordinated repository version and create the corresponding stable `vX.Y.Z` tag. The workflow verifies that the tag resolves to the checked-out commit, is an ancestor of `main`, and matches all versioned source files through `scripts/check-version.py`.
2. Dispatch **Apple signed release** from `main`. Enter the existing tag and an unused build number from 1 through 9999. Use `store` for App Store builds or choose `mac-direct` to test a signed Mac rebuild. Every target in the selected archive receives the supplied marketing version and build number.
3. Enable `upload_testflight` to upload the Store archives to App Store Connect. Apple must process an uploaded build before it appears for TestFlight testing. Manage tester groups and release review in App Store Connect. [Apple build uploads](https://developer.apple.com/help/app-store-connect/manage-builds/upload-builds)
4. Download the Actions artifacts and verify their checksums. For the DMG, verify its provenance with `gh attestation verify Airkeep-X.Y.Z-buildN.dmg --repo danohn/airkeep`. The attested digest covers the distributed DMG after stapling. [Verifying attestations](https://docs.github.com/en/actions/how-tos/secure-your-work/use-artifact-attestations/use-artifact-attestations)

The Store export uses Xcode's `app-store-connect` method and manual profile mappings. The optional upload uses `xcodebuild -exportArchive` with `destination=upload` and the API key. Build-number management is disabled so the requested build number remains in the uploaded archive. Inspect the installed Xcode version's supported keys with `xcodebuild -help`. [Xcode archive export files](https://help.apple.com/xcode/mac/current/en.lproj/deva1f2ab5a2.html)

The direct macOS job verifies the app's signature and hardened-runtime flag, submits the app ZIP to Apple's notary service, waits for acceptance, staples and validates the app, then creates the DMG. It signs the DMG, submits it for notarization, waits for acceptance, staples and validates it, and runs Gatekeeper assessment. It computes checksums after those operations. A notarization timeout or rejection fails the job. [Custom notarization workflows](https://developer.apple.com/documentation/security/customizing-the-notarization-workflow)

## Release verification

Publish the privacy notice and verify the App Store privacy answers against the [hosted data inventory](hosted-privacy.md). Use the [App Review checklist and notes draft](apple-review.md) for the current submission.

Verify Store builds on a physical iPhone, Mac, and Apple Watch through TestFlight, including pairing, account switching, sign-out, widgets, notifications and Live Activities. Verify the direct macOS DMG downloaded through a browser on a Gatekeeper-enabled Mac, including an offline launch after copying the app to Applications. Confirm that a new installation offers Hosted and self-hosted setup and that upgrades retain the saved relay origin.

The repository's automated checks cover shared Apple logic, simulator compilation and release-profile validation. Signed archives, App Store Connect processing, notarization and physical-device behavior require the configured Apple identities and services. Record the actual workflow run and resulting Store build identifiers with the release.
