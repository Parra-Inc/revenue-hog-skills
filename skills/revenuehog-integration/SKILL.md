---
name: revenuehog-integration
description: 'Wire the RevenueHog client integration into an iOS, React Native or Android app: identify + attribute + server-driven paywall products + signpost events + churn survey + in-app feedback against the live /api/sdk/v1 endpoints, so purchases link to your own user IDs, the products a paywall offers come from RevenueHog and not from the code, and onboarding steps feed the funnel. Always looks for hardcoded product IDs and moves them to the paywall API. Also covers the privacy manifest, App Store privacy answers and privacy policy the SDK requires. Keyless: no API key exists; installs verify themselves with App Attest on iOS and Play Integrity on Android. Use when the user says "/revenuehog-integration", "add RevenueHog to this app", "integrate RevenueHog", "wire up RevenueHog attribution", "link purchases to my users", "instrument onboarding steps", "add a churn survey", "add in-app feedback", "make my paywall products server-driven", or has just created an app and wants revenue attribution set up.'
user_invocable: true
model: opus
---

# Wire the RevenueHog integration into an app

RevenueHog needs no SDK for revenue, MRR, churn, the live feed, customers or
alerts. Those all run server-side from the App Store Connect key, and a new app
is discovered automatically within hours of appearing in App Store Connect.

The SDK adds what the server cannot know:

- **which of the developer's own users a purchase belongs to.** Without it,
  customers are anonymous handles derived from Apple's
  `originalTransactionId` (`customer_8f3c2a`). With it, they carry the real
  user ID (or a per-install anonymous ID), device, locale and whatever
  attributes you attach.
- **every user, not only payers:** one open ping per device per UTC day.
- **which products the paywall offers.** The app asks RevenueHog for the list,
  so the offer and its order can change, or be A/B tested, without an app
  update. Part of every integration of an app that has a paywall.
- optional extras the app opts into: funnel events, a churn survey, in-app
  feedback, messages between people and the team, and Apple Ads attribution.

The SDK is the source of truth for its own API. Before writing code, read the
README for the platform you are integrating (`swift/README.md`,
`react-native/README.md`, `kotlin/README.md`) and `docs/api-contract.md` in
`Parra-Inc/revenue-hog-sdks` (a local checkout often exists at
`~/code/parra/revenue-hog-sdks`; otherwise read them on GitHub). The README
describes `main`; anything under "Unreleased" in `CHANGELOG.md` is not in the
latest tag. If this skill and the README disagree, the README wins.

## There is no API key

Do not ask the user for a key; none exists. Auth works two ways:

- **Attested (all three SDKs; React Native and Android from 0.7.0):** the SDK
  enrolls each install once, with App Attest on iOS and Play Integrity on
  Android. RevenueHog matches the result against the store data it already
  has and issues the device a private `dt_` token. There is no key to copy.
  What it needs:
  - iOS: a physical device and the App Attest entitlement (development builds
    enroll too).
  - Android: the build Google Play distributes, on a genuine device, and the
    app connected to RevenueHog as a Google Play app. Debug and sideloaded
    builds never enroll.
  - React Native: the SDK's native module in the binary, so not Expo Go, and
    a new native build after installing it.

  If the server does not know the app yet (`/attest` answers `404`), the SDK
  waits 24 hours before trying again, so a brand-new app can read unverified
  for a day.
- **Unattested (everything else):** requests with no Authorization header are
  accepted when the `bundleId` maps to exactly one connected RevenueHog app,
  and the data is labeled **unverified** in the dashboard. This is the mode
  for simulators, emulators, Expo Go, installs that could not enroll, and raw
  HTTP calls. On iOS, including the StoreKit 2 signed transaction (`jws`) in
  an attribute call upgrades that purchase link to verified even without
  attestation.

## Before writing code

1. **Find the bundle id** in the project (`PRODUCT_BUNDLE_IDENTIFIER` or
   an `APP_BUNDLE_ID`-style setting it points at, `app.json` →
   `expo.ios.bundleIdentifier`, or `applicationId` in Gradle). Every call
   carries it; it is how RevenueHog scopes writes. The app must already exist
   in App Store Connect under the org's connected key, otherwise the server
   drops the writes. A debug bundle id such as `com.example.app.debug`
   resolves to its nearest connected parent.
2. **Find the purchase completion path.** StoreKit 2's `Transaction.updates`,
   `react-native-iap`'s `purchaseUpdatedListener`, Play Billing's
   `PurchasesUpdatedListener`, or whatever wrapper the app already uses. Do not
   introduce a purchase library; attach to the one that is there.
3. **Find the product IDs in the code**, and every paywall that shows them.
   Search for the IDs themselves and for the calls that load them
   (`Product.products(for:)`, `getSubscriptions`, `fetchProducts`,
   `queryProductDetailsAsync`). Note the order each paywall **draws** them in,
   which is often not the order of the constant. These lists move to
   RevenueHog, see "The paywall asks RevenueHog for its products". An app
   without purchases has nothing to do here: say so and go on.
4. **Find where the app creates launch-time objects** (an `AppDelegate`, the
   `App` init, a dependencies container) and follow that convention for
   `configure`.
5. **Read the project's own rules** (CLAUDE.md, AGENTS.md, contribution docs).
   Some projects forbid third-party SDKs or have privacy or release-note
   rules; surface a conflict to the user before adding the package.
6. **Ask which extras the user wants**, if they did not say. The core
   (configure, the App Attest entitlement, attribution and the paywall's
   products) is always right. Events, the churn survey, feedback and Apple Ads
   attribution each change what the app collects and what its privacy answers
   must say.

## Installing the SDKs

The Swift package installs from the public `Parra-Inc/revenue-hog-sdks`
GitHub repo and the React Native package from npm. The Android artifact is
not on Maven Central yet, so it is built from the repo. All three share one
version number. Find the newest release first:

```sh
git ls-remote --tags --refs --sort=-v:refname https://github.com/Parra-Inc/revenue-hog-sdks | head -1
```

Keep the `--sort`: without it the tags come sorted as text, with 0.9.0 after
0.13.0. Do not go by GitHub's "Latest" release either, it can be behind the
tags.

**Already installed?** Raise the version the project declares, not only the
lockfile, then read `CHANGELOG.md` from the old version to the new one. With
npm, `^0.9.0` never reaches 0.10.0, so install `@latest`.

