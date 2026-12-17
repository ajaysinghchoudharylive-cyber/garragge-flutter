import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:carsbuzz/payment/payment_models.dart';
import 'package:carsbuzz/payment/payment_repository.dart';
import 'package:flutter/foundation.dart';
import 'package:razorpay_flutter/razorpay_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Runs one Razorpay payment end to end. Same flow as the Android and web apps:
///
///  1. POST create-order  -> the server writes the ledger row (CREATED) and the Razorpay order
///  2. open Checkout with the returned orderId (only if step 1 succeeded)
///  3. on Checkout success -> POST verify (fast path, server checks the signature)
///  4. otherwise / on failure -> poll status and reconcile; the webhook is the source of truth
///
/// The app never writes payment state itself. Every status change happens on the server.
///
/// Usage:
/// ```dart
/// final result = await PaymentService().pay(planId: 3, carListingId: 42, city: 'Delhi');
/// ```
class PaymentService {
  PaymentService({PaymentRepository? repository})
      : _repo = repository ?? PaymentRepository();

  final PaymentRepository _repo;

  /// Order id of a checkout that has not been settled yet. Lets us resolve the payment after
  /// the app was killed or the screen was closed while the user was paying.
  static const String _pendingOrderKey = 'pending_payment_order_id';

  /// Blocks a second tap/call while a payment is already running.
  bool _busy = false;
  bool get isBusy => _busy;

  /// Pays for [planId]. The amount is decided by the server, never by the app.
  ///
  /// [carListingId] is required for single-car boost plans. Leave it null for dealer and
  /// car-upload plans. Never throws; every outcome is a [PaymentResult].
  Future<PaymentResult> pay({
    required int userId,
    required int planId,
    int? carListingId,
    String? city,
    String? contact,
    String? email,
  }) async {
    if (_busy) {
      return const PaymentResult(PaymentResultType.failed,
          message: 'A payment is already in progress');
    }
    _busy = true;
    try {
      // 1) Server creates the ledger row + Razorpay order. If this fails, no checkout opens
      //    and nothing can be charged.
      //
      //    One purchase intent = user + plan + car + city. Taps and retries of the same intent
      //    reuse one UUID, so the server returns the same order. A different plan is a new
      //    intent and gets its own UUID.
      final intent = '$userId|$planId|${carListingId ?? 0}|${city ?? ''}';
      final idempotencyKey = await _keyFor(intent);

      final CreateOrderResponse order;
      try {
        order = await _repo.createOrder(
          userId: userId,
          planId: planId,
          idempotencyKey: idempotencyKey,
          carListingId: carListingId,
          city: city,
        );
      } on PaymentApiException catch (e) {
        // 409: this intent is already settled. 422: the key clashes with another intent.
        // Either way the key is dead; the next tap starts a fresh intent with a new key.
        if (e.statusCode == 409 || e.statusCode == 422) {
          await _releaseKey(intent);
        }
        return PaymentResult(PaymentResultType.failed, message: e.message);
      } catch (_) {
        return const PaymentResult(PaymentResultType.failed,
            message: 'Could not start the payment. Check your connection and try again.');
      }

      await _setPendingOrder(order.orderId, intent);

      // 2) User pays in the Razorpay SDK.
      final checkout = await _openCheckout(order, contact: contact, email: email);

      // 3/4) Settle the result with the server.
      final result = await _settle(order.orderId, checkout);

      // Paid+activated or failed: this purchase is over, so the next purchase of the same plan
      // must be a new intent. Cancelled/pending keep the key so a retry reuses the same order
      // (and a pending, possibly-paid order can't be paid for twice).
      if (result.type == PaymentResultType.success ||
          result.type == PaymentResultType.failed) {
        await _releaseKey(intent);
      }
      return result;
    } finally {
      _busy = false;
    }
  }

  /// Call on app start / screen open. If a previous checkout was interrupted (app killed,
  /// crash, no network), this asks the server for the final state and clears the marker once
  /// the order is settled. Returns null when nothing is pending.
  Future<PaymentResult?> resumePending() async {
    final orderId = await _getPendingOrder();
    if (orderId == null) return null;
    final result = await _poll(orderId, attempts: 3);
    if (result.type != PaymentResultType.pending) {
      // Purchase is over: free its idempotency key so the next purchase starts fresh.
      final intent = (await SharedPreferences.getInstance()).getString(_pendingIntentKey);
      if (intent != null) await _releaseKey(intent);
      await _clearPendingOrder();
    }
    return result;
  }

