import 'package:auto_size_text/auto_size_text.dart';
import 'package:flutter/material.dart';
import 'package:opennutritracker/features/training/domain/training_catalog.dart';
import 'package:opennutritracker/features/training/domain/training_models.dart';
import 'package:opennutritracker/generated/l10n.dart';
import 'muscle_map.dart';

Future<List<TrainingExercise>?> showTrainingExercisePicker(
  BuildContext context,
  List<TrainingExercise> exercises, {
  bool multiple = false,
  String? title,
}) => Navigator.of(context).push<List<TrainingExercise>>(
  MaterialPageRoute(
    builder: (_) => Scaffold(
      appBar: AppBar(title: Text(title ?? S.of(context).trainingAddExercise)),
      body: TrainingExerciseCatalog(
        exercises: exercises,
        choosing: true,
        multiple: multiple,
      ),
    ),
  ),
);

class TrainingExerciseCatalog extends StatefulWidget {
  const TrainingExerciseCatalog({
    super.key,
    required this.exercises,
    this.choosing = false,
    this.multiple = false,
    this.onCreate,
  });
  final List<TrainingExercise> exercises;
  final bool choosing, multiple;
  final VoidCallback? onCreate;
  @override
  State<TrainingExerciseCatalog> createState() =>
      _TrainingExerciseCatalogState();
}

