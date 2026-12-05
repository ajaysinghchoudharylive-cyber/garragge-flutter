import 'package:carsbuzz/services/account_features_api.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

class LeadsScreen extends StatefulWidget {
  const LeadsScreen({super.key});

  @override
  State<LeadsScreen> createState() => _LeadsScreenState();
}

class _LeadsScreenState extends State<LeadsScreen> {
  bool _loading = true;
  String? _error;
  bool _enabled = false;
  int _locked = 0;
  List<Map<String, dynamic>> _leads = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final flags = await AccountFeaturesApi.flags();
      if (!flags.leads) {
        if (mounted) setState(() { _enabled = false; _loading = false; });
        return;
      }
      final result = await AccountFeaturesApi.leads();
      final raw = result['leads'];
      if (raw is! List || raw.any((item) => item is! Map)) {
        throw const FormatException('Invalid leads response');
      }
      if (!mounted) return;
      setState(() {
        _enabled = true;
        _leads = raw.map((item) => Map<String, dynamic>.from(item as Map)).toList();
        _locked = (result['lockedCarCount'] as num?)?.toInt() ?? 0;
        _loading = false;
      });
    } catch (_) {
      if (mounted) setState(() { _loading = false; _error = 'Could not load leads. Please try again.'; });
    }
  }

  Future<void> _call(String phone) async {
    try {
      final opened = await launchUrl(Uri(scheme: 'tel', path: phone));
      if (opened) return;
    } catch (_) {
      // The phone app may be unavailable on this device.
    }
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Could not open the phone app.')),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('My Leads')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Text(_error!),
                  TextButton(onPressed: _load, child: const Text('Retry')),
                ]))
              : !_enabled
                  ? const Center(child: Text('Leads are currently unavailable.'))
                  : RefreshIndicator(
                      onRefresh: _load,
                      child: ListView(
                        padding: const EdgeInsets.all(16),
                        children: [
                          if (_locked > 0)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 12),
                              child: Text('Leads are hidden for $_locked of your car ads.'),
                            ),
                          if (_leads.isEmpty)
                            const Padding(
                              padding: EdgeInsets.only(top: 80),
                              child: Center(child: Text('No visible leads yet.')),
                            ),
                          for (final lead in _leads)
                            Card(
                              child: ListTile(
                                title: Text((lead['buyerName']?.toString().trim().isNotEmpty ?? false)
                                    ? lead['buyerName'].toString() : 'Interested buyer'),
                                subtitle: Text([
                                  '${lead['carMake'] ?? ''} ${lead['carModel'] ?? ''}'.trim(),
                                  lead['status']?.toString() ?? '',
                                  lead['contactedAt']?.toString() ?? '',
                                  lead['buyerPhone']?.toString() ?? '',
                                ].where((text) => text.isNotEmpty).join('\n')),
                                isThreeLine: true,
                                trailing: (lead['buyerPhone']?.toString().isNotEmpty ?? false)
                                    ? IconButton(
                                        tooltip: 'Call buyer',
                                        icon: const Icon(Icons.call),
                                        onPressed: () => _call(lead['buyerPhone'].toString()),
                                      )
                                    : null,
                              ),
                            ),
                        ],
                      ),
                    ),
    );
  }
}