  // ── Checkout ────────────────────────────────────────────────────────────────

  Future<_CheckoutOutcome> _openCheckout(
    CreateOrderResponse order, {
    String? contact,
    String? email,
  }) {
    final completer = Completer<_CheckoutOutcome>();
    final razorpay = Razorpay();

    void finish(_CheckoutOutcome outcome) {
      if (!completer.isCompleted) completer.complete(outcome);
    }

    razorpay.on(Razorpay.EVENT_PAYMENT_SUCCESS, (PaymentSuccessResponse r) {
      finish(_CheckoutOutcome.success(
        orderId: r.orderId,
        paymentId: r.paymentId,
        signature: r.signature,
      ));
    });
    razorpay.on(Razorpay.EVENT_PAYMENT_ERROR, (PaymentFailureResponse r) {
      finish(_CheckoutOutcome.error(code: r.code, message: r.message));
    });
    // Paying through an external wallet app: the result arrives later via the webhook.
    razorpay.on(Razorpay.EVENT_EXTERNAL_WALLET, (ExternalWalletResponse r) {
      finish(const _CheckoutOutcome.externalWallet());
    });

    try {
      razorpay.open({
        'key': order.keyId, // public key id; the secret never leaves the server
        'order_id': order.orderId,
        'amount': order.amount,
        'currency': order.currency,
        'name': 'Garagge',
        if (order.planName != null) 'description': order.planName,
        'prefill': {
          if (contact != null && contact.isNotEmpty) 'contact': contact,
          if (email != null && email.isNotEmpty) 'email': email,
        },
        'retry': {'enabled': true, 'max_count': 2},
      });
    } catch (e) {
      finish(_CheckoutOutcome.error(code: Razorpay.UNKNOWN_ERROR, message: '$e'));
    }

    return completer.future.whenComplete(razorpay.clear);
  }

  // ── Settling ────────────────────────────────────────────────────────────────

  Future<PaymentResult> _settle(String orderId, _CheckoutOutcome checkout) async {
    PaymentResult result;

    switch (checkout.kind) {
      case _CheckoutKind.success:
        result = await _verifyThenPoll(orderId, checkout);
      case _CheckoutKind.externalWallet:
        result = await _poll(orderId, attempts: 6);
      case _CheckoutKind.error:
        // The SDK can report an error even though money was captured (e.g. a dropped
        // connection right after paying), so always ask the server before showing failure.
        result = await _poll(orderId, attempts: 3);
        if (result.type == PaymentResultType.pending) {
          if (checkout.code == Razorpay.PAYMENT_CANCELLED) {
            result = PaymentResult(PaymentResultType.cancelled,
                orderId: orderId, message: 'Payment cancelled');
          } else if (checkout.code != Razorpay.NETWORK_ERROR) {
            result = PaymentResult(PaymentResultType.failed,
                orderId: orderId,
                message: checkout.message ?? 'Payment failed. If money was deducted it will be refunded.');
          }
          // Network error: keep "pending". The payment may have gone through.
        }
    }

    if (result.type != PaymentResultType.pending) {
      await _clearPendingOrder();
    }
    return result;
  }

  Future<PaymentResult> _verifyThenPoll(String orderId, _CheckoutOutcome c) async {
    final paymentId = c.paymentId;
    final signature = c.signature;
    if (paymentId != null && signature != null) {
      try {
        final status = await _repo.verify(
          orderId: c.orderId ?? orderId,
          paymentId: paymentId,
          signature: signature,
        );
        if (status.isSettled) return _fromStatus(orderId, status);
      } catch (e) {
        // Verify failed (offline, 5xx). The webhook still completes the payment, so fall
        // through to polling instead of showing an error.
        debugPrint('verify failed, falling back to polling: $e');
      }
    }
    return _poll(orderId, attempts: 6);
  }