class _TrainingExerciseCatalogState extends State<TrainingExerciseCatalog> {
  String query = '';
  MuscleGroup? muscle;
  String? equipment;
  final selected = <String, TrainingExercise>{};
  @override
  Widget build(BuildContext context) {
    final s = S.of(context),
        locale = Localizations.localeOf(context).languageCode;
    final all =
        widget.exercises
            .map((e) => TrainingCatalog.localized(e, locale))
            .toList()
          ..sort(
            (a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()),
          );
    final visible = all
        .where(
          (e) =>
              (muscle == null || e.muscles.containsKey(muscle)) &&
              (equipment == null || e.equipment == equipment) &&
              ('${e.name} ${e.equipment} ${TrainingCatalog.equipmentLabel(e.equipment, locale)}')
                  .toLowerCase()
                  .contains(query.toLowerCase()),
        )
        .toList();
    final equipments = all.map((e) => e.equipment).toSet().toList()..sort();
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
          child: Semantics(
            identifier: 'training-catalog-search',
            child: TextField(
              decoration: InputDecoration(
                hintText: s.searchLabel,
                prefixIcon: const Icon(Icons.search),
                border: const OutlineInputBorder(),
              ),
              onChanged: (v) => setState(() => query = v),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(
            children: [
              Expanded(
                child: Semantics(
                  identifier: 'training-catalog-muscle',
                  child: DropdownButton<MuscleGroup?>(
                    value: muscle,
                    isExpanded: true,
                    hint: Text(s.trainingAllMuscles),
                    items: [
                      DropdownMenuItem(
                        value: null,
                        child: Text(s.trainingAllMuscles),
                      ),
                      for (final m in MuscleGroup.values)
                        DropdownMenuItem(
                          value: m,
                          child: Text(
                            trainingMuscleLabel(s, m),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                    ],
                    onChanged: (v) => setState(() => muscle = v),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Semantics(
                  identifier: 'training-catalog-equipment',
                  child: DropdownButton<String?>(
                    value: equipment,
                    isExpanded: true,
                    hint: Text(s.trainingAllEquipment),
                    items: [
                      DropdownMenuItem(
                        value: null,
                        child: Text(s.trainingAllEquipment),
                      ),
                      for (final e in equipments)
                        DropdownMenuItem(
                          value: e,
                          child: Text(
                            TrainingCatalog.equipmentLabel(e, locale),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                    ],
                    onChanged: (v) => setState(() => equipment = v),
                  ),
                ),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  '${visible.length} · ${s.trainingExerciseLibrary}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
              if (widget.onCreate != null)
                Semantics(
                  identifier: 'training-custom-exercise',
                  child: TextButton.icon(
                    onPressed: widget.onCreate,
                    icon: const Icon(Icons.add),
                    label: Text(s.trainingNewExercise),
                  ),
                ),
            ],
          ),
        ),
        Expanded(
          child: Semantics(
            identifier: 'training-exercise-results',
            child: visible.isEmpty
                ? Center(child: Text(s.trainingNoExerciseResults))
                : ListView.builder(
                    itemCount: visible.length,
                    itemBuilder: (context, index) {
                      final e = visible[index],
                          checked = selected.containsKey(visible[index].id);
                      return ListTile(
                        selected: checked,
                        leading: CircleAvatar(
                          child: Icon(
                            checked ? Icons.check : Icons.fitness_center,
                          ),
                        ),
                        title: AutoSizeText(
                          e.name,
                          maxLines: 2,
                          minFontSize: 13,
                          overflow: TextOverflow.ellipsis,
                        ),
                        subtitle: Text(
                          [
                            TrainingCatalog.equipmentLabel(e.equipment, locale),
                            e.muscles.entries
                                .where((m) => m.value >= .75)
                                .map((m) => trainingMuscleLabel(s, m.key))
                                .join(', '),
                          ].where((v) => v.isNotEmpty).join(' · '),
                        ),
                        trailing: IconButton(
                          tooltip: s.trainingInstructions,
                          onPressed: () => showTrainingExerciseInfo(context, e),
                          icon: const Icon(Icons.info_outline),
                        ),
                        onTap: () {
                          if (!widget.choosing) {
                            showTrainingExerciseInfo(context, e);
                            return;
                          }
                          if (!widget.multiple) {
                            Navigator.pop(context, [e]);
                            return;
                          }
                          setState(() {
                            if (checked) {
                              selected.remove(e.id);
                            } else {
                              selected[e.id] = e;
                            }
                          });
                        },
                      );
                    },
                  ),
          ),
        ),
        if (widget.choosing && widget.multiple)
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: SizedBox(
                width: double.infinity,
                child: Semantics(
                  identifier: 'training-catalog-add-selected',
                  child: FilledButton.icon(
                    onPressed: selected.isEmpty
                        ? null
                        : () =>
                              Navigator.pop(context, selected.values.toList()),
                    icon: const Icon(Icons.add),
                    label: Text(
                      '${s.trainingAddExercise} (${selected.length})',
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

Future<void> showTrainingExerciseInfo(
  BuildContext context,
  TrainingExercise exercise,
) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  showDragHandle: true,
  builder: (context) => DraggableScrollableSheet(
    expand: false,
    initialChildSize: .7,
    builder: (context, scroll) => ListView(
      controller: scroll,
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 32),
      children: [
        Text(exercise.name, style: Theme.of(context).textTheme.headlineSmall),
        const SizedBox(height: 12),
        Text(
          TrainingCatalog.equipmentLabel(
            exercise.equipment,
            Localizations.localeOf(context).languageCode,
          ),
        ),
        const SizedBox(height: 16),
        Text(
          exercise.instructions.isEmpty
              ? S.of(context).trainingNoInstructions
              : exercise.instructions,
        ),
        if (exercise.attribution case final a?) ...[
          const Divider(height: 32),
          Text(
            S.of(context).trainingCatalogAttribution,
            style: Theme.of(context).textTheme.titleSmall,
          ),
          SelectableText(
            'OpenExerciseDB / wger\n${a.author} · ${a.license}\n'
            '${a.translationAuthor} · ${a.translationLicense}\n${a.sourceUrl}',
          ),
          Semantics(
            identifier: 'training-exercise-licenses',
            child: TextButton(
              onPressed: () => showLicensePage(context: context),
              child: Text(S.of(context).trainingCatalogLicenses),
            ),
          ),
        ],
      ],
    ),
  ),
);