**Swift (SPM).** The repo root is the package (`Package.swift` lives at the
top level and points into `swift/`). Pin the latest release tag, not
`main`, so an app build never changes under it.

- Xcode: File → Add Package Dependencies →
  `https://github.com/Parra-Inc/revenue-hog-sdks`, product `RevenueHog`,
  "Up to Next Major Version" from the latest tag. In a `Package.swift`:

  ```swift
  .package(url: "https://github.com/Parra-Inc/revenue-hog-sdks", from: "<latest tag>")
  // target dependency: .product(name: "RevenueHog", package: "revenue-hog-sdks")
  ```

- Editing `project.pbxproj` by hand (the usual case for an agent): four
  additions, following whatever ID pattern the project's existing packages
  use: an `XCRemoteSwiftPackageReference` with
  `requirement = { kind = upToNextMajorVersion; minimumVersion = <tag>; }`,
  an `XCSwiftPackageProductDependency` for the `RevenueHog` product, that
  product appended to the APP target's `packageProductDependencies` (and a
  `PBXBuildFile` in its Frameworks phase), and the package reference
  appended to the project's `packageReferences`.
- Xcode 27's text project format (`<App>.xcodeproj/project.xcproj`, a
  JSON-like file instead of `project.pbxproj`): add an entry to the
  top-level `packages` list and a `package-product-members` entry on the
  app target:

  ```
  { "kind": "remote",
    "repository": "https://github.com/Parra-Inc/revenue-hog-sdks",
    "version": { "up-to-next-major-version": "<tag>" } }

  { "package": "revenue-hog-sdks", "product-name": "RevenueHog",
    "build-phase": { "build-phase": "frameworks" } }
  ```

  Copy the exact shape of a package the file already has, if any.
- Only the app target links the SDK, never extensions, widgets, or watch
  targets. Commit the updated `Package.resolved`.
- Local alternative when a checkout exists: add it as a local package
  (`.package(path: "../revenue-hog-sdks")`), same product name. Use it only
  for SDK development, never in a build that ships.

**React Native.** Install from npm:

```sh
npm install @revenuehog/react-native@latest
```

It needs React Native 0.74 or later, and from 0.7.0 it contains native code:

- Expo: `npx expo prebuild`, then a new development or EAS build. No config
  plugin is needed. Set `ios.entitlements` in `app.json` to
  `{ "com.apple.developer.devicecheck.appattest-environment": "production" }`.
- Bare: `cd ios && pod install`, add the App Attest capability to the app
  target, and rebuild both apps.
- Android needs `minSdkVersion` 23.
- Production needs `@react-native-async-storage/async-storage` or a storage
  adapter of the app's own. Without one every launch is a new user.

To use changes that are on `main` but not released yet, build a local
checkout instead (`dist/` is not committed) and install it with
`npm install file:../revenue-hog-sdks/react-native`.

Import as `@revenuehog/react-native`. It still runs in Expo Go, unverified and
without some of the automatic events.

**Android (Gradle).** Publish the newest tag to the local Maven repo from a
clean clone, then depend on it. An existing checkout can have unreleased code
under the same version number. The build needs the Android SDK
(`ANDROID_HOME`) and Java 11 or later:

```sh
dir=$(mktemp -d)
git clone --depth 1 --branch <latest tag> https://github.com/Parra-Inc/revenue-hog-sdks "$dir"
(cd "$dir/kotlin" && ./gradlew :revenuehog-android:publishToMavenLocal)
```

```kotlin
// settings.gradle.kts / repositories: add mavenLocal()
implementation("com.revenuehog:revenuehog-android:<latest tag>")
```

If cloning is unwanted, fall back to the raw HTTP
path below: it is the same wire contract.

## Integrating the Swift package (attested path)

Once the package is added:

