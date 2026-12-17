import 'dart:math';

import 'package:carsbuzz/services/account_features_api.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:razorpay_flutter/razorpay_flutter.dart';

class PlansScreen extends StatefulWidget {
  final String planType;
  final int? carId;

  const PlansScreen({super.key, required this.planType, this.carId});

  @override
  State<PlansScreen> createState() => _PlansScreenState();
}

class _PlansScreenState extends State<PlansScreen> {
  late final Razorpay _razorpay;
  bool _loading = true;
  bool _enabled = false;
  bool _busy = false;
  String? _error;
  String? _city;
  String? _pendingOrderId;
  bool _recurring = false;
  int? _pendingPlanId;
  final Map<int, String> _intentKeys = {};
  List<Map<String, dynamic>> _plans = [];

  @override
  void initState() {
    super.initState();
    _razorpay = Razorpay();
    _razorpay.on(Razorpay.EVENT_PAYMENT_SUCCESS, _paymentSuccess);
    _razorpay.on(Razorpay.EVENT_PAYMENT_ERROR, _paymentError);
    _razorpay.on(Razorpay.EVENT_EXTERNAL_WALLET, _externalWallet);
    _load();
  }

  @override
  void dispose() {
    _razorpay.clear();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() { _loading = true; _error = null; });
    try {
      final flags = await AccountFeaturesApi.flags();
      if (!flags.boost) {
        if (mounted) setState(() { _enabled = false; _loading = false; });
        return;
      }
      final city = await AccountFeaturesApi.city();
      final plans = await AccountFeaturesApi.plans(city);
      if (!mounted) return;
      setState(() {
        _enabled = true;
        _city = city;
        _plans = plans.where((plan) => plan['planType'] == widget.planType).toList();
        _loading = false;
      });
    } catch (_) {
      if (mounted) setState(() { _loading = false; _error = 'Could not load plans. Please try again.'; });
    }
  }

  String _newIntentKey() {
    final random = Random.secure();
    return 'flutter-${DateTime.now().millisecondsSinceEpoch}-${List.generate(16, (_) => random.nextInt(16).toRadixString(16)).join()}';
  }

  String _requiredString(Map<String, dynamic> data, String key) {
    final value = data[key];
    if (value is! String || value.isEmpty) throw FormatException('Missing $key');
    return value;
  }

  Future<void> _choose(Map<String, dynamic> plan) async {
    if (_busy) return;
    final planId = (plan['planId'] as num?)?.toInt();
    if (planId == null || planId <= 0 ||
        (widget.planType == 'single_car' && (widget.carId == null || widget.carId! <= 0))) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Invalid plan or car selection.')));
      return;
    }
    if (plan['recurring'] == true) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Auto-renewing subscription'),
          content: const Text(
            'This subscription renews automatically until cancelled. Review the amount and '
            'schedule in Razorpay before authorizing. You can cancel auto-renewal from '
            'Manage subscriptions.',
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Back')),
            TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('Continue')),
          ],
        ),
      );
      if (confirmed != true || !mounted || _busy) return;
    }
    setState(() { _busy = true; _pendingPlanId = planId; });
    try {
      final flags = await AccountFeaturesApi.flags();
      if (!flags.boost) {
        if (mounted) setState(() => _enabled = false);
        throw StateError('Purchases are currently unavailable.');
      }
      _recurring = plan['recurring'] == true;
      if (_recurring && widget.planType != 'dealer') {
        throw StateError('This recurring plan is not available for purchase here.');
      }
      final details = _recurring
          ? await AccountFeaturesApi.subscribe(planId, _city)
          : await AccountFeaturesApi.createOrder(
              planId, widget.carId, _city, _intentKeys.putIfAbsent(planId, _newIntentKey));
      final key = _requiredString(details, 'keyId');
      final id = _requiredString(details, _recurring ? 'subscriptionId' : 'orderId');
      if ((flags.boostTestMode && !key.startsWith('rzp_test_')) ||
          (!flags.boostTestMode && !key.startsWith('rzp_live_'))) {
        throw StateError(_recurring
            ? 'Payment mode does not match server settings. Check Manage subscriptions for a pending mandate.'
            : 'Payment mode does not match server settings. Please contact support.');
      }
      final amount = details['amount'];
      if (!_recurring && (amount is! num || amount <= 0)) {
        throw const FormatException('Invalid payment amount');
      }
      _pendingOrderId = _recurring ? null : id;
      if (!mounted) return;
      _razorpay.open({
        'key': key,
        'name': 'Carsbuzz Technologies(OPC) Private Limited',
        'description': plan['planName']?.toString() ?? 'Car plan',
        if (_recurring) 'subscription_id': id else 'order_id': id,
        if (_recurring) 'recurring': true,
        if (!_recurring) 'amount': amount,
        if (!_recurring) 'currency': details['currency'] ?? 'INR',
      });
    } catch (error) {
      if (!mounted) return;
      setState(() => _busy = false);
      final message = error is StateError
          ? error.message
          : error is DioException && error.response?.data is Map
              ? (error.response!.data['error']?.toString() ?? 'Could not start payment. Please try again.')
              : 'Could not start payment. Please try again.';
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
    }
  }

  Future<void> _paymentSuccess(PaymentSuccessResponse response) async {
    if (!mounted) return;
    setState(() => _busy = true);
    final orderId = response.orderId ?? _pendingOrderId;
    final paymentId = response.paymentId;
    final signature = response.signature;
    String message;
    if (_recurring || orderId == null || paymentId == null || signature == null ||
        orderId.isEmpty || paymentId.isEmpty || signature.isEmpty) {
      message = 'Payment authorization received. Check subscriptions or payment history for confirmation.';
    } else {
      try {
        final activated = await AccountFeaturesApi.verify(orderId, paymentId, signature);
        message = activated
            ? 'Payment verified and plan activated.'
            : 'Payment received; activation is pending. Check payment history.';
      } catch (_) {
        message = 'Payment could not be confirmed yet. Check payment history before retrying.';
      }
    }
    if (!mounted) return;
    if (_pendingPlanId != null) _intentKeys.remove(_pendingPlanId);
    setState(() { _busy = false; _pendingOrderId = null; });
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  void _paymentError(PaymentFailureResponse response) {
    if (!mounted) return;
    if (_pendingPlanId != null) _intentKeys.remove(_pendingPlanId);
    setState(() { _busy = false; _pendingOrderId = null; });
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(response.code == Razorpay.PAYMENT_CANCELLED
          ? (_recurring ? 'Payment cancelled. Check Manage subscriptions for a pending mandate.' : 'Payment cancelled.')
          : 'Payment was not completed. Check payment history and subscriptions before retrying.'),
    ));
  }

  void _externalWallet(ExternalWalletResponse response) {
    if (!mounted) return;
    setState(() => _busy = false);
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Check payment history before retrying.')),
    );
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !_busy,
      child: Scaffold(
        appBar: AppBar(title: Text(widget.planType == 'single_car' ? 'Boost your ad' : 'Plans')),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : _error != null
                ? Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
                    Text(_error!),
                    TextButton(onPressed: _load, child: const Text('Retry')),
                  ]))
                : !_enabled
                    ? const Center(child: Text('Purchases are currently unavailable.'))
                    : RefreshIndicator(
                        onRefresh: _load,
                        child: ListView(
                          padding: const EdgeInsets.all(16),
                          children: [
                            if (_plans.isEmpty)
                              const Padding(
                                padding: EdgeInsets.only(top: 80),
                                child: Center(child: Text('No plans are available.')),
                              ),
                            for (final plan in _plans)
                              Card(child: ListTile(
                                title: Text(plan['planName']?.toString() ?? 'Plan'),
                                subtitle: Text([
                                  if (plan['description'] != null) '${plan['description']}',
                                  if (plan['durationDays'] != null) '${plan['durationDays']} days',
                                  if (plan['recurring'] == true) 'Auto-renewing subscription',
                                  if ((plan['trialDays'] as num?) != null && (plan['trialDays'] as num) > 0)
                                    '${plan['trialDays']} day trial',
                                  '₹${plan['price'] ?? plan['basePrice'] ?? '—'}',
                                ].join('\n')),
                                isThreeLine: true,
                                trailing: FilledButton(
                                  onPressed: _busy ? null : () => _choose(plan),
                                  child: Text(_busy && _pendingPlanId == plan['planId']
                                      ? 'Please wait' : 'Choose'),
                                ),
                              )),
                          ],
                        ),
                      ),
      ),
    );
  }
}
