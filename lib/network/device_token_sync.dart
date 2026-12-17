import 'dart:math';

import 'package:carsbuzz/network/api_client.dart';
import 'package:carsbuzz/network/token_store.dart';
import 'package:dio/dio.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Registers this install's FCM token with the backend (guest or logged in) so the server can send
/// the daily "sell your car" reminders at 11 AM and 5 PM IST. Mirrors the Android FcmTokenSync.
class DeviceTokenSync {
  DeviceTokenSync._();

  static const String _deviceIdKey = 'notification_device_id';
  static const String _syncedKey = 'device_token_synced';

  /// Call once at startup, after Firebase is initialised.
  static Future<void> init() async {
    FirebaseMessaging.instance.onTokenRefresh.listen(sync);
    await sync(await FirebaseMessaging.instance.getToken());
  }

  /// Re-registers the current token, e.g. after logout so the previous account is detached.
  static Future<void> syncCurrent() async =>
      sync(await FirebaseMessaging.instance.getToken());

  static Future<void> sync(String? token) async {
    if (token == null || token.isEmpty) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final loggedOut =
          (await TokenStore.getJwt())?.isEmpty ?? true;
      final key = '$token|$loggedOut|server-reminders';
      if (prefs.getString(_syncedKey) == key) return;

      final response = await ApiClient.dio.post(
        'cars/device-tokens/register',
        queryParameters: {
          'deviceId': await _deviceId(prefs),
          'token': token,
          'loggedOut': loggedOut,
          'serverSellCarReminders': true,
          'client': 'flutter',
        },
      );
      final data = response.data;
      if (data is Map && data['serverSellCarReminders'] == true) {
        await prefs.setString(_syncedKey, key);
      }
    } on DioException catch (e) {
      // Retried on the next app start / token refresh.
      debugPrint('Device token sync failed: ${e.message}');
    }
  }

  static Future<String> _deviceId(SharedPreferences prefs) async {
    final existing = prefs.getString(_deviceIdKey);
    if (existing != null) return existing;
    final random = Random.secure();
    final id = List.generate(
        32, (_) => random.nextInt(16).toRadixString(16)).join();
    await prefs.setString(_deviceIdKey, id);
    return id;
  }
}
