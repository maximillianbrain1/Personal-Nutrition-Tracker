import 'package:flutter/material.dart';
import 'package:opennutritracker/core/ai/apple_intelligence_service.dart';
import 'package:opennutritracker/generated/l10n.dart';

class AppleIntelligenceSettingsScreen extends StatefulWidget {
  final AppleIntelligenceService service;
  const AppleIntelligenceSettingsScreen({super.key, required this.service});
  @override
  State<AppleIntelligenceSettingsScreen> createState() =>
      _AppleIntelligenceSettingsScreenState();
}

class _AppleIntelligenceSettingsScreenState
    extends State<AppleIntelligenceSettingsScreen> {
  bool _enabled = false;
  bool _loading = true;
  AppleIntelligenceAvailability _availability =
      AppleIntelligenceAvailability.unsupported;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _refresh() async {
    final availability = await widget.service.availability();
    final enabled = await widget.service.isEnabled();
    if (mounted) {
      setState(() {
        _availability = availability;
        _enabled = enabled;
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final status = switch (_availability) {
      AppleIntelligenceAvailability.available => s.appleAssistReady,
      AppleIntelligenceAvailability.notEnabled => s.appleAssistEnableSystem,
      AppleIntelligenceAvailability.modelNotReady =>
        s.appleAssistModelPreparing,
      _ => s.appleAssistUnsupported,
    };
    return Scaffold(
      appBar: AppBar(title: const Text('Apple Intelligence')),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Text(s.appleAssistPrivacy),
          const SizedBox(height: 16),
          Text(status),
          if (_loading)
            const Center(child: CircularProgressIndicator())
          else
            Semantics(
              identifier: 'apple-assist-enabled',
              child: SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(s.appleAssistUse),
                value: _enabled,
                onChanged:
                    _availability == AppleIntelligenceAvailability.available ||
                        _enabled
                    ? (value) async {
                        setState(() => _loading = true);
                        try {
                          await widget.service.setEnabled(value);
                        } finally {
                          await _refresh();
                        }
                      }
                    : null,
              ),
            ),
          Semantics(
            identifier: 'apple-assist-refresh',
            child: TextButton(
              onPressed: _loading ? null : _refresh,
              child: Text(s.appleAssistRefresh),
            ),
          ),
        ],
      ),
    );
  }
}
