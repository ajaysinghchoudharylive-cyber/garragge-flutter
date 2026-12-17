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

## Getting Started

This project is a starting point for a Flutter application.

A few resources to get you started if this is your first Flutter project:

- [Lab: Write your first Flutter app](https://docs.flutter.dev/get-started/codelab)
- [Cookbook: Useful Flutter samples](https://docs.flutter.dev/cookbook)

For help getting started with Flutter development, view the
[online documentation](https://docs.flutter.dev/), which offers tutorials,
samples, guidance on mobile development, and a full API reference.
