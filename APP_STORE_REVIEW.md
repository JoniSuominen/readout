# App Store submission notes

What to enter in App Store Connect for Readout, and what the pre-submission
audit found. Checked on 8 December 2026 against the
[app-store-compliance](https://github.com/mjmirza/app-store-compliance) playbook (rule pack v2.5.7).
Re-check the answers whenever the app's data handling changes.

## App Store Connect answers

| Field | Answer |
|---|---|
| Price | Free, no in-app purchases, no ads |
| Privacy policy URL | https://github.com/JoniSuominen/readout/blob/main/PRIVACY.md |
| Support URL | https://github.com/JoniSuominen/readout/issues |
| Sign-in required | No. Readout has no accounts of its own |
| Export compliance | Uses only exempt encryption (HTTPS and the iOS Keychain). `ITSAppUsesNonExemptEncryption` is `NO` in `Readout/Info.plist`, so App Store Connect does not ask per build |
| Content rights | Yes, it shows third-party content and has the rights: Open-Meteo data is CC BY 4.0 and credited in the app; Oura data comes from the user's own account |
| EU trader status (DSA) | Must be declared before EU release. A free app with no monetization is usually a non-trader; decide for yourself |

### App Privacy (nutrition label)

Must match `Shared/PrivacyInfo.xcprivacy`.

- **Data used to track you:** none.
- **Data collected:** Location → **Coarse Location**. Purpose: App Functionality. Not linked to the user. Not used for tracking.
  Weather requests send a coordinate rounded to about 1 km to Open-Meteo, a third party.
- **Not collected:** Health and Fitness, Calendar, photos, identifiers, contact info, usage data, diagnostics.
  Apple Health, Calendar and the background photo are read and stored on the device only.
  Oura data goes straight from Oura to the device. The token broker handles sign-in tokens only and keeps nothing.

If city search text counts as collected in a later review, add **User Content → Other User Content** (App Functionality, not linked).

### Age rating

Answer every content question **None** or **No**, except **Health or Wellness Topics: Yes** (the app shows health metrics). No messaging, user-generated content, advertising, gambling, web browsing or location sharing with other people. Expected rating: 4+.

### Screenshots

- iPhone only (`TARGETED_DEVICE_FAMILY: "1"`), so only 6.9-inch iPhone screenshots are needed. App Store Connect scales them for smaller iPhones.
- Run the **App Store screenshots** workflow from the Actions tab. Its `app-store-screenshots` artifact holds captioned 1320 x 2868 images in `app-store/` and the plain simulator captures in `raw/`.
- The workflow launches a Debug build with `-ReadoutScreenshotDemo YES`, which fills the app with sample data (`Readout/ScreenshotDemo.swift`). Release builds do not contain it.
- Captions are in `Scripts/compose-app-store-images.py`. Keep them to what the app does. No device frames or prices.

## Notes for App Review (paste and adjust)

> Readout is a free, open-source dashboard and Home Screen widget. It has no accounts, no sign-in of its own, no purchases and no ads.
>
> To test:
> 1. Open the **Sources** tab and tap **Connect** on Weather. Allow location, or pick a city instead.
> 2. Connect **Apple Health** and **Calendar**, and choose which calendars to read. Health data is read-only and stays on the device.
> 3. The **Today** tab shows the values. The **Widgets** tab designs widget layouts; add the Readout widget from the Home Screen.
> 4. **Oura** is optional and needs an Oura ring. It can read Oura sleep data shared to Apple Health, or sign in to an Oura account. Everything else works without it. A screen recording of the Oura sign-in is attached.
>
> Data deletion: **Delete local data** at the bottom of Sources clears everything the app stores. Disconnect on a source removes its data and revokes Oura access.

## Scanner findings and what was done

| Finding | Severity | Outcome |
|---|---|---|
| `APPLE-5.1.1-NO-ACCOUNT-DELETION` | Critical | Not applicable. The scanner matched the OAuth broker CI job. Readout creates no accounts; Oura sign-in is the user's own Oura account, and Disconnect revokes it |
| `BOTH-UNSAFE-DEEPLINK` | High | Accepted. The custom scheme carries only a widget tile ID, which `TileLink` validates. The Oura callback goes through `ASWebAuthenticationSession` with state and PKCE checks, so another app claiming the scheme cannot receive it |
| `APPLE-EXPORT-COMPLIANCE-MISSING` | High | Fixed: `ITSAppUsesNonExemptEncryption` set to `NO` |
| `APPLE-ACCESSIBILITY-DYNAMICTYPE` | Medium | Not applicable. The fixed size is a checkmark icon scaled with the layout editor's drag preview |
| `APPLE-ACCESSIBILITY-HAPTICS` | Medium | Advisory only, not a review requirement |
| `APPLE-2.3-AGE-RATING-2026` | Medium | Manual, see Age rating above |

Also fixed during the audit:

- **SDK floor.** Uploads must be built with the iOS 26 SDK. CI used Xcode 16.4, so the build and TestFlight jobs now run on `macos-26`, and the TestFlight job stops if the SDK is older than 26.
- **Privacy manifest.** It declared no collected data, but weather sends a coarse location off the device. It now declares Coarse Location.

## Before each submission

- [ ] The app launches and works on a real iPhone on iOS 17 and on the newest iOS.
- [ ] If the build includes `OURA_BROKER_URL`, the broker is live and stays up for the whole review. Otherwise build without it: Oura account access is then disabled in the app, and Oura via Apple Health still works.
- [ ] The Apple Developer Program membership is active and every agreement is accepted.
- [ ] Privacy label, age rating and DSA status are answered as above.
- [ ] Screenshots come from this build.