1. **Configure at launch.** `RevenueHog.configure()`
   where the app builds its launch-time objects. No arguments are needed.
   For an app with no accounts, this line plus the entitlement IS the core
   integration: the SDK handles the anonymous id, enrollment, automatic
   StoreKit 2 attribution with the signed-transaction JWS (from
   `Transaction.updates`, and from what the person owns at launch and, from
   0.14.0 on, whenever the app becomes active), the daily open ping, and
   offline queueing. The purchase code needs no changes beyond step 5.

   ```swift
   var options = Options()
   #if DEBUG
   options.logLevel = .info
   #endif
   RevenueHog.configure(options: options)
   ```

   **Tests need no guard from 0.10.0.** The SDK turns itself off in hosted
   unit tests, UI tests (XCUITest and tools built on it), Detox and Xcode
   previews: `configure()` prints `[revenuehog] Off for this launch: ...`
   and sends nothing, every call is a no-op, and `paywall` returns the
   fallback list. Do not add an `XCTestConfigurationFilePath` check or a
   launch-argument guard around `configure()`; remove one if the project
   has it only for RevenueHog. Two cases still need a line:
   - UI tests run against a **release** build on a device: the UI
     automation check is compiled into debug and simulator builds only, so
     set `app.launchEnvironment["REVENUEHOG_DISABLED"] = "1"` in the test.
   - A test that should exercise the integration: `Options(enableInTests:
     true)`, or `app.launchEnvironment["REVENUEHOG_ENABLE_IN_TESTS"] = "1"`
     for one UI test.

   On an SDK older than 0.10.0 there is no test detection: upgrade, or
   skip `configure()` when
   `ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil`.

   Decide the `Options` with the user rather than leaving defaults
   unexamined:
   - `enableAdServicesAttribution` (default `true`) sends the Apple Ads
     AdServices token once per install. No ATT prompt is needed, but it is
     attribution data the privacy answers must cover. Turn it off if the
     user does not want install attribution.
   - `enableChurnSurveyAutoTrigger` (default `true`) shows the churn survey
     on the first launch after auto-renew turns off. It shows nothing until
     a survey is configured in the dashboard, and the dashboard can also
     turn the automatic trigger off.
   - `enableAutoAttribution` (default `true`): leave it on unless the app
     reports purchases itself with `attributePurchase`.
   - `enableAutomaticEvents` (default `true`, from 0.11.0) records sessions,
     rating prompts, permission answers, cancelled and failed purchases,
     shares and screenshots by itself, and from 0.12.0 opens from
     notifications and links, sign-ins, widgets, ways out of the app and
     reinstalls (see "Automatic events" below). Set it
     to `false` in an app made for children. An app that asks for consent to
     analytics leaves it alone and calls
     `RevenueHog.setAutomaticEventsEnabled(hasAgreed)` before `configure()`
     at every launch, and again when the answer changes.
   - `logLevel`: `.info` or `.debug` in DEBUG helps the first run; the
     default `.warn` is right for release.

   **Somebody who must not be tracked** (a child under 13, or a person who
   said no): from 0.15.0 on, call `RevenueHog.startWithoutTracking()` in
   place of `configure()`, at every launch. Kotlin:
   `RevenueHog.startWithoutTracking(context)`. The SDK then makes no user and
   no install ID and records nothing. Once per install it sends the bundle ID
   and the platform, so that the app's SDK page can count installs that are
   not tracked; the request carries no ID and no reason. Called while the SDK
   runs, it stops, drops what it had not sent and erases its IDs from the
   device. What the server knows from before stays. Every other call does
   nothing from then on, except that on iOS `purchase` and `restorePurchases`
   still buy and restore. `configure()` starts tracking again, with a new
   install ID. When the answer is not known yet at launch, call neither until
   it is, and never send the age or the reason in an event or an attribute.
   Before 0.15.0, don't call `configure()` at all for such a person.

   Wire `identify(userId:)` at login and `reset()` at logout only when the
   app has accounts (see the anonymous-then-login pattern below). Then check
   whether people have an ID in this app before they sign in: an anonymous
   account of Firebase or Supabase, a guest record of the app's backend, the
   ID of a purchase library. If so, from 0.13.0 on:
   - Say that the ID is a guest's: `identify(userId: guestId, isGuest: true)`,
     Kotlin `identify(guestId, isGuest = true)`, React Native
     `identify(guestId, { isGuest: true })`. The guest and the account after it
     then stay one user.
   - Firebase's anonymous accounts are recognized without it, except in a React
     Native app with the JavaScript SDK (`firebase/auth`). Pass
     `isGuest: user.isAnonymous` there.
   - If the account keeps the guest's ID (Supabase, a linked Firebase account),
     call `identify` again after the sign-in, without `isGuest`.
   - Never call `reset()` when a guest signs in, only when somebody signs out.

   Before 0.13.0, never call `identify` with a guest's ID: the guest and the
   account after it would be two users.

   When the product has several apps, such as one for iOS and one for Android,
   they are one project in RevenueHog. Call `identify` with the same ID in all of
   them: somebody who uses two of them is then one user.

   With **Identity verification** on (the app's page in RevenueHog, under
   **Settings, SDK data**), pass what the app's own server signed the ID with,
   from 0.13.0 on: `identify(userId: id, userHash: hash)`, Kotlin
   `identify(id, hash)`, React Native `identify(id, { userHash: hash })`. An
   Android app reports no user without it, and neither does a simulator. The
   hash comes from the server at login: never compute it in the app, because the
   secret must not be in there. All apps of a project use the same secret, so
   the server signs for each of them the same way, and each app has its own
   switch. When it is off, leave it off until the users have a version of the
   app that passes the hash.
2. **Add the App Attest entitlement.** Set
   `com.apple.developer.devicecheck.appattest-environment` to `production` in
   the app target's entitlements. Three cases:
   - `CODE_SIGN_ENTITLEMENTS` already points at a file: add the key there.
   - No entitlements file: create `<AppName>.entitlements`, set
     `CODE_SIGN_ENTITLEMENTS` on every configuration of the app target.
   - Multiple app targets (flavors): repeat per target that links the SDK.
   Dev-signed builds attest against Apple's sandbox regardless of the value,
   so `production` is always correct. Do NOT add it to extensions or watch
   targets. The SDK checks its own binary at `configure()` on a device: a
   DEBUG build stops on an assertion when the entitlement is missing, and a
   release build silently runs unverified, which is what the guard below
   prevents.
3. **Add the guard build phase** (to app targets that link the SDK only), so
   deleting the entitlement later becomes a build error instead of silently
   unverified data:

   ```sh
   if ! grep -q "com.apple.developer.devicecheck.appattest-environment" "${SRCROOT}/${CODE_SIGN_ENTITLEMENTS:-/dev/null}"; then
     echo "error: RevenueHog: App Attest entitlement missing. Add the App Attest capability to the app target."
     exit 1
   fi
   ```

   Two details that bite: when the project has
   `ENABLE_USER_SCRIPT_SANDBOXING = YES` (the modern default), the sandbox
   blocks the `grep` from reading the entitlements file and the guard trips
   on a perfectly good project, so declare the file as a script input. And
   make the phase run on every build instead of being skipped as up to date.
   In `project.pbxproj`:

   ```
   inputPaths = ( "$(SRCROOT)/$(CODE_SIGN_ENTITLEMENTS)" );
   alwaysOutOfDate = 1;
   ```

   In the Xcode 27 text format, a phase in the target's `build-phases`:

   ```
   { "kind": "script", "name": "RevenueHog App Attest guard",
     "input-paths": [ "$(SRCROOT)/$(CODE_SIGN_ENTITLEMENTS)" ],
     "run-on-every-build": true, "shell": "/bin/sh",
     "script": "<the script above>" }
   ```

4. **Keep the SDK behind one app-side type** whenever the app uses more
   than `configure`: a small `Analytics` (or similar) wrapper that owns
   the event names as an enum and is the only file that imports
   `RevenueHog`. The
   32-name budget is then visible in one place, tests can check the names,
   and a later SDK change touches one file.
