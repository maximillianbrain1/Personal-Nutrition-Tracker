import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';
import 'package:opennutritracker/core/utils/hive_db_provider.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/features/training/data/training_repository.dart';
import 'package:opennutritracker/generated/l10n.dart';
import 'training_share.dart';
import 'training_share_importer.dart';

class TrainingShareScreen extends StatefulWidget {
  const TrainingShareScreen({
    super.key,
    this.share,
    this.importing = false,
    this.repository,
    this.db,
    this.shareAction,
  });
  final TrainingShare? share;
  final bool importing;
  final TrainingRepository? repository;
  final HiveDBProvider? db;
  final Future<void> Function(ShareParams)? shareAction;
  @override
  State<TrainingShareScreen> createState() => _TrainingShareScreenState();
}

class _TrainingShareScreenState extends State<TrainingShareScreen> {
  final input = TextEditingController(),
      cardKey = GlobalKey(),
      shareKey = GlobalKey();
  final scroll = ScrollController();
  TrainingShare? share;
  late final HiveDBProvider db;
  late final TrainingShareImporter importer;
  late String profile;
  bool busy = false;
  String? message;
  @override
  void initState() {
    super.initState();
    db = widget.db ?? locator<HiveDBProvider>();
    importer = TrainingShareImporter(
      db,
      widget.repository ?? locator<TrainingRepository>(),
    );
    profile = db.activeProfileId;
    share = widget.share;
  }

  @override
  void dispose() {
    input.dispose();
    scroll.dispose();
    super.dispose();
  }

  void _decode(String text) {
    try {
      final parsed = TrainingShare.decode(text);
      setState(() {
        share = parsed;
        profile = db.activeProfileId;
        message = null;
      });
    } on Exception {
      setState(() => message = S.of(context).shareTrainingInvalid);
    }
  }

