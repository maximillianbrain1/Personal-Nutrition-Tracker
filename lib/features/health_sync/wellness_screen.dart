import 'package:opennutritracker/features/health_sync/wellness_dashboard.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/features/health_sync/wellness_repository.dart';
import 'package:opennutritracker/features/settings/presentation/widgets/health_sync_screen.dart';
import 'package:opennutritracker/generated/l10n.dart';

class WellnessScreen extends StatefulWidget {
  const WellnessScreen({super.key});
  @override
  State<WellnessScreen> createState() => _WellnessScreenState();
}

class _WellnessScreenState extends State<WellnessScreen> {
  late final _repository = locator<WellnessRepository>();
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _repository.db.addListener(_profileChanged);
  }

  @override
  void dispose() {
    _repository.db.removeListener(_profileChanged);
    super.dispose();
  }

  void _profileChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _run(
    Future<void> Function() action, {
    bool exporting = false,
  }) async {
    final profile = _repository.db.activeProfileId;
    setState(() => _busy = true);
    try {
      await action();
    } catch (_) {
      if (mounted && profile == _repository.db.activeProfileId) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              exporting
                  ? S.of(context).wellnessExportError
                  : S
                        .of(context)
                        .healthSyncPermissionDeniedLabel(healthPlatformName),
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _enable(bool enabled) async {
    final profile = _repository.db.activeProfileId;
    if (!enabled) {
      await _repository.setEnabled(false);
      return;
    }
    final s = S.of(context);
    final accepted = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        scrollable: true,
        title: Text(s.wellnessTitle),
        content: Text(s.wellnessDisclosure),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(s.dialogCancelLabel),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(s.healthSyncDisclosureContinueAction),
          ),
        ],
      ),
    );
    if (accepted != true || profile != _repository.db.activeProfileId) return;
    if (!await _repository.service.requestAccess()) {
      throw StateError('Health access was not granted');
    }
    if (profile != _repository.db.activeProfileId) return;
    await _repository.setEnabled(true);
    await _repository.sync(force: true);
  }

  Future<void> _exportDomain(String domain, bool enabled) async {
    final profile = _repository.db.activeProfileId;
    final domains = (_repository.state['exportDomains'] as List? ?? [])
        .cast<String>()
        .toSet();
    if (enabled) {
      final s = S.of(context);
      final accepted = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          scrollable: true,
          title: Text(s.wellnessExport),
          content: Text(s.wellnessExportDisclosure),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text(s.dialogCancelLabel),
            ),
            TextButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(s.healthSyncDisclosureContinueAction),
            ),
          ],
        ),
      );
      if (accepted != true || profile != _repository.db.activeProfileId) return;
      domains.add(domain);
      if (!await _repository.exporter.requestAccess(domains.toList())) {
        throw StateError('Export permission denied');
      }
    } else {
      domains.remove(domain);
    }
    if (profile != _repository.db.activeProfileId) return;
    await _repository.exporter.setDomains(domains.toList());
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final days = _repository.days;
    final syncedAt = DateTime.tryParse(
      _repository.state['syncedAt'] as String? ?? '',
    );
    final locale = Localizations.localeOf(context).toLanguageTag();
    return Scaffold(
      appBar: AppBar(title: Text(s.wellnessTitle)),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Semantics(
            identifier: 'wellness-open-dashboard',
            child: ListTile(
              leading: const Icon(Icons.monitor_heart_outlined),
              title: Text(s.wellnessDashboard),
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => const WellnessDashboardScreen(),
                ),
              ),
            ),
          ),
          Text(s.wellnessSetup),
          Semantics(
            identifier: 'wellness-enable',
            child: SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(s.wellnessEnable),
              value: _repository.enabled,
              onChanged: _busy ? null : (value) => _run(() => _enable(value)),
            ),
          ),
          Semantics(
            identifier: 'wellness-sync-now',
            child: ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.sync),
              title: Text(s.healthSyncImportNowLabel),
              subtitle: Text(
                syncedAt == null
                    ? s.healthSyncNeverImportedLabel
                    : s.healthSyncLastImportLabel(
                        DateFormat.yMMMd(locale).add_Hm().format(syncedAt),
                      ),
              ),
              onTap: _busy || !_repository.enabled
                  ? null
                  : () => _run(() => _repository.sync(force: true)),
            ),
          ),
          if (_busy) const LinearProgressIndicator(),
          if (days.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 24),
              child: Text(s.wellnessEmpty),
            ),
          const Divider(),
          Text(s.wellnessExport, style: Theme.of(context).textTheme.titleLarge),
          Text(s.wellnessExportDisclosure),
          for (final entry in {
            'weight': s.wellnessWeight,
            'water': s.trendsWaterLabel,
            'nutrition': s.nutritionInfoLabel,
            'workout': s.activityLabel,
          }.entries)
            Semantics(
              identifier: 'wellness-export-${entry.key}',
              child: SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(entry.value),
                value: (_repository.state['exportDomains'] as List? ?? [])
                    .contains(entry.key),
                onChanged: _busy
                    ? null
                    : (value) => _run(() => _exportDomain(entry.key, value)),
              ),
            ),
          Semantics(
            identifier: 'wellness-export-now',
            child: ListTile(
              leading: const Icon(Icons.upload_outlined),
              title: Text(s.wellnessExportNow),
              subtitle: _repository.state['exportedAt'] == null
                  ? null
                  : Text(
                      s.wellnessLastExport(
                        DateFormat.yMMMd(locale).add_Hm().format(
                          DateTime.parse(
                            _repository.state['exportedAt'] as String,
                          ),
                        ),
                      ),
                    ),
              onTap:
                  _busy ||
                      (_repository.state['exportDomains'] as List? ?? [])
                          .isEmpty
                  ? null
                  : () => _run(_repository.exporter.exportNow, exporting: true),
            ),
          ),
          const Divider(),
          Semantics(
            identifier: 'wellness-clear',
            child: TextButton(
              onPressed: _busy ? null : () => _run(_repository.clear),
              child: Text(s.wellnessClear),
            ),
          ),
        ],
      ),
    );
  }
}