5. **Let every purchase find its Apple Ads install.** From 0.14.0 on the SDK
   reports the install with each purchase, so an app that needs
   `appAccountToken` for its own ID keeps it and loses nothing. There is
   nothing to add. Only an app that stays on an older version passes the
   install ID as `appAccountToken` on every StoreKit purchase, so App Store
   server notifications carry it:

   ```swift
   var options: Set<Product.PurchaseOption> = []
   if let token = await RevenueHog.appAccountToken {
       options.insert(.appAccountToken(token))
   }
   let result = try await product.purchase(options: options)
   ```

   If the app already sends its own `appAccountToken` (an account UUID),
   keep it and update the SDK: never overwrite an existing server-side
   contract. If an app on an older version sends a locally minted install
   UUID only, prefer RevenueHog's and keep the old one as the fallback when
   the SDK is off (tests, before configure). Purchases made through
   SwiftUI's `PurchaseAction` take the same options set. An app that passes
   the install ID already leaves it in: the purchase is linked at once then,
   before the app has reported anything.

   Look for consumables. StoreKit forgets one as soon as it is finished, so
   the SDK never sees a consumable that the app buys with
   `product.purchase()` and finishes at once. Buy it with
   `RevenueHog.purchase`, which reports it from 0.14.0 on, or call
   `RevenueHog.attributePurchase` with the original transaction ID, the
   product ID and the `jwsRepresentation` before `finish()`.

   From 0.11.0, buy with `RevenueHog.purchase(product, options: options)`
   and restore with `RevenueHog.restorePurchases()` instead of
   `product.purchase(options:)` and `AppStore.sync()`. They return and
   throw the same and buy even when the SDK is off, and they are the only
   way to see that a StoreKit 2 purchase was started, cancelled or failed.
   For `purchase(confirmIn:)` pass it as a closure:
   `RevenueHog.purchase(product) { try await product.purchase(confirmIn: scene) }`.
   Do not add `onInAppPurchaseCompletion` to a `SubscriptionStoreView` only
   to report a cancelled purchase: StoreKit then stops sending the purchase
   through `Transaction.updates`.
6. **Build once, with the right flags.** Do not use a bare `xcodebuild`:

   ```sh
   xcodebuild -project <App>.xcodeproj -scheme <App> \
     -destination "generic/platform=iOS" \
     -scmProvider system -allowProvisioningUpdates build
   ```

   `-scmProvider system` resolves packages with the system's git
   credentials instead of Xcode's own accounts, which matters as soon as
   any package in the graph is private. `-allowProvisioningUpdates` lets
   automatic signing register the App Attest capability on the App ID
   during this build. If the build still fails with a provisioning error
   under manual signing, tell the user exactly what is needed: enable App
   Attest on the App ID and regenerate profiles, and offer to do it via the
   App Store Connect API (`bundleIds` capability endpoints) with the org's
   existing key (the `asc` CLI can do this). Then run the project's unit
   tests: the SDK stays off in them (step 1).
7. **Update the privacy declarations** (next section). An SDK that collects
   data without matching privacy answers is an App Review rejection risk.
8. **Commit the integration** once the build is green, unless the project's
   own instructions or the user say otherwise: an uncommitted entitlement +
   project edit is easy to lose to a stray `git checkout`. One commit,
   conventional message, e.g.
   `feat: add RevenueHog attribution (App Attest, no API key)`. Add a
   changelog line if the project keeps one and the change is user-facing
   (feedback, a survey, a policy change).

## Privacy: manifest, App Store answers, policy

**The manifest depends on the SDK.**

- **Swift 0.5.4 and later** ships its own `PrivacyInfo.xcprivacy`, declaring
  every data type in the table below plus its `UserDefaults` use. Xcode
  merges it into the app's privacy report, so do not copy the SDK's entries
  into the app's manifest.
- **Swift before 0.5.4** ships none. Upgrade to 0.5.4 or later. If the app
  must stay on an older tag, add the table's entries for what it wires, and a
  `NSPrivacyAccessedAPICategoryUserDefaults` entry with reason `CA92.1`, to
  the app's own manifest.
- **React Native 0.12.0 and later** ships one with the same entries. Do not
  copy them into the app's manifest.
- **React Native before 0.12.0** ships none. The app's own
  `PrivacyInfo.xcprivacy` declares what it wires (`ios.privacyManifests` with
  Expo). Required-reason APIs come from the storage library the app passes in,
  not from the SDK.

**The App Store Connect "App Privacy" answers are always the app's job**,
whatever the manifest says. Derive them from what was actually wired, and
keep the answers and the in-app or hosted privacy policy saying the same
thing. The SDK's manifest lists everything it can collect; the answers
cover only the features the app uses. All of these are **not used for
tracking**; RevenueHog ties them to an install or user ID, so the
conservative answer is **linked**:

| What the app wires | Data type | Usual purpose |
|---|---|---|
| `configure` (always: attribution of every purchase) | Purchase History (`NSPrivacyCollectedDataTypePurchaseHistory`) | Analytics |
| `configure` (always: the per-install and anonymous IDs) | Device ID (`NSPrivacyCollectedDataTypeDeviceID`) | Analytics |
| `identify(userId:)` with the app's own account ID | User ID (`NSPrivacyCollectedDataTypeUserID`) | Analytics |
| `track` events, `setAttributes` with in-app choices, automatic events (on by default from 0.11.0) | Product Interaction (`NSPrivacyCollectedDataTypeProductInteraction`) | Analytics |
| The automatic group `stability` (off by default, from 0.12.0) | Crash Data (`NSPrivacyCollectedDataTypeCrashData`) | Analytics |
| The automatic group `launchTime` (off by default, from 0.12.0) | Performance Data (`NSPrivacyCollectedDataTypePerformanceData`) | Analytics |
| `sendFeedback`, Messages | Customer Support (`NSPrivacyCollectedDataTypeCustomerSupport`) | App Functionality |
| Churn survey (answers and "Other" text) | Other User Content (`NSPrivacyCollectedDataTypeOtherUserContent`) | Analytics |
| Apple Ads attribution on (the Swift default) | Advertising Data (`NSPrivacyCollectedDataTypeAdvertisingData`) | Analytics |
| `configure` on SDK 0.8.0 and later (device and app context on the daily open) | Other Data Types (`NSPrivacyCollectedDataTypeOtherDataTypes`) | Analytics |

Device context the SDKs send on their own (OS version, device model,
locale, app version and build, and from 0.8.0 device class, app language,
store country, time zone, notification permission, install source and the
SDK and framework versions) is not an identifier and is not location data:
store country and time zone are account and device settings. From 0.8.0 the
Swift manifest declares it as Other Data Types, linked, for analytics, so
answer Other Data the same way in App Store Connect, and a privacy policy
that lists what is collected should mention device and app information.

Anything the app passes in `setAttributes` or event properties is the app's
own data: answer for whatever it is (an email in an attribute is Email
Address, for example).

Also:

- `NSPrivacyTracking` stays `false` and no ATT prompt is needed: the SDKs
  read no IDFA or advertising ID, do no fingerprinting, and the AdServices
  token is first-party.
