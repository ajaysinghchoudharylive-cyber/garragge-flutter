import 'package:carsbuzz/carlisting/car_api.dart';
import 'package:carsbuzz/network/api_client.dart';
import 'package:carsbuzz/network/api_constants.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

class AccountFeatures {
  final bool leads;
  final bool boost;
  final bool boostTestMode;

  const AccountFeatures({required this.leads, required this.boost, required this.boostTestMode});
}

class AccountFeaturesApi {
  AccountFeaturesApi._();

  static Future<AccountFeatures> flags() async {
    final response = await ApiClient.dio.get<dynamic>(ApiConstants.featureFlags);
    final data = response.data;
    if (data is! Map) throw const FormatException('Invalid feature settings');
    final suffix = !kIsWeb && defaultTargetPlatform == TargetPlatform.android
        ? 'Android'
        : !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS
            ? 'Ios'
            : null;
    return AccountFeatures(
      leads: suffix != null && data['leadsEnabled$suffix'] == true,
      boost: suffix != null && data['boostEnabled$suffix'] == true,
      boostTestMode: suffix == null || data['boostTestMode$suffix'] != false,
    );
  }

  static Future<int> _userId() async {
    final id = await CarApi.userId();
    if (id <= 0 || !await CarApi.isLoggedIn()) {
      throw StateError('Please sign in again.');
    }
    return id;
  }

  static Map<String, dynamic> _map(dynamic data) {
    if (data is! Map) throw const FormatException('Invalid response');
    return Map<String, dynamic>.from(data);
  }

  static List<Map<String, dynamic>> _list(dynamic data) {
    if (data is! List || data.any((item) => item is! Map)) {
      throw const FormatException('Invalid response');
    }
    return data.map((item) => Map<String, dynamic>.from(item as Map)).toList();
  }

  static Future<Map<String, dynamic>> leads() async {
    final userId = await _userId();
    final response = await ApiClient.dio.get<dynamic>(
      'cars/my-leads', queryParameters: {'userId': userId},
    );
    return _map(response.data);
  }

  static Future<List<Map<String, dynamic>>> orders() async {
    final userId = await _userId();
    final response = await ApiClient.dio.get<dynamic>(
      'cars/payment/orders', queryParameters: {'userId': userId},
    );
    return _list(response.data);
  }

  static Future<List<Map<String, dynamic>>> subscriptions() async {
    final userId = await _userId();
    final response = await ApiClient.dio.get<dynamic>(
      'cars/payment/subscription-status', queryParameters: {'userId': userId},
    );
    return _list(response.data);
  }

  static bool canCancel(Map<String, dynamic> subscription) {
    final status = subscription['status']?.toString().toUpperCase();
    return status != null && !{'CANCELLED', 'COMPLETED', 'EXPIRED'}.contains(status);
  }

  static Future<void> cancel(String subscriptionId) async {
    final userId = await _userId();
    await ApiClient.dio.post<dynamic>(
      'cars/payment/cancel-recurring',
      queryParameters: {'userId': userId},
      data: {'subscriptionId': subscriptionId},
    );
  }

  static Future<String?> city() async {
    final prefs = await SharedPreferences.getInstance();
    final value = prefs.getString('city')?.trim();
    return value == null || value.isEmpty ? null : value;
  }

  static Future<List<Map<String, dynamic>>> plans(String? city) async {
    final response = await ApiClient.dio.get<dynamic>(
      'cars/subscription/plans',
      queryParameters: {if (city != null) 'city': city},
    );
    return _list(_map(response.data)['plans']);
  }

  static Future<Map<String, dynamic>> createOrder(
      int planId, int? carId, String? city, String idempotencyKey) async {
    final userId = await _userId();
    final response = await ApiClient.dio.post<dynamic>(
      'cars/payment/create-order',
      queryParameters: {'userId': userId},
      data: {'planId': planId, 'carListingId': carId, 'city': city},
      options: Options(headers: {'Idempotency-Key': idempotencyKey}),
    );
    return _map(response.data);
  }

  static Future<Map<String, dynamic>> subscribe(int planId, String? city) async {
    final userId = await _userId();
    final response = await ApiClient.dio.post<dynamic>(
      'cars/payment/subscribe-recurring',
      queryParameters: {'userId': userId},
      data: {'planId': planId, 'city': city},
    );
    return _map(response.data);
  }

  static Future<bool> verify(String orderId, String paymentId, String signature) async {
    final response = await ApiClient.dio.post<dynamic>(
      'cars/payment/verify',
      data: {
        'razorpayOrderId': orderId,
        'razorpayPaymentId': paymentId,
        'razorpaySignature': signature,
      },
    );
    return _map(response.data)['activated'] == true;
  }
}
