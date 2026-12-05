import 'package:carsbuzz/services/account_features_api.dart';
import 'package:flutter/material.dart';

class SubscriptionsScreen extends StatefulWidget {
  const SubscriptionsScreen({super.key});

  @override
  State<SubscriptionsScreen> createState() => _SubscriptionsScreenState();
}

class _SubscriptionsScreenState extends State<SubscriptionsScreen> {
  bool _loading = true;
  bool _error = false;
  String? _cancelling;
  List<Map<String, dynamic>> _subscriptions = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() { _loading = true; _error = false; });
    try {
      final subscriptions = await AccountFeaturesApi.subscriptions();
      if (mounted) setState(() { _subscriptions = subscriptions; _loading = false; });
    } catch (_) {
      if (mounted) setState(() { _error = true; _loading = false; });
    }
  }

  Future<void> _cancel(String id) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Cancel auto-renewal?'),
        content: const Text('Your access continues until the current billing period ends.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Keep subscription')),
          TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('Cancel auto-renewal')),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _cancelling = id);
    try {
      await AccountFeaturesApi.cancel(id);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Auto-renewal cancelled.')));
      await _load();
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Could not cancel. Please try again.')));
      }
    } finally {
      if (mounted) setState(() => _cancelling = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Manage subscriptions')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error
              ? Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
                  const Text('Could not load subscriptions.'),
                  TextButton(onPressed: _load, child: const Text('Retry')),
                ]))
              : RefreshIndicator(
                  onRefresh: _load,
                  child: ListView(
                    padding: const EdgeInsets.all(16),
                    children: [
                      if (_subscriptions.isEmpty)
                        const Padding(
                          padding: EdgeInsets.only(top: 80),
                          child: Center(child: Text('No recurring subscriptions.')),
                        ),
                      for (final sub in _subscriptions)
                        Card(child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text(sub['planName']?.toString() ?? 'Subscription',
                                style: Theme.of(context).textTheme.titleMedium),
                            Text('Status: ${sub['status'] ?? 'Unknown'}'),
                            if (sub['currentPeriodEndsAt'] != null)
                              Text('Current period ends: ${sub['currentPeriodEndsAt']}'),
                            if (AccountFeaturesApi.canCancel(sub) && sub['subscriptionId'] != null)
                              TextButton(
                                onPressed: _cancelling == null
                                    ? () => _cancel(sub['subscriptionId'].toString()) : null,
                                child: Text(_cancelling == sub['subscriptionId']
                                    ? 'Cancelling...' : 'Cancel auto-renewal'),
                              ),
                          ]),
                        )),
                    ],
                  ),
                ),
    );
  }
}