- The App Store Connect answers are set in App Store Connect → App Privacy
  (or through the user's own tooling). They are account settings: confirm
  with the user before publishing them. They must be accurate when the
  first version that ships the SDK goes to review, so publish them before
  or with that submission.
- The privacy policy should name RevenueHog as the service that receives
  purchase records and, when wired, events, feedback and messages. If the app calls
  `startWithoutTracking()`, it should also say that such an install is
  counted once, without an ID.
- A feedback form without the Messages screen has no reply channel. It should ask for
  no contact details and tell people to leave personal details out of the message.

## The paywall asks RevenueHog for its products

Do this for every app that sells something, without being asked. Product IDs
that only live in the code need an app update for every change of the offer and
can't be tested. Leave it out only when the user says so, or when RevenueCat,
Superwall or Adapty already decides what the paywall offers: then say that one
of them has to own each entitlement, and let the user choose.

1. **See what is there.** With the RevenueHog MCP connected, call `rh_paywall`
   with the bundle ID. It answers with the app's entitlements, their products in
   order, and the catalog its store knows. An entitlement that exists is the one
   to ask for: never make a second one for the same offer.
2. **Save the list the app shows today** when there is none:
   `rh_paywall_upsert` with a short lowercase `entitlement`, such as `pro`, and
   the products in the order the paywall draws them. That changes nothing for
   anyone. The name can't be changed later, so use the one the code already has
   for this tier. A list that exists already is live: show both to the user and
   ask before you replace it (`confirm: true`). iOS and Android are two apps in
   RevenueHog, each with its own list.
   Without the MCP, use [[revenuehog-experiments]] (`scripts/rh.sh`), or give
   the user the list to enter on the app's **Paywall** tab at
   app.revenuehog.dev. Wire the code in any case: until the list exists, the
   app shows its fallback.
3. **Ask for it where the paywall opens**, with the old IDs as the fallback:

   ```swift
   let paywall = await RevenueHog.paywall(
       for: "pro",
       fallback: ["app_pro_annual", "app_pro_monthly"]   // the IDs from the code
   )
   let products = try await paywall.products()           // loaded, in the right order
   // once they are on screen:
   RevenueHog.paywallShown(paywall, rendered: products.map(\.id))
   ```

   React Native: `await RevenueHog.paywall('pro', [...])`. Kotlin:
   `RevenueHog.paywall("pro", listOf(...)) { paywall -> ... }`.

An app with one simple paywall is done with this. For several paywalls, plans
with a design of their own, or an app that is live, follow
[[revenuehog-paywall]]: it has the search, the rules and the checks.

## Optional Swift SDK features

Wire these when the user wants them. Every call below is fire-and-forget or
returns a result, never throws, and does nothing before `configure`.

**Automatic events (0.11.0 and later).** Nothing to wire for sessions,
rating prompts, permission answers, shares and screenshots on iPhone and
iPad. Do not `track` any of these yourself, and do not guess a rating from
how long the prompt was open: nobody can see it. What the SDK cannot see
takes one line:

- StoreKit 2 purchases and restores: `RevenueHog.purchase` and
  `RevenueHog.restorePurchases()`, see step 5. When another SDK makes the
  purchase: `purchaseStarted("<product id>")` before it, then
  `purchaseCancelled()` or `purchaseFailed(error:)`.
- Apple's own sheet for subscriptions: `RevenueHog.manageSubscriptionOpened()`
  before `.manageSubscriptionsSheet`. Links to the page need no line.

From 0.12.0 on it also records opens from notifications and links, sign-ins,
widgets, ways out of the app and reinstalls. Check these while you wire it:

- `configure()` runs while the app launches (the `init` of the `App`, or
  `didFinishLaunchingWithOptions`). Later, it misses the notification or link
  that started the app.
- An app without scenes, or with a notification delegate that only passes its
  calls on to another object, reports what opened it:
  `RevenueHog.openedFromLink(url)` and `RevenueHog.notificationOpened(response)`.
- `ownPages: ["example.com/terms", "help.example.com"]` in the options tells
  the app's own web pages apart when it opens them. Look for its terms,
  privacy, help and pricing links. No other address is ever sent.
- When `rh_link_domains_list` names a domain for this app, its short links open
  the app on iOS only with `applinks:<domain>` in the Associated Domains
  entitlement. From 0.13.0 on the SDK reports those taps by itself.
- A sign-in in a web view or another app needs
  `RevenueHog.signInFinished(.google, .finished)`. Apple's sheet, passkeys and
  the system's web sheet need no line. With a sign-in service like Auth0, add
  it all the same: the SDK only sees the service, and the line names the
  provider without counting twice.
- `screens`, `launchTime`, `stability` and `copies` are off. Offer them, do
  not switch them on by yourself: `stability` and `launchTime` change the
  app's privacy answers and manifest (see the table above). Switch on with
  `automaticEvents: AutomaticEvent.standard.union([.screens])`. SwiftUI needs
  `.hogScreen("<name>")` on each screen, with fixed names and never an ID or
  a title somebody typed.

React Native: `RevenueHog.purchaseStarted('<product id>')` right before the
purchase call, `restoreFinished(ok)` after a restore, and
`reviewPromptRequested()` before asking for a rating (it does nothing on
iOS, so it can stay in shared code). Cancelled and failed purchases come
from `react-native-iap` or `expo-iap` by themselves. Permissions, the rating
prompt, shares and screenshots need a native build after the update.
Android: the same three calls, with `billingListener` for cancelled and
failed purchases.

From 0.12.0 on, two more moments need a line there: `signInFinished('google',
'finished')` when a sign-in on Android ends, and `notificationOpened` when a
notification opens the app that the SDK cannot see: one the app built itself
on Android, or one from a library other than `expo-notifications` in React
Native (`notificationOpened({ remote: true })`). An Android activity that does
not extend one of AndroidX's needs two lines in `onNewIntent`:
`openedFromLink(intent.data)`, and `notificationOpened(remote = true)` when the
intent has the extra `google.message_id`, which marks a push from Firebase.

In React Native, `MainActivity` on Android has to keep a link or push that
opens the app again after the system ended it in the background. It arrives
before JavaScript runs, so the SDK misses it, and the app itself opens on its
first screen instead of the link's:

```kotlin
private var wasOnScreen = false

override fun onNewIntent(intent: Intent) {
  super.onNewIntent(intent)
  if (!wasOnScreen) setIntent(intent)
}

override fun onResume() {
  super.onResume()
  wasOnScreen = true
}
```

Keep the check: without it `Linking.getInitialURL()` changes its answer with
every later link. With an `android` folder that Expo generates, use a config
plugin (`withMainActivity`). Test it with a release build and `adb shell am
kill <package>` while the app is in the background.

The app's **Automatic events** page in the dashboard has a switch for each group,
which counts for all apps of its project, and the MCP tool `rh_automatic_events`
reads the numbers.

**Funnel events (`track`).**

```swift
RevenueHog.track("paywall_shown", properties: ["source": "settings"])
```

Names are lowercase snake_case starting with a letter, at most 48
characters, no `rh_` prefix, at most **32 distinct names per app** (further
names are dropped server-side). Properties are flat (`String`, `Int`,
`Double`, `Bool` literals) and at most 2 KB of JSON. Keep names in an
enum, and add a unit test that checks every name against those rules and
the count against 32. Good revenue milestones: `paywall_shown` (with a
`source` or `context`), `feature_gate_hit`, `purchase_completed`,
`purchase_pending`, `onboarding_completed` (with how it ended). On an SDK
older than 0.11.0 also `purchase_started`, `purchase_cancelled`,
`purchase_failed` and `restore` (with a `result`): later versions record
those as automatic events, without using up names. Track purchase outcomes
where the store call returns, not in the UI, so every entry point is
covered. This is not general analytics: no screen views (the automatic group
`screens` counts those), no per-tap events.

**Onboarding funnel (`onboarding_step`, reserved).** Properties `step`
(snake_case), `index` (integer 0 to 99) and optional `value` (at most 48
characters).

- Fire one event when a step is shown.
- Give each step a **fixed** `index`, not its position in an array, so the
  funnel stays comparable across builds when steps are added or
  reordered. A new step gets a new number. Test that indexes are unique.
- When a step captures a choice, send the final pick as `value` (a short
  label, never PII or free text), and re-send the event when the user
  leaves the step with a different pick than the one last sent.
- On the step that ends onboarding (an offer or paywall step), send how it
  ended as `value` (`purchased`, `cancelled`, `free`, `restored`).
- Fire `onboarding_completed` once, when onboarding actually finishes for
  the first time, not on a replay.

**Profile attributes (`setAttributes`).** A flat `[String: String]` map
merged into the user's profile. Good candidates are durable app choices
(selected plan tier, a primary content category, the app's UI language).
Send only when the values change: persist the last map sent and compare,
since every call is a request. No PII.

**Churn survey (`presentChurnSurvey`).** Configure the survey first in the
dashboard (Retention → Churn survey): without it the SDK gets
`show: false, reason: not_configured` and shows nothing. All apps of a project
share one survey, so check whether another app has set it up already. Then, for
the app's own "Manage subscription" button, await the survey before opening
Apple's sheet:

```swift
Button("Manage subscription") {
    guard !isOpeningManage else { return }   // the survey is async: block double taps
    isOpeningManage = true
    Task {
        _ = await RevenueHog.presentChurnSurvey(productId: currentProductID)
        isOpeningManage = false
        showsManageSubscriptions = true     // .manageSubscriptionsSheet(isPresented:)
    }
}
```

The SDK caps it at once per 90 days per device and applies the dashboard's
sample rate, so calling it on every tap is fine. It presents a UIKit sheet
from the key window, so call it while the app is foreground. Labels ship
localized in the package; the title and options come localized from the
dashboard.

**In-app feedback (`sendFeedback`).**

```swift
let result = await RevenueHog.sendFeedback(kind: .bug, message: text)
switch result {
case .sent, .queued: showThanks()        // queued delivers later: success to the user
case .rejected: showRetryError()
}
```

Kinds are `.bug`, `.idea`, `.question`, `.praise`; `message` is required
and at most 5,000 characters (cap the text field), `rating` is 1 to 5.
The SDK adds OS version, device model, locale and app version to
`metadata`; say so on the form. Put the form somewhere permanent (Settings),
not behind a purchase. Read feedback in the dashboard or with the
RevenueHog MCP's `rh_feedback`.

**Messages (`presentMessages`, 0.16.0 and later).** A ready-made screen where
people write to the team and read the answers. When the user wants feedback and
the app has no form yet, offer this first: it needs one line, and people get an
answer.

```swift
Button("Help") { RevenueHog.presentMessages() }   // iOS and macOS
    .revenueHogUnreadBadge()
```

```kotlin
helpButton.setOnClickListener { RevenueHog.presentMessages(this) }
helpButton.revenueHogUnreadBadge()
```

```tsx
<MessagesHost />   // once, near the root of the app
<Button title="Help" onPress={() => RevenueHog.presentMessages()} />
```

`MessagesView` is the same screen for the app's own navigation. Before you add it:

- **Ask whether the app is made for children.** If it is, leave it out.
- **The owner switches it on** in the dashboard: the app's (or project's)
  **Settings** tab, **SDK data**, **Messages**. Until then the screen says that new
  messages are off. Replying needs RevenueHog Pro, reading does not.
- **Call `reset()` when somebody signs out.** The key that opens a person's
  messages belongs to the person who is signed in.
- **Pass a `userHash` with `identify` if the app has a server.** With it, people find
  their messages on every device, and the team sees them as verified.
- `greeting`, `note` and `title` are shown as written. Translate them like the
  rest of the app, and don't promise a time for answers that the user has not
  given you.
- **Privacy:** the App Store answer is Customer Support, linked, App Functionality. In
  Google's Data safety form it is "Other in-app messages". The privacy policy
  says that messages and answers are kept, and that RevenueHog stores them.

## Raw HTTP (unattested path: when the app cannot use an SDK)

Write the calls directly. Say plainly in your summary that this data will
show as **unverified** in the dashboard until the app adopts an attested SDK;
that is by design, not an error.

All are unauthenticated (send NO Authorization header) and on
`https://revenuehog.dev/api/sdk/v1`. `docs/api-contract.md` in the SDK repo
lists every endpoint and field; these are the core ones.

`POST /api/sdk/v1/identify`: upsert a user. Repeat calls merge: `attributes`
shallow-merge into what is stored, device fields update, last-seen bumps.

```json
{
  "appUserId": "user_42",
  "bundleId": "com.example.app",
  "platform": "ios",
  "anonymousAppUserId": "$anon_9f2c…",
  "osVersion": "26.2",
  "deviceModel": "iPhone17,2",
  "locale": "en_US",
  "attributes": { "plan": "pro" }
}
```

`appUserId` and `bundleId` are required. `platform` is `ios` or `android`;
Android callers must always send it, or the server looks only for App Store
apps. `anonymousAppUserId` (on the first identify after login) merges the
anonymous user into the real one. `previousAppUserId` does the same with a
guest who had an ID of the app's own. It works only together with the
`anonymousAppUserId` that guest was first reported with, and only until
another install reports the guest. `userHash` is needed without a device token
while the app has identity verification on. `attributes` must be a flat JSON
object of at most 8,192 characters serialized.

`POST /api/sdk/v1/attribute`: link a store transaction to that user.

```json
{
  "appUserId": "user_42",
  "bundleId": "com.example.app",
  "platform": "ios",
  "originalTransactionId": "2000000123456789",
  "productId": "com.example.app.pro.monthly",
  "jws": "<StoreKit 2 signed transaction, when you have it>"
}
```

On iOS send StoreKit's `originalID` (the id Apple keeps stable for the whole
life of a subscription), **not** the per-renewal transaction id, and include
the signed transaction as `jws` whenever the purchase API exposes it
(StoreKit 2 `VerificationResult.jwsRepresentation`; react-native-iap 13
`jwsRepresentationIos`, 14 and later the iOS `purchaseToken`). A valid `jws`
makes that purchase link verified even from an unattested caller, and its
signed ids replace the ones in the body. Transactions from Xcode StoreKit
testing never verify. On Android send the Play purchase token in
`originalTransactionId`.

