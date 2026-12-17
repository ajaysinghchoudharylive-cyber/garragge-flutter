import 'package:carsbuzz/services/account_features_api.dart';
import 'package:flutter/material.dart';

class OrdersScreen extends StatefulWidget {
  const OrdersScreen({super.key});

  @override
  State<OrdersScreen> createState() => _OrdersScreenState();
}

class _OrdersScreenState extends State<OrdersScreen> {
  bool _loading = true;
  bool _error = false;
  List<Map<String, dynamic>> _orders = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() { _loading = true; _error = false; });
    try {
      final orders = await AccountFeaturesApi.orders();
      if (mounted) setState(() { _orders = orders; _loading = false; });
    } catch (_) {
      if (mounted) setState(() { _error = true; _loading = false; });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Payment history')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error
              ? Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
                  const Text('Could not load payment history.'),
                  TextButton(onPressed: _load, child: const Text('Retry')),
                ]))
              : RefreshIndicator(
                  onRefresh: _load,
                  child: ListView(
                    padding: const EdgeInsets.all(16),
                    children: [
                      if (_orders.isEmpty)
                        const Padding(
                          padding: EdgeInsets.only(top: 80),
                          child: Center(child: Text('No payment orders yet.')),
                        ),
                      for (final order in _orders)
                        Card(child: ListTile(
                          title: Text(order['planName']?.toString() ?? 'Order'),
                          subtitle: Text([
                            'Status: ${order['status'] ?? 'Unknown'}',
                            'Order: ${order['orderId'] ?? 'Unknown'}',
                            if (order['paymentId'] != null) 'Payment: ${order['paymentId']}',
                            if (order['createdAt'] != null) '${order['createdAt']}',
                            if (order['failureReason'] != null) '${order['failureReason']}',
                          ].join('\n')),
                          isThreeLine: true,
                          trailing: Text('₹${order['amountRupees'] ?? '—'}'),
                        )),
                    ],
                  ),
                ),
    );
  }
}
