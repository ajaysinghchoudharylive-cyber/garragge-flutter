import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:carsbuzz/theme/app_colors.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

class NewsPushService with WidgetsBindingObserver {
  NewsPushService._();

  static final NewsPushService instance = NewsPushService._();
  static const _channel = MethodChannel('com.acho.app/news_notifications');
  static final messengerKey = GlobalKey<ScaffoldMessengerState>();
  Timer? _retry;
  int _attempts = 0;
  bool _subscribing = false;
  bool _initialized = false;

  Future<void> init() async {
    if (_initialized) return;
    _initialized = true;
    WidgetsBinding.instance.addObserver(this);
    FirebaseMessaging.onMessageOpenedApp.listen(_onTap);
    FirebaseMessaging.onMessage.listen(_onForeground);
    FirebaseMessaging.instance.onTokenRefresh.listen((_) {
      _attempts = 0;
      unawaited(_subscribe());
    });
    unawaited(_subscribe());

    if (Platform.isAndroid) {
      _channel.setMethodCallHandler((call) async {
        if (call.method == 'newsTapped') await _takeNativeTap();
      });
      await _takeNativeTap();
    } else if (Platform.isIOS) {
      try {
        await FirebaseMessaging.instance.setForegroundNotificationPresentationOptions(
          alert: true, badge: true, sound: true,
        );
      } catch (error) {
        debugPrint('Could not configure foreground notifications: $error');
      }
    }
    try {
      final initial = await FirebaseMessaging.instance.getInitialMessage();
      if (initial != null) _onTap(initial);
    } catch (error) {
      debugPrint('Could not read the initial news notification: $error');
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _attempts = 0;
      unawaited(_subscribe());
    }
  }

  Future<void> _subscribe() async {
    if (_subscribing) return;
    _subscribing = true;
    _retry?.cancel();
    try {
      await FirebaseMessaging.instance.subscribeToTopic('news');
      _attempts = 0;
    } catch (error) {
      debugPrint('News topic subscription failed: $error');
      _attempts++;
      if (_attempts <= 5) {
        _retry = Timer(Duration(seconds: _attempts * 20), () => unawaited(_subscribe()));
      }
    } finally {
      _subscribing = false;
    }
  }

  String? _newsSlug(Map<String, dynamic> data) {
    if (data['type']?.toString().toUpperCase() != 'NEWS') return null;
    final slug = data['slug']?.toString().trim();
    return slug == null || slug.isEmpty ? null : slug;
  }

  void _onTap(RemoteMessage message) {
    final slug = _newsSlug(message.data);
    if (slug != null) _openAfterFrame(slug);
  }

  Future<void> _takeNativeTap() async {
    try {
      final slug = await _channel.invokeMethod<String>('takePendingNewsTap');
      if (slug != null && slug.trim().isNotEmpty) _openAfterFrame(slug.trim());
    } catch (error) {
      debugPrint('Could not read news notification tap: $error');
    }
  }

  void _openAfterFrame(String slug) {
    WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(_open(slug)));
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  Future<void> _open(String slug) async {
    final url = Uri.parse('${AppUrls.newsWebBase}/news/${Uri.encodeComponent(slug)}');
    try {
      if (await launchUrl(url, mode: LaunchMode.externalApplication)) return;
    } catch (error) {
      debugPrint('Could not open news article: $error');
    }
    debugPrint('Could not open news article in a browser');
    messengerKey.currentState?.showSnackBar(
      const SnackBar(content: Text('Could not open the news article.')),
    );
  }

  Future<void> _onForeground(RemoteMessage message) async {
    final slug = _newsSlug(message.data);
    if (slug == null || !Platform.isAndroid) return;
    try {
      final settings = await FirebaseMessaging.instance.getNotificationSettings();
      if (settings.authorizationStatus != AuthorizationStatus.authorized &&
          settings.authorizationStatus != AuthorizationStatus.provisional) return;
      final image = await _downloadImage(message.data['image']?.toString());
      await _channel.invokeMethod<void>('showNews', {
        'slug': slug,
        'title': message.notification?.title ?? message.data['title']?.toString() ?? 'Car news',
        'body': message.notification?.body ?? message.data['body']?.toString() ?? '',
        if (image != null) 'image': image,
      });
    } catch (error) {
      debugPrint('Could not show news notification: $error');
      messengerKey.currentState?.showSnackBar(SnackBar(
        content: Text(message.notification?.title ?? 'New car news'),
        action: SnackBarAction(label: 'Open', onPressed: () => unawaited(_open(slug))),
      ));
    }
  }

  Future<Uint8List?> _downloadImage(String? url) async {
    final uri = Uri.tryParse(url ?? '');
    if (uri == null || uri.scheme != 'https' || uri.host.isEmpty) return null;
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 4);
    try {
      final request = await client.getUrl(uri).timeout(const Duration(seconds: 4));
      request.followRedirects = false;
      final response = await request.close().timeout(const Duration(seconds: 4));
      const maxBytes = 2 * 1024 * 1024;
      if (response.statusCode != 200 || response.contentLength > maxBytes) {
        throw const FormatException('News image unavailable or too large');
      }
      final bytes = BytesBuilder(copy: false);
      await for (final chunk in response.timeout(const Duration(seconds: 4))) {
        if (bytes.length + chunk.length > maxBytes) throw const FormatException('News image too large');
        bytes.add(chunk);
      }
      return bytes.takeBytes();
    } catch (error) {
      debugPrint('Could not load news notification image: $error');
      return null;
    } finally {
      client.close(force: true);
    }
  }
}
