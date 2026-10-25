import 'dart:async';
import 'package:flutter/material.dart';
import 'package:opennutritracker/core/ai/apple_intelligence_service.dart';
import 'package:opennutritracker/generated/l10n.dart';

/// Returns an uncommitted draft. The feature's existing editor owns saving.
class AppleAssistInputScreen extends StatefulWidget {
  final AppleIntelligenceService service;
  final String task;
  final String title;
  final void Function(Map<String, dynamic>)? validate;
  const AppleAssistInputScreen({
    super.key,
    required this.service,
    required this.task,
    required this.title,
    this.validate,
  });
  @override
  State<AppleAssistInputScreen> createState() => _AppleAssistInputScreenState();
}

class _AppleAssistInputScreenState extends State<AppleAssistInputScreen> {
  final _input = TextEditingController();
  AppleIntelligenceRequest? _request;
  bool _busy = false;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    unawaited(widget.service.prewarm());
  }

  @override
  void dispose() {
    unawaited(_request?.cancel());
    _input.dispose();
    super.dispose();
  }

  Future<void> _read() async {
    if (_input.text.trim().isEmpty) return;
    setState(() {
      _busy = true;
      _failed = false;
    });
    final request = widget.service.request(widget.task, _input.text);
    _request = request;
    try {
      final result = {...await request.result, '_sourceText': _input.text};
      widget.validate?.call(result);
      if (mounted && identical(_request, request)) {
        Navigator.pop(context, {...result, '_sourceText': _input.text});
      }
    } catch (_) {
      if (mounted && identical(_request, request)) {
        setState(() => _failed = true);
      }
    } finally {
      if (mounted && identical(_request, request)) {
        setState(() {
          _busy = false;
          _request = null;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(widget.title)),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Text(s.appleAssistDraftHint),
          const SizedBox(height: 16),
          Semantics(
            identifier: 'apple-assist-description',
            child: TextField(
              controller: _input,
              enabled: !_busy,
              minLines: 5,
              maxLines: 12,
              maxLength: 14000,
              decoration: InputDecoration(
                labelText: s.appleAssistDescribe,
                border: const OutlineInputBorder(),
              ),
            ),
          ),
          if (_failed) Text(s.appleAssistFailed),
          if (_busy) ...[
            const Center(child: CircularProgressIndicator()),
            Semantics(
              identifier: 'apple-assist-cancel',
              child: TextButton(
                onPressed: () {
                  final request = _request;
                  setState(() {
                    _request = null;
                    _busy = false;
                  });
                  unawaited(request?.cancel());
                },
                child: Text(s.dialogCancelLabel),
              ),
            ),
          ] else
            Semantics(
              identifier: 'apple-assist-prepare',
              child: FilledButton.icon(
                onPressed: _read,
                icon: const Icon(Icons.auto_awesome),
                label: Text(s.appleAssistPrepare),
              ),
            ),
        ],
      ),
    );
  }
}
