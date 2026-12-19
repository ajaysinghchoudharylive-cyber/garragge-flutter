# carsbuzz

A new Flutter project.

## News notifications

The app subscribes to the Firebase `news` topic and opens the published article when a news
notification is tapped. Delivery requires notification permission, backend news publishing with
`NEWS_PUSH_ENABLED=true`, and matching Firebase project configuration. For iOS, enable Push
Notifications for the app identifier, configure APNs credentials in Firebase, and use provisioning
profiles with the appropriate APNs environment.
The iOS build embeds `NewsNotificationService`, which downloads and attaches a published news
image; its bundle identifier also needs to be included in the signing setup. If an image is
unavailable, the notification still displays its text. On Android the image appears in the
expanded notification when the device can download it.

## Signed iOS build

The manually run **Build signed iOS IPA** workflow in the private `garragge-ios-signing`
repository produces an App Store IPA; it does not upload to App Store Connect or Device Farm.
Before running it, add these secrets to that private repository under GitHub Settings > Secrets
and variables > Actions:

| Secret | Value |
| --- | --- |
| `IOS_DISTRIBUTION_P12_BASE64` | Base64-encoded Apple Distribution `.p12`, including its private key |
| `IOS_DISTRIBUTION_P12_PASSWORD` | Password used to export the `.p12` |
| `IOS_APP_PROFILE_BASE64` | Base64-encoded App Store provisioning profile for `com.acho.app.ios` |
| `IOS_EXTENSION_PROFILE_BASE64` | Base64-encoded App Store provisioning profile for `com.acho.app.ios.NewsNotificationService` |

Both profiles must belong to team `8XDGU24746` and include the distribution certificate. The app
profile needs production push-notification entitlement. On macOS or Linux, `base64 < file | tr -d
'\n'` produces a value to paste into a secret; keep these files and values out of the repository
and chat.

Run the workflow with a trusted Flutter source branch or commit and enter a positive build number
not previously uploaded for the version in `pubspec.yaml`. Download the IPA from the private
repository's run artifacts and upload it using Apple Transporter or another supported App Store
Connect upload tool. TestFlight processing and App Store review happen in App Store Connect.
GitHub artifacts expire after seven days.

Release builds use manual signing with `APP_STORE_APP_PROFILE` and
`APP_STORE_EXTENSION_PROFILE` set to the installed profile UUIDs. Debug builds retain automatic
signing.

The separate **iOS build (unsigned IPA)** workflow keeps an unsigned artifact for manual Device
Farm uploads. Device Farm normally re-signs the app, removing push-notification and other
entitlements.

## Getting Started

This project is a starting point for a Flutter application.

A few resources to get you started if this is your first Flutter project:

- [Lab: Write your first Flutter app](https://docs.flutter.dev/get-started/codelab)
- [Cookbook: Useful Flutter samples](https://docs.flutter.dev/cookbook)

For help getting started with Flutter development, view the
[online documentation](https://docs.flutter.dev/), which offers tutorials,
samples, guidance on mobile development, and a full API reference.