  /// Polls the server for the final state. When the order is still CREATED it also asks the
  /// server to reconcile with Razorpay, which covers a lost or delayed webhook.
  Future<PaymentResult> _poll(
    String orderId, {
    int attempts = 6,
    Duration delay = const Duration(seconds: 2),
  }) async {
    for (var i = 0; i < attempts; i++) {
      try {
        var status = await _repo.getStatus(orderId);
        if (!status.isSettled && status.status == PaymentStatus.created) {
          status = await _repo.reconcile(orderId);
        }
        if (status.isSettled) return _fromStatus(orderId, status);
      } catch (e) {
        debugPrint('payment status poll failed: $e');
      }
      if (i < attempts - 1) await Future<void>.delayed(delay);
    }
    // Not settled yet. Money may be captured; the webhook / server sweeper will finish it.
    return PaymentResult(PaymentResultType.pending,
        orderId: orderId,
        message: 'We are confirming your payment. This can take a few minutes.');
  }

  PaymentResult _fromStatus(String orderId, PaymentStatusResponse status) {
    if (status.activated) {
      return PaymentResult(PaymentResultType.success, orderId: orderId, status: status);
    }
    if (status.status == PaymentStatus.failed) {
      return PaymentResult(PaymentResultType.failed,
          orderId: orderId,
          status: status,
          message: status.failureReason ?? 'Payment failed');
    }
    return PaymentResult(PaymentResultType.pending, orderId: orderId, status: status);
  }

  // ── Idempotency keys ────────────────────────────────────────────────────────

  static const String _keysPref = 'payment_idempotency_keys';

  /// intent -> UUID, persisted so a retry after the app was killed (e.g. a create-order request
  /// that timed out) still reuses the same key instead of creating a second order.
  Future<Map<String, String>> _loadKeys(SharedPreferences prefs) async {
    final raw = prefs.getString(_keysPref);
    if (raw == null || raw.isEmpty) return {};
    try {
      return Map<String, String>.from(jsonDecode(raw) as Map);
    } catch (_) {
      return {};
    }
  }

  Future<String> _keyFor(String intent) async {
    final prefs = await SharedPreferences.getInstance();
    final keys = await _loadKeys(prefs);
    final existing = keys[intent];
    if (existing != null) return existing;
    final created = _uuidV4();
    keys[intent] = created;
    await prefs.setString(_keysPref, jsonEncode(keys));
    return created;
  }

  Future<void> _releaseKey(String intent) async {
    final prefs = await SharedPreferences.getInstance();
    final keys = await _loadKeys(prefs);
    if (keys.remove(intent) != null) {
      await prefs.setString(_keysPref, jsonEncode(keys));
    }
  }

  static String _uuidV4() {
    final rnd = Random.secure();
    final b = List<int>.generate(16, (_) => rnd.nextInt(256));
    b[6] = (b[6] & 0x0f) | 0x40; // version 4
    b[8] = (b[8] & 0x3f) | 0x80; // RFC 4122 variant
    String h(int from, int to) =>
        b.sublist(from, to).map((x) => x.toRadixString(16).padLeft(2, '0')).join();
    return '${h(0, 4)}-${h(4, 6)}-${h(6, 8)}-${h(8, 10)}-${h(10, 16)}';
  }

  // ── Pending order marker ────────────────────────────────────────────────────

  static const String _pendingIntentKey = 'pending_payment_intent';

  Future<void> _setPendingOrder(String orderId, String intent) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_pendingOrderKey, orderId);
    await prefs.setString(_pendingIntentKey, intent);
  }

  Future<String?> _getPendingOrder() async =>
      (await SharedPreferences.getInstance()).getString(_pendingOrderKey);

  Future<void> _clearPendingOrder() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_pendingOrderKey);
    await prefs.remove(_pendingIntentKey);
  }
}

enum _CheckoutKind { success, error, externalWallet }

class _CheckoutOutcome {
  final _CheckoutKind kind;
  final String? orderId;
  final String? paymentId;
  final String? signature;
  final int? code;
  final String? message;

  const _CheckoutOutcome.success({this.orderId, this.paymentId, this.signature})
      : kind = _CheckoutKind.success,
        code = null,
        message = null;

  const _CheckoutOutcome.error({this.code, this.message})
      : kind = _CheckoutKind.error,
        orderId = null,
        paymentId = null,
        signature = null;

  const _CheckoutOutcome.externalWallet()
      : kind = _CheckoutKind.externalWallet,
        orderId = null,
        paymentId = null,
        signature = null,
        code = null,
        message = null;
}
