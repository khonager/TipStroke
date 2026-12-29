# iPhone and iPad

TipStroke runs on iPhone and iPad with iOS/iPadOS 16 or later. This branch opens the same Flutter gallery and drawing editor as Android. Dart owns the brushes, layers, selection, animation, gallery and project storage. The Apple host supplies file and media integration. Updates retain existing Flutter projects. See [storage and upgrade coverage](NATIVE_RETIREMENT.md). [Shared editor and project transfer](FLUTTER_LAB.md)

Opening a `.tipstroke` file from Files imports a copy into the gallery. TipStroke saves edits to its local copy and leaves the source file unchanged. The app declares `LSSupportsOpeningDocumentsInPlace` as false for this reason.

## Host boundary

The current Xcode app target builds the Flutter host, generated registrant and plugins. The shared editor handles drawing and storage. The host manages Pencil input, display orientation, drag and drop, document URLs and scene lifecycle. Earlier UIKit code is [archived](../legacy/README.md) outside the target.

The [tip test](BRUSH_LIBRARY.md#brush-performance-in-the-shared-editor) requests continued processing on iOS 26 during a user-started batch. The host registers the task at launch and reports each completed size. Cancellation from the system ends the batch. If scheduling is unavailable, the host requests short background time and tells the runner when it expires. On a device, test locking, switching apps and returning during a large sweep. Check that the report retains completed sizes and the system progress indicator disappears after Stop.

## Upload to TestFlight with GitHub Actions

**TipStroke TestFlight** runs on iOS-related pushes to `unstable` on a standard
GitHub-hosted `xcode-27` runner with Xcode 27.0. Before uploading,
the job checks the iOS SDK recorded in the signed IPA. Each signed
build uses the workflow run number plus seven. Version 0.1.1 starts with run 2
(build 9). A rerun appends its attempt number (for example, `9.2`). In App Store Connect, use the existing TipStroke
record for `de.khonager.tipstroke`.

Changes to the Flutter app and iOS sources on `unstable` publish the shared editor.
The shared build checks the signed device binaries and
reports Apple's processing state and linked tester groups. To reuse existing
internal groups when a build has none, enter the previous build number in the
optional group field.

Set the following repository Actions secrets once. From Linux with the GitHub
CLI authenticated in this checkout, substitute the paths to your own files:

```sh
base64 -w0 /path/to/distribution.p12 | gh secret set IOS_DISTRIBUTION_P12_BASE64
gh secret set IOS_CERTIFICATE_PASSWORD
base64 -w0 /path/to/TipStroke-App-Store.mobileprovision | gh secret set IOS_PROFILE_BASE64
gh secret set ASC_PRIVATE_KEY < /path/to/AuthKey_KEYID.p8
gh secret set ASC_KEY_ID
gh secret set ASC_ISSUER_ID
```

The distribution certificate must include its private key and match the App Store
profile. Use the key ID and issuer ID of a team App Store Connect API key with
upload access. If credentials are missing, the workflow compiles an unsigned
Release device build and reports the upload as blocked. After adding the secrets,
open the run and select **Re-run failed jobs**. After Apple processes the upload,
select the build in TipStroke’s TestFlight tab and assign it to a testing group.

## Build with Codemagic

The repository-root `codemagic.yaml` defines two workflows:

1. **ios-simulator** needs no Apple credentials. It runs scene tests
   and a create/draw/undo/save/reopen UI flow on available iPhone and iPad
   simulators, then builds an unsigned device app. Artifacts include `.xcresult`
   bundles and `TipStroke-simulator.zip`. The unsigned device app cannot be
   installed on a normal iPhone; the simulator ZIP is for a Mac simulator.
2. **ios-release** is started manually and produces a signed App Store IPA after
   the same simulator checks, then uploads the build to App Store Connect for TestFlight.

In Codemagic, open TipStroke and select **Start new build**. Choose the branch
containing the `codemagic.yaml` you want to run, such as `unstable`, and select
**iOS — iPhone and iPad checks** (`ios-simulator`). The YAML supplies Xcode and Flutter. This workflow needs no signing identities or environment variables in
Codemagic. After a successful build, download `TipStroke-simulator.zip` from
the build's artifacts.

GitHub Actions runs the requested iPhone and iPad UI suites on separate runners so each family can finish or be retried independently. Locally, `./tipstroke ios-test` runs the embedded app on both device families.

The iPhone test turns on **Lock screen rotation** before checking that the canvas and controls stay fixed. It then returns to the gallery and checks that system rotation resumes. If XCTest fails, the simulator script allows up to 45 seconds for extra authentication logs before exiting with a failure.

The simulator tests allow up to 90 seconds for Files to expose its Save button and for a vault reset request to expose Cancel reset after notification permission. Both checks require the controls to become usable. The vault test includes the system UI hierarchy on timeout.

If **Test on iPhone and iPad** fails, check **Simulator test summary** at the
end of the step for each device's result. Both device families run even if the
first fails. Use the failing device's output or its `.xcresult` bundle to find
the first test, build, or simulator error.

For the signed workflow:

1. Register the explicit App ID `de.khonager.tipstroke` in Apple Developer and
   select it when creating the TipStroke app record in App Store Connect.
2. In Codemagic → Team settings → Team integrations → Developer Portal → Manage keys,
   find the existing App Store Connect integration for your Apple team. Set
   `ios-release.integrations.app_store_connect` in `codemagic.yaml` to its exact
   name. If you are connecting the team for the first time, add a team API key
   with upload access using its issuer ID, key ID and private `.p8` file.
3. In Codemagic → Team settings → codemagic.yaml settings → Code signing identities,
   reuse a valid Apple Distribution certificate with its private key. Fetch or upload
   an App Store Connect provisioning profile for `de.khonager.tipstroke` that
   includes this certificate.
4. Start **iOS — signed App Store IPA** on the branch with this configuration.
   Codemagic uploads the signed IPA. After Apple processes it, open TipStroke →
   TestFlight in App Store Connect, answer any export compliance prompt, and add
   the build and testers to an internal testing group.

For direct registered-device distribution, change the release workflow's
`distribution_type` to `ad_hoc` and provide the matching profile containing those
devices. This is a signing choice, not an application-code change.

Codemagic and GitHub Actions pin Xcode 27.0. Xcode 27 supplies the iOS 27 SDK
required for App Store Connect uploads starting April 2027. TipStroke targets
iOS 16 and later.
The configuration follows Codemagic's [native iOS build guide](https://docs.codemagic.io/yaml-quick-start/building-a-native-ios-app/)
and [signing instructions](https://docs.codemagic.io/yaml-code-signing/signing-ios/).
No Codemagic build or Apple submission is performed merely by adding these files.

## Local macOS development

Install Flutter 3.50.1, CocoaPods and Xcode 27.0. The root Flutter project uses the **Runner** scheme and builds the TipStroke app.

```sh
./tipstroke ios       # build for the simulator
./tipstroke ios-test  # run the iPhone and iPad simulator suites
```

To debug from Xcode, run `tools/prepare-ios-flutter-host.sh`, open `ios/Runner.xcworkspace` and choose a simulator or physical device. A physical installation needs a development team under Signing & Capabilities. The checked-in Xcode project supplies the target settings for the Flutter workspace.

The checked-in project is generated deterministically using
`python3 tools/generate-ios-project.py`. Regenerate it after adding Swift files
or changing target settings. Commit the project and shared scheme together.
The build phase uses macOS `sips` to prepare the required 1024 px iOS icon from
TipStroke's existing Android launcher asset; generated icon pixels are ignored.

Linux can edit and regenerate the project but cannot build UIKit or run iOS
simulators. Swift syntax parsing on Linux is not an Apple SDK type check. A green
Codemagic run plus the physical-device checklist in `TESTING.md` is required before
calling this port device-validated or ready for distribution.