  Future<void> _file() async {
    setState(() => busy = true);
    try {
      final picked = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['json'],
        withData: false,
      );
      if (picked == null || !mounted) return;
      final selected = picked.files.single;
      if (selected.size > TrainingShare.maxBytes || selected.path == null) {
        throw const FormatException();
      }
      final file = File(selected.path!);
      if (await file.length() > TrainingShare.maxBytes) {
        throw const FormatException();
      }
      final bytes = await file.readAsBytes();
      if (bytes.length > TrainingShare.maxBytes) throw const FormatException();
      if (mounted) _decode(utf8.decode(bytes, allowMalformed: false));
    } on Exception {
      if (mounted) setState(() => message = S.of(context).shareTrainingInvalid);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _import({bool anotherCopy = false}) async {
    setState(() => busy = true);
    try {
      final result = await importer.import(
        share!,
        profile: profile,
        anotherCopy: anotherCopy,
      );
      if (mounted) {
        setState(
          () => message = result.created
              ? S.of(context).shareTrainingImported
              : S.of(context).shareTrainingDuplicate,
        );
      }
    } on Exception {
      if (mounted) setState(() => message = S.of(context).shareTrainingInvalid);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Rect? _origin() {
    final box = shareKey.currentContext?.findRenderObject() as RenderBox?;
    return box == null ? null : box.localToGlobal(Offset.zero) & box.size;
  }

  Future<void> _send(ShareParams params) async {
    if (!mounted) return;
    if (widget.shareAction != null) {
      await widget.shareAction!(params);
    } else {
      await SharePlus.instance.share(params);
    }
  }

  Future<void> _export(String kind) async {
    setState(() => busy = true);
    try {
      final payload = share!;
      final origin = _origin();
      if (kind == 'link') {
        await _send(
          ShareParams(
            text: payload.portableLink ?? payload.sharingCode,
            sharePositionOrigin: origin,
          ),
        );
      } else if (kind == 'card') {
        scroll.jumpTo(0);
        await WidgetsBinding.instance.endOfFrame;
        final card = cardKey.currentContext;
        if (card == null || !card.mounted) throw const FormatException();
        await Scrollable.ensureVisible(card);
        await WidgetsBinding.instance.endOfFrame;
        final boundary =
            cardKey.currentContext!.findRenderObject()!
                as RenderRepaintBoundary;
        final image = await boundary.toImage(pixelRatio: 2);
        final data = await image.toByteData(format: ui.ImageByteFormat.png);
        image.dispose();
        if (data == null) throw const FormatException();
        await _send(
          ShareParams(
            files: [
              XFile.fromData(data.buffer.asUint8List(), mimeType: 'image/png'),
            ],
            fileNameOverrides: ['breakscale-workout.png'],
            sharePositionOrigin: origin,
          ),
        );
      } else {
        await _send(
          ShareParams(
            files: [
              XFile.fromData(
                utf8.encode(payload.encode()),
                mimeType: 'application/json',
              ),
            ],
            fileNameOverrides: ['breakscale-training.json'],
            sharePositionOrigin: origin,
          ),
        );
      }
    } on Exception {
      if (mounted) setState(() => message = S.of(context).shareTrainingInvalid);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Widget _button(String id, String label, VoidCallback action) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Semantics(
      identifier: id,
      child: OutlinedButton(
        onPressed: busy ? null : action,
        child: Text(label),
      ),
    ),
  );
  @override
  Widget build(BuildContext context) {
    final s = S.of(context), payload = share;
    final routine = payload?.asRoutine();
    return Scaffold(
      appBar: AppBar(title: Text(s.shareTrainingTitle)),
      body: ListView(
        controller: scroll,
        padding: const EdgeInsets.all(20),
        children: [
          Text(s.shareTrainingHelp),
          if (widget.importing && payload == null) ...[
            const SizedBox(height: 16),
            Semantics(
              identifier: 'training-share-input',
              child: TextField(
                controller: input,
                maxLines: 5,
                maxLength: 400000,
                decoration: InputDecoration(labelText: s.pasteCodeLabel),
              ),
            ),
            _button(
              'training-share-preview',
              s.shareTrainingPreview,
              () => _decode(input.text),
            ),
            _button('training-share-read-file', s.shareTrainingFile, _file),
          ],
          if (payload != null && routine != null) ...[
            const SizedBox(height: 16),
            RepaintBoundary(
              key: cardKey,
              child: Container(
                color: Theme.of(context).colorScheme.surface,
                padding: const EdgeInsets.all(20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Breakscale',
                      style: Theme.of(context).textTheme.labelLarge,
                    ),
                    Text(
                      routine.name,
                      style: Theme.of(context).textTheme.headlineSmall,
                    ),
                    const Divider(),
                    for (var i=0;i<routine.exercises.length && i<6;i++)
                      Padding(padding: const EdgeInsets.symmetric(vertical: 8), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(routine.exercises[i].exercise.name, style: Theme.of(context).textTheme.titleMedium),
                        Text('${routine.exercises[i].sets.length} ${s.trainingSets} · ${routine.exercises[i].sets.first.targetRepsMin ?? '—'}–${routine.exercises[i].sets.first.targetRepsMax ?? '—'} ${s.trainingReps}'),
                        if (payload.results != null)
                          for (final result in payload.results![i].where((set)=>set['status']=='completed').take(3)) Text(_result(result)),
                        if (payload.targetLoads?[i].first != null) Text('${payload.targetLoads![i].first} kg'),
                      ])),
                    if (routine.exercises.length > 6)
                      Text(
                        '+ ${routine.exercises.length - 6} ${s.trainingExercises}',
                      ),
                    if (payload.results != null)
                      Text(
                        '${payload.results!.expand((e) => e).where((set) => set['status'] == 'completed').length} ${s.trainingSets} ✓',
                      ),
                  ],
                ),
              ),
            ),
            if (payload.results != null)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Text(s.shareTrainingWorkoutNote),
              ),
            for (var i = 0; i < routine.exercises.length; i++)
              Semantics(
                identifier: 'training-share-exercise-$i',
                child: ExpansionTile(
                  title: Text(routine.exercises[i].exercise.name),
                  children: [
                    for (var j = 0; j < routine.exercises[i].sets.length; j++)
                      ListTile(
                        title: Text(
                          '${j + 1}. ${routine.exercises[i].sets[j].targetRepsMin ?? '—'}–${routine.exercises[i].sets[j].targetRepsMax ?? '—'} ${s.trainingReps}',
                        ),
                        subtitle: Text([
                          '${routine.exercises[i].sets[j].restSeconds} s',
                          if (routine.exercises[i].sets[j].targetLoadKg != null) '${routine.exercises[i].sets[j].targetLoadKg} kg',
                          if (payload.results != null) _result(payload.results![i][j]),
                        ].join(' · ')),
                      ),
                  ],
                ),
              ),
            if (widget.importing) ...[
              _button(
                'training-share-import',
                s.shareTrainingImport,
                () => _import(),
              ),
              _button(
                'training-share-another-copy',
                s.shareTrainingCopy,
                () => _import(anotherCopy: true),
              ),
            ] else ...[
              Container(
                key: shareKey,
                child: _button(
                  'training-share-export-file',
                  s.shareTrainingFile,
                  () => _export('file'),
                ),
              ),
              _button(
                'training-share-export-card',
                s.shareTrainingCard,
                () => _export('card'),
              ),
              _button(
                'training-share-export-link',
                s.shareTrainingLink,
                () => _export('link'),
              ),
              _button(
                'training-share-copy-code',
                s.copyCodeLabel,
                () =>
                    Clipboard.setData(ClipboardData(text: payload.sharingCode)),
              ),
            ],
          ],
          if (busy) const LinearProgressIndicator(),
          if (message != null)
            Semantics(liveRegion: true, child: Text(message!)),
        ],
      ),
    );
  }

  String _result(Map<String, dynamic> set) => [
    if (set['reps'] != null) '${set['reps']} ${S.of(context).trainingReps}',
    if (set['loadKg'] != null) '${set['loadKg']} kg',
    if (set['durationSeconds'] != null) '${set['durationSeconds']} s',
    if (set['distanceMeters'] != null) '${set['distanceMeters']} m',
    if (set['rir'] != null) 'RIR ${set['rir']}',
    if (set['rpe'] != null) 'RPE ${set['rpe']}',
  ].join(' · ');
}
