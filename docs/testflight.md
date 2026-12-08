# Getting Lost Link onto TestFlight

Steps for Mark, who has the Apple account. Everything that can live in the repo is
already done (see "What's already set up"). Copied from Tiny Monopole's, which was checked
against Apple's pages on 2026-12-07.

## What's already set up

- **Version and build number** (`ios/project.yml`): version `0.1.0`,
  build `1`. App Store Connect refuses a second upload with the same build
  number. Bump `CURRENT_PROJECT_VERSION` before every upload (1, 2, 3...).
  Bump `MARKETING_VERSION` only when you want testers to see a new version.
- **App icon** (`ios/Assets.xcassets`): a provisional 1024 px icon
  of an HQ hexagon with lightning-line mesh links to drones.
  Uploads are rejected without one. Swap the PNG when there's a real icon.
- **Export compliance**: `ITSAppUsesNonExemptEncryption: false` in the Info
  properties. The game uses no encryption, so this skips the encryption
  question on every upload.
- **Privacy manifest** (`ios/PrivacyInfo.xcprivacy`): no tracking, no data
  collected. It declares the clock and file-timestamp APIs the Odin runtime
  may use. SDL3.xcframework carries its own.

## One-time setup

1. **Xcode 26 or later.** Since April 28, 2026, App Store Connect only takes
   builds made with Xcode 26 and the iOS 26 SDK.
2. **Paid Apple Developer Program membership** on the team in `ios/project.yml`
   (`DEVELOPMENT_TEAM: 7NZCR64534`, same as Tiny Monopole). If this
   app should ship under another team, change it there.
3. **Create the app in App Store Connect.** Go to Apps, then "+", then New App:
   - Platform: iOS. Name: "Lost Link". The name must be unique on the
     App Store. If it's taken, pick another; the name under the icon on the
     phone still comes from `CFBundleDisplayName`.
   - Bundle ID: `com.xsand10s.lostlink`. If it isn't in the list, Xcode
     hasn't registered it yet. Run once on your phone with automatic signing,
     or add it under Certificates, Identifiers & Profiles.
   - SKU: anything, e.g. `lostlink`.

## Each upload

1. Check `playtest.json5`. It ships inside the build, so testers get exactly
   these settings. Turn `debug_overlay` off for outside testers. `tuning.json5`
   ships too: it holds every balance number.
2. Bump `CURRENT_PROJECT_VERSION` in `ios/project.yml`.
3. `cd ios && xcodegen generate`.
4. In Xcode, set the run destination to **Any iOS Device (arm64)**, then choose
   Product, then **Archive**. Archives use the Release configuration, so the
   Odin library is built with `-o:speed`. This is the first optimized iPhone
   build, so play a match of it on your phone before inviting anyone
   (see "Before inviting outside testers").
5. The Organizer opens. Choose **Distribute App**, then **TestFlight & App Store**
   (or "TestFlight Internal Only" for a build only your team will see). Keep
   automatic signing, then Upload.
6. App Store Connect processes it, usually in 5 to 30 minutes, and emails you.
   The build then shows up under the app's TestFlight tab.

## Testers

- **Internal testers:** up to 100 people on your App Store Connect team. No
  review needed: add them to an internal group and they get the build right
  away. Use this for your own phone first.
- **External testers (the outside playtest):** up to 10,000 people, by email
  invite or a public link. You can cap how many join through the link. The
  first build sent to an external group goes through Beta App Review
  (typically a day or so). Later builds usually don't need a full review.
  Before submitting, fill in the Test Information:
  - Beta App Description (draft below)
  - What to Test (draft below)
  - A feedback email address
  - Contact details for the reviewer. No sign-in is needed: the game has no
    accounts.
- Testers install the TestFlight app, accept the invite, and can send
  feedback with a screenshot right from the game (take a screenshot, then
  Share Beta Feedback).
- **A build expires 90 days after upload**, so upload a fresh one before then
  if testing runs long.


## Sources

- [Xcode 26 / iOS 26 SDK requirement](https://developer.apple.com/news/upcoming-requirements/?id=04282026a)
- [TestFlight overview (tester limits, review, 90 days)](https://developer.apple.com/help/app-store-connect/test-a-beta-version/overview-of-testflight/)
- [Invite external testers](https://developer.apple.com/help/app-store-connect/test-a-beta-version/invite-external-testers)
