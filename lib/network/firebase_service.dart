import 'dart:async';
import 'dart:io';

import 'package:carsbuzz/network/session_events.dart';
import 'package:carsbuzz/theme/app_colors.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

class FirebaseService {
  FirebaseService._();

  static final FirebaseMessaging _messaging =
      FirebaseMessaging.instance;

  /// FCM topic the backend sends "new article" pushes to (same value as the Android app).
  static const String newsTopic = 'news';

  /// Value of the `type` data key on a "new article" push.
  static const String _newsType = 'NEWS';

  /// Call this ONCE when app starts
  static Future<void> init() async {
    if (Platform.isIOS) {
      await _requestIOSPermission();
      // Show the system banner when a push arrives while the app is open.
      await _messaging.setForegroundNotificationPresentationOptions(
        alert: true,
        badge: true,
        sound: true,
      );
    }
    FirebaseMessaging.onMessage.listen(_onForegroundMessage);
    FirebaseMessaging.onMessageOpenedApp.listen(_openIfNews);
    unawaited(_subscribeToNews());
  }

  static Future<void> _requestIOSPermission() async {
    await _messaging.requestPermission(
      alert: true,
      badge: true,
      sound: true,
    );
  }

  /// Always returns latest FCM token
  static Future<String> getToken() async {
    try {
      final token = await _messaging.getToken();
      // ignore: avoid_print
      print("🔥 FCM TOKEN: $token");
      return token ?? "";
    } catch (e) {
      return "";
    }
  }

  // ── New article pushes ─────────────────────────────────────────────────────────────────────

  /// Subscribes this install (guests included) to the news topic. Repeating it is harmless, and a
  /// failure is simply retried on the next app start.
  static Future<void> _subscribeToNews() async {
    try {
      if (Platform.isIOS) {
        // On iOS, subscribing fails until Apple has handed the app its APNs token.
        String? apnsToken;
        for (var attempt = 0; attempt < 10 && apnsToken == null; attempt++) {
          apnsToken = await _messaging.getAPNSToken();
          if (apnsToken == null) {
            await Future<void>.delayed(const Duration(seconds: 1));
          }
        }
        if (apnsToken == null) {
          debugPrint('News topic: no APNs token yet, will retry on next start');
          return;
        }
      }
      await _messaging.subscribeToTopic(newsTopic);
    } catch (e) {
      debugPrint('News topic subscribe failed: $e');
    }
  }

  /// Opens the article for a notification that STARTED the app (tapped while it was closed).
  /// Call after the first frame so the UI exists.
  static Future<void> openInitialNewsIfAny() async {
    try {
      final message = await _messaging.getInitialMessage();
      if (message != null) await _openIfNews(message);
    } catch (e) {
      debugPrint('Initial message check failed: $e');
    }
  }

  static bool _isNews(RemoteMessage message) =>
      message.data['type']?.toString().toUpperCase() == _newsType;

  /// Tap on a news notification: open the article on the website, like the news cards do.
  static Future<void> _openIfNews(RemoteMessage message) async {
    if (!_isNews(message)) return;
    await _openArticle(message.data['slug']?.toString());
  }

  static Future<void> _openArticle(String? slug) async {
    if (slug == null || slug.trim().isEmpty) return;
    try {
      await launchUrl(
        Uri.parse('${AppUrls.newsWebBase}/news/${slug.trim()}'),
        mode: LaunchMode.externalApplication,
      );
    } catch (e) {
      debugPrint('Could not open article: $e');
    }
  }

  /// Android shows nothing for a push that arrives while the app is open, so show a small banner
  /// with the headline and image. iOS already shows a system banner (see [init]).
  static void _onForegroundMessage(RemoteMessage message) {
    if (!Platform.isAndroid || !_isNews(message)) return;

    final context = SessionEvents.navigatorKey.currentContext;
    if (context == null) return;
    final messenger = ScaffoldMessenger.maybeOf(context);
    if (messenger == null) return;

    final notification = message.notification;
    final title = (notification?.title ?? message.data['title'])?.toString() ?? '';
    final body = (notification?.body ?? message.data['body'])?.toString() ?? '';
    final imageUrl =
        (notification?.android?.imageUrl ?? message.data['image'])?.toString() ?? '';
    final slug = message.data['slug']?.toString();
    if (title.isEmpty) return;

    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          duration: const Duration(seconds: 8),
          content: Row(
            children: [
              if (imageUrl.isNotEmpty) ...[
                ClipRRect(
                  borderRadius: BorderRadius.circular(6),
                  child: Image.network(
                    imageUrl,
                    width: 52,
                    height: 52,
                    fit: BoxFit.cover,
                    errorBuilder: (_, __, ___) => const SizedBox(width: 52, height: 52),
                  ),
                ),
                const SizedBox(width: 12),
              ],
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    if (body.isNotEmpty)
                      Text(body, maxLines: 2, overflow: TextOverflow.ellipsis),
                  ],
                ),
              ),
            ],
          ),
          action: SnackBarAction(
            label: 'READ',
            onPressed: () => _openArticle(slug),
          ),
        ),
      );
  }
}
