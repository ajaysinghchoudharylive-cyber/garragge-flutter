/// Models for the server-authoritative Razorpay flow. They mirror the Android
/// `PaymentOrderModels.kt` and the web `car-api.model.ts`.

/// Status of a payment order as tracked by the backend ledger.
class PaymentStatus {
  static const String created = 'CREATED';
  static const String paid = 'PAID';
  static const String activated = 'ACTIVATED';
  static const String failed = 'FAILED';
  PaymentStatus._();
}

/// Response of POST cars/payment/create-order: everything needed to open Razorpay Checkout.
class CreateOrderResponse {
  final String orderId;
  final String keyId;

  /// Amount in paise, computed by the server.
  final int amount;
  final String currency;
  final String? planName;
  final String? planType;
  final int? durationDays;

  const CreateOrderResponse({
    required this.orderId,
    required this.keyId,
    required this.amount,
    required this.currency,
    this.planName,
    this.planType,
    this.durationDays,
  });

  factory CreateOrderResponse.fromJson(Map<String, dynamic> json) {
    return CreateOrderResponse(
      orderId: json['orderId'] as String,
      keyId: json['keyId'] as String,
      amount: (json['amount'] as num).toInt(),
      currency: json['currency'] as String? ?? 'INR',
      planName: json['planName'] as String?,
      planType: json['planType'] as String?,
      durationDays: (json['durationDays'] as num?)?.toInt(),
    );
  }
}

/// Response of cars/payment/status, /verify and /reconcile.
class PaymentStatusResponse {
  final String? orderId;
  final String? status;
  final bool activated;
  final String? planType;
  final String? paymentMethod;
  final int? linkedEntityId;
  final String? failureReason;

  const PaymentStatusResponse({
    this.orderId,
    this.status,
    this.activated = false,
    this.planType,
    this.paymentMethod,
    this.linkedEntityId,
    this.failureReason,
  });

  bool get isSettled =>
      status == PaymentStatus.activated || status == PaymentStatus.failed;

  factory PaymentStatusResponse.fromJson(Map<String, dynamic> json) {
    return PaymentStatusResponse(
      orderId: json['orderId'] as String?,
      status: json['status'] as String?,
      activated: json['activated'] as bool? ?? false,
      planType: json['planType'] as String?,
      paymentMethod: json['paymentMethod'] as String?,
      linkedEntityId: (json['linkedEntityId'] as num?)?.toInt(),
      failureReason: json['failureReason'] as String?,
    );
  }
}

/// Final result handed back to the UI after a payment attempt.
enum PaymentResultType {
  /// Paid and the plan/boost is active.
  success,

  /// Money was captured (or may have been) but activation hasn't finished. The webhook and the
  /// server's reconciliation job will complete it; show "we're confirming your payment".
  pending,

  /// Payment failed or the order could not be created. Nothing was charged.
  failed,

  /// User closed Checkout without paying.
  cancelled,
}

class PaymentResult {
  final PaymentResultType type;
  final String? orderId;
  final String? message;
  final PaymentStatusResponse? status;

  const PaymentResult(this.type, {this.orderId, this.message, this.status});
}
