import 'package:carsbuzz/network/api_client.dart';
import 'package:carsbuzz/network/api_constants.dart';
import 'package:carsbuzz/payment/payment_models.dart';
import 'package:dio/dio.dart';

/// Thin client over the server-authoritative payment endpoints (cars/payment/*).
///
/// The app never holds Razorpay secrets and never decides the amount: it sends the plan (and
/// car) and the server returns the order to pay for. Runs on the shared [ApiClient.dio], so every
/// call carries the JWT and renews it on 401.
class PaymentRepository {
  final Dio _dio;

  PaymentRepository({Dio? dio}) : _dio = dio ?? ApiClient.dio;

  /// Creates the ledger row (status CREATED) and the Razorpay order on the server.
  /// Throws [PaymentApiException] with the server's message on failure.
  ///
  /// [idempotencyKey] identifies one purchase intent. Sending the same key again (double tap,
  /// timeout retry) returns the SAME order instead of creating another. The server answers 409
  /// when that intent is already settled and 422 when the key belongs to a different purchase;
  /// both surface as [PaymentApiException.statusCode].
  Future<CreateOrderResponse> createOrder({
    required int userId,
    required int planId,
    required String idempotencyKey,
    int? carListingId,
    String? city,
  }) async {
    try {
      final res = await _dio.post<dynamic>(
        ApiConstants.paymentCreateOrder,
        queryParameters: {'userId': userId},
        options: Options(headers: {'Idempotency-Key': idempotencyKey}),
        data: {
          'planId': planId,
          if (carListingId != null) 'carListingId': carListingId,
          if (city != null && city.isNotEmpty) 'city': city,
        },
      );
      return CreateOrderResponse.fromJson(_asMap(res.data));
    } on DioException catch (e) {
      throw PaymentApiException(_message(e, 'Could not start the payment'),
          statusCode: e.response?.statusCode);
    }
  }

  /// Fast path after Checkout success. The server verifies the HMAC signature before it
  /// marks the order paid. If this fails, the webhook still completes the payment.
  Future<PaymentStatusResponse> verify({
    required String orderId,
    required String paymentId,
    required String signature,
  }) async {
    try {
      final res = await _dio.post<dynamic>(
        ApiConstants.paymentVerify,
        data: {
          'razorpayOrderId': orderId,
          'razorpayPaymentId': paymentId,
          'razorpaySignature': signature,
        },
      );
      return PaymentStatusResponse.fromJson(_asMap(res.data));
    } on DioException catch (e) {
      throw PaymentApiException(_message(e, 'Could not verify the payment'));
    }
  }

  Future<PaymentStatusResponse> getStatus(String orderId) async {
    try {
      final res = await _dio.get<dynamic>(
        ApiConstants.paymentStatus,
        queryParameters: {'orderId': orderId},
      );
      return PaymentStatusResponse.fromJson(_asMap(res.data));
    } on DioException catch (e) {
      throw PaymentApiException(_message(e, 'Could not get the payment status'));
    }
  }

  /// Asks Razorpay (via the server) whether the order was captured. Idempotent.
  Future<PaymentStatusResponse> reconcile(String orderId) async {
    try {
      final res = await _dio.post<dynamic>(
        ApiConstants.paymentReconcile,
        queryParameters: {'orderId': orderId},
      );
      return PaymentStatusResponse.fromJson(_asMap(res.data));
    } on DioException catch (e) {
      throw PaymentApiException(_message(e, 'Could not reconcile the payment'));
    }
  }

  static Map<String, dynamic> _asMap(dynamic data) {
    if (data is Map) return Map<String, dynamic>.from(data);
    throw PaymentApiException('Unexpected response from server');
  }

  static String _message(DioException e, String fallback) {
    final data = e.response?.data;
    if (data is Map && data['error'] is String) return data['error'] as String;
    return fallback;
  }
}

class PaymentApiException implements Exception {
  final String message;

  /// HTTP status when the server answered; null for network errors / timeouts.
  final int? statusCode;
  PaymentApiException(this.message, {this.statusCode});

  @override
  String toString() => message;
}