On iOS, `/identify`, `/open` and `/attribute` also take an `installId`, a UUID
and the same one as in `/adservices` and `/paywall`. With it a purchase finds
the Apple Ads install it came from, whatever the app passes as
`appAccountToken`. The server keeps it only with proof, such as a device token
or a `jws` that verifies.

`POST /api/sdk/v1/open` with `{ appUserId, bundleId, platform, osVersion,
deviceModel, locale }` once per device per UTC day makes non-paying users
show up as customers. Optional fields feed the Audience view: `appVersion`,
`environment`, and (as the 0.8.0 SDKs send them) `buildNumber`,
`storefront` (ISO country code), `timeZone` (IANA), `framework`
(`react-native/0.79.2 expo/54.0.0`), `appLanguage`, `pushPermission`
(`authorized`, `denied`, `notDetermined`, `provisional`, `ephemeral`),
`deviceClass` (`phone`, `tablet`, `mac`, `vision`, `tv`, `watch`,
`foldable`, `desktop`) and `installSource`. A hand-rolled client may send
an `X-RevenueHog-SDK` header only with a real SDK name (`swift`, `android`,
`react-native`); otherwise leave it out. Malformed values are dropped. Feedback (`/feedback`) and the churn survey
(`/churn-survey`, `/churn-survey/response`) are in the contract too.

## Signpost events over HTTP

`POST /api/sdk/v1/events` batch-ingests the same signpost events `track`
sends. Same auth as identify, same base URL. Rules: the name rules above,
at most 50 events per batch (a 51st rejects the whole batch with `400`),
flat `properties` at most 2,048 characters serialized (a larger one is
removed, the event kept), `at` is the client timestamp (epoch ms or ISO
8601, clamped to between 7 days ago and 5 minutes ahead), and an optional
`id` (at most 64 letters, digits and hyphens, new for each event) makes an
event that is sent twice count once. Per-event problems never fail the
batch: dropped events come back in `dropped` and
over-budget names in `rejectedNames` in the 200 body.

```json
{
  "bundleId": "com.example.app",
  "platform": "ios",
  "events": [
    { "name": "paywall_shown", "appUserId": "user_42", "at": 1755798000000,
      "properties": { "source": "onboarding" } },
    { "name": "onboarding_step", "appUserId": "user_42", "at": 1755798001000,
      "properties": { "step": "choose_plan", "index": 3, "value": "annual" } }
  ]
}
```

Use the same `appUserId` you use for identify (the `$anon_` id before
login), batch client-side (flush at ~20 queued, after ~10 seconds, on
background and on next launch), and send pre-login events **before** the
identify that merges the anonymous user, or they land on an orphaned
anonymous user and split the funnel. The funnel then shows onboarding as a
stage between downloads and trials with per-step drop-off, and, for users
the app also identifies and attributes, conversion segmented by each step's
`value`.

## Server-driven paywall products over HTTP

`POST /api/sdk/v1/paywall` answers which products the paywall for an
entitlement should offer, as an ORDERED SKU list, so the offer set is
editable (and A/B testable) from the RevenueHog dashboard without an app
update. The app keeps its own paywall UI; StoreKit stays the price
authority; `Transaction.currentEntitlements` stays the app's own decision
about WHETHER to show a paywall. The SDKs' `paywall` call implements every
rule below; this section is for an app that can't use one.

```json
{
  "bundleId": "com.example.app",
  "platform": "ios",
  "installId": "<stable per-install UUID>",
  "appUserId": "$anon_9f2c…",
  "entitlement": "pro",
  "environment": "Production"
}
```

The response is `{ entitlement, skus: [{ productId, kind }...], ttlSeconds }`
plus `experimentId`/`variantKey` while an experiment is running. Rules that
are the contract, not suggestions:

- **Compile in a fallback list at every call site** and render it whenever
  the response is empty (`skus: []`), errors, or misses a short timeout
  (~2.5s). The paywall is the money path; this call must never be able to
  blank it. Never pass an empty fallback.
- **Render in server order.** `Product.products(for:)` returns products
  unordered; re-sort the loaded products to the response's SKU order before
  display. The order is part of what gets A/B tested.
- **Mint `installId` once per install** and persist it in the strongest
  storage available: iOS Keychain with `kSecAttrSynchronizable` false and
  ThisDeviceOnly accessibility (iCloud sync would clone it across devices),
  `SharedPreferences` on Android, `AsyncStorage` in RN. Experiment
  assignment sticks to it, and a purchase finds its Apple Ads install by it.
  Raw-HTTP callers that cannot mint one may repeat `appUserId` as
  `installId` (documented as degraded stickiness).
- **Cache per entitlement for `ttlSeconds`, serve stale on failure**, and
  invalidate the cache whenever `appUserId` changes (login/logout) so the
  next fetch links the new id to the assignment. Fetch when the paywall is
  about to show, not at launch.
- **Send `environment`** from StoreKit's `AppTransaction.environment`
  (`Production` | `Sandbox` | `Xcode`) so TestFlight and dev traffic are
  kept out of experiment results.
- Keep attribution on: it is what makes an experiment measurable at all.

When the response carries an `experimentId`, also fire the **impression
beacon** at the moment the paywall actually appears, after StoreKit product
loading (`RevenueHog.paywallShown(paywall, rendered:)` in the Swift SDK, or
raw `POST /api/sdk/v1/paywall/impression` with
`{ bundleId, installId, experimentId, renderedSkus, platform }`). Fetching
assigns; impressions expose: without the beacon, an app that prefetches
config counts exposures for paywalls nobody saw. `renderedSkus` is the list
of product ids that actually rendered, which lets RevenueHog flag a variant
whose SKU failed to load as a broken test instead of a losing offer. Fire
it once per display, best-effort, never blocking.

To QA a specific variant, send `forceVariant: "<key>"` with a
non-`Production` environment: the named variant comes back marked
`forced: true` and nothing is recorded server-side. A forced preview must
not beacon.

## The anonymous-then-login pattern

This is the part worth getting right, because purchases usually happen before
you know who someone is. The Swift SDK does all of it; raw-HTTP and partial
integrations must do it themselves.

1. On first launch, generate a UUID, persist it (Keychain / `AsyncStorage` /
   `SharedPreferences`), and use it as `appUserId`. Prefix it `$anon_` so it
   reads clearly in the dashboard.
2. Attribute every verified purchase under that anonymous id as it happens.
3. When the user logs in, flush pending events, call `identify` with the
   **real** user id and `anonymousAppUserId`, then re-send `attribute` for
   the transactions you reported anonymously.

Re-sending is the aliasing mechanism for purchases: one transaction belongs
to one user per organization, so re-POSTing the same `originalTransactionId`
under a different `appUserId` **moves** it, and the customer's history
re-points automatically. There is no separate alias endpoint.

On logout, drop the stored id and generate a fresh anonymous one. Keep the
install ID: it is per install, not per user.

## Rules the integration must follow

- **Never let a failure reach the user.** These are telemetry writes. Wrap them
  so a network error, a 4xx or a timeout is swallowed and logged, never thrown
  into a purchase flow. A purchase must succeed even when RevenueHog is down.
  Never make a purchase or restore wait on a RevenueHog call that could
  hang; the SDK's `appAccountToken` read is local and fast.
- **Retry with backoff and queue offline.** A dropped attribution is a customer
  who stays anonymous forever, because nothing re-sends it later. Never let
  queued events evict a queued attribution.
- **Respect the rate limits.** Attested: 240 requests per minute per
  organization, across its devices. Unattested: 30 per minute per client IP
  and bundle ID. Over a limit, the response is `429` with a `retry-after`
  header in seconds: honour it. Don't call `identify` or `setAttributes` on
  every screen; call them at launch, at login, and when values actually
  change.
- **Send nothing sensitive.** User id, bundle id, OS version, device model,
  locale, and attributes the developer explicitly passes. No IDFA, no
  fingerprinting, no receipt payloads, no email or name in attributes or
  event properties. If you are tempted to add a field, don't.
- **Don't block launch on it.** `configure` returns immediately; fire raw
  identify calls off the main thread or after first paint.
- **Nothing under tests.** From 0.10.0 the SDKs turn themselves off in
  unit tests and UI tests (see step 1 of the Swift integration); the same
  holds for Jest, Vitest, Android instrumented tests and Firebase Test
  Lab. Do not wrap `configure()` in a test check of your own.

## Errors

| Status | Meaning | What the client should do |
|---|---|---|
| `400` | Malformed JSON, or a missing or invalid field | Fix the payload. Do not retry as-is. |
| `401` | Invalid device token | SDK-only: clear the token, re-enroll once, then run unattested for the session. Raw HTTP never sees this. |
| `429` | Rate limited | Back off for `retry-after` seconds, then retry or queue. |
| `5xx` | Server error | Back off, then queue. |
| `2xx` | Accepted | Nothing. (Unresolvable bundle ids are accepted and dropped, so a wrong bundle id LOOKS like success: verify in the dashboard.) |

## Verify it worked

Binary first: confirm the signed product actually carries the entitlement
(catches a wrong target or a config that never applied). Check the archive
that ships, not only a debug build:

```sh
codesign -d --entitlements - <path-to-built>.app | grep -A2 appattest
codesign -d --entitlements - <App>.xcarchive/Products/Applications/<App>.app | grep -A2 appattest
# expect: com.apple.developer.devicecheck.appattest-environment -> production
```

Then run a DEBUG build on a physical device with `logLevel: .debug` and
watch for `[revenuehog]` lines: enrollment, the open ping, any event batch.
A request that succeeds logs nothing, so silence after enrollment is good.
Simulators, emulators and Android debug builds always run unattested: check
Android with a build from a Google Play testing track.

Open every paywall you changed: the same products in the same order as before.
Then once more in airplane mode, where the fallback has to show. With the MCP,
`rh_paywall` has to list the entitlement name that the code asks for, letter by
letter: a wrong name is answered with an empty list, and the app then shows its
fallback without an error.

Then have the user open the RevenueHog dashboard → Users (or query it
with the RevenueHog MCP, `rh_query`). A customer that came through
attribution shows their real user id (or the anonymous id) and reads
`sdk identify` as its attribution source, instead of an anonymous
`customer_…` handle reading `organic / app store`. Attested SDK traffic
carries a VERIFIED badge (the Settings → SDK devices card lists the
enrollment); quarantined traffic reads UNVERIFIED: expected on simulators,
emulators, in Expo Go, in Android builds that did not come from Google Play and
for raw-HTTP integrations, and for up to a day on a brand-new app. Sandbox
and TestFlight purchases are hidden unless sandbox data is enabled in the
dashboard settings. If the customer still says organic, the
`originalTransactionId` sent almost certainly wasn't the original one. If
nothing appears at all, the `bundleId` doesn't match any app in the org:
check it character by character.

## Summarize for the user

End with what was wired, what was deliberately left off (and why), the
privacy answers that changed and whether they are published, and that customers
read unverified on simulators, emulators and Android debug builds by design.
For the paywall, name each entitlement, its products in order, whether the list
is saved in RevenueHog, and where to change it (the app's **Paywall** tab). Say
what setup is still needed there, such as a churn survey or a list that could
not be saved.
