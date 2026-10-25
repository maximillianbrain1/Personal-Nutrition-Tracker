import 'dart:convert';

import 'package:auto_size_text/auto_size_text.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:opennutritracker/core/data/repository/recipe_repository.dart';
import 'package:opennutritracker/core/domain/usecase/compute_recipe_nutrition_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/save_recipe_usecase.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/features/training/data/training_repository.dart';
import 'package:opennutritracker/generated/l10n.dart';
import '../data/household_draft_store.dart';
import '../domain/household_draft.dart';
import '../domain/household_template.dart';

/// Local household library and explicit manual transfer while CloudKit access
/// is unavailable. No account, network, upload or invitation calls.
class HouseholdLibraryScreen extends StatefulWidget {
  const HouseholdLibraryScreen({
    super.key,
    this.store,
    this.recipes,
    this.training,
  });
  final HouseholdDraftStore? store;
  final RecipeRepository? recipes;
  final TrainingRepository? training;
  @override
  State<HouseholdLibraryScreen> createState() => _HouseholdLibraryScreenState();
}

class _HouseholdLibraryScreenState extends State<HouseholdLibraryScreen> {
  late final store = widget.store ?? locator<HouseholdDraftStore>();
  late final recipes = widget.recipes ?? locator<RecipeRepository>();
  late final training = widget.training ?? locator<TrainingRepository>();
  HouseholdDraft? draft;
  bool busy = true;
  String? error;

  @override
  void initState() {
    super.initState();
    _run(() async {
      draft = store.read();
      await training.load();
      if (training.error != null) throw StateError('Training unavailable');
    });
  }

  Future<void> _run(Future<void> Function() action) async {
    if (mounted) {
      setState(() {
        busy = true;
        error = null;
      });
    }
    try {
      await action();
    } catch (_) {
      if (mounted) error = S.of(context).householdLibraryError;
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final items = draft?.templates ?? const <HouseholdTemplate>[];
    return Scaffold(
      appBar: AppBar(title: Text(s.householdLibraryTitle)),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(s.householdLibraryOffline),
          const SizedBox(height: 12),
          Text(s.householdLibraryPrivacy),
          if (busy) const LinearProgressIndicator(),
          if (error != null)
            Text(
              error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              Semantics(
                identifier: 'household-library-add-recipe',
                child: OutlinedButton.icon(
                  onPressed: busy ? null : () => _choose(true),
                  icon: const Icon(Icons.restaurant_menu),
                  label: Text(s.recipesLabel),
                ),
              ),
              Semantics(
                identifier: 'household-library-add-routine',
                child: OutlinedButton.icon(
                  onPressed: busy ? null : () => _choose(false),
                  icon: const Icon(Icons.fitness_center),
                  label: Text(s.trainingRoutines),
                ),
              ),
              Semantics(
                identifier: 'household-library-import',
                child: OutlinedButton.icon(
                  onPressed: busy ? null : _import,
                  icon: const Icon(Icons.input),
                  label: Text(s.householdImportTemplate),
                ),
              ),
            ],
          ),
          if (items.isEmpty)
            Padding(
              padding: const EdgeInsets.all(24),
              child: Text(s.householdLibraryEmpty),
            ),
          for (final item in items)
            Semantics(
              identifier: 'household-library-item-${item.id}',
              child: Card(
                child: ListTile(
                  title: AutoSizeText(
                    item.title,
                    maxLines: 1,
                    minFontSize: 12,
                    overflow: TextOverflow.ellipsis,
                  ),
                  subtitle: Text(
                    item.kind == HouseholdTemplateKind.recipe
                        ? s.recipesLabel
                        : s.trainingRoutines,
                  ),
                  onTap: busy ? null : () => _review(item, adding: false),
                  trailing: Semantics(
                    identifier: 'household-library-remove-${item.id}',
                    child: IconButton(
                      tooltip: s.dialogDeleteLabel,
                      onPressed: busy
                          ? null
                          : () => _run(() async {
                              final current = draft!;
                              draft = await store.removeTemplate(
                                localOwnerId: current.localOwnerId,
                                id: item.id,
                              );
                            }),
                      icon: const Icon(Icons.delete_outline),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Future<void> _choose(bool recipe) async {
    final candidates = recipe
        ? recipes
              .getAllRecipes()
              .where((e) => !e.hasPendingIngredients)
              .map((e) => (e.name, () => HouseholdTemplate.fromRecipe(e)))
              .toList()
        : training.routines
              .map((e) => (e.name, () => HouseholdTemplate.fromRoutine(e)))
              .toList();
    final selected = await showDialog<HouseholdTemplate Function()>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(
          recipe ? S.of(context).recipesLabel : S.of(context).trainingRoutines,
        ),
        content: SizedBox(
          width: 440,
          height: 360,
          child: candidates.isEmpty
              ? Text(S.of(context).householdLibraryEmpty)
              : Semantics(
                  identifier: 'household-library-picker',
                  child: ListView.builder(
                    itemCount: candidates.length,
                    itemBuilder: (context, i) => ListTile(
                      title: Text(
                        candidates[i].$1,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      onTap: () => Navigator.pop(context, candidates[i].$2),
                    ),
                  ),
                ),
        ),
      ),
    );
    if (selected == null || !mounted) return;
    try {
      await _review(selected(), adding: true);
    } catch (_) {
      if (mounted) setState(() => error = S.of(context).householdLibraryError);
    }
  }

  Future<void> _review(HouseholdTemplate item, {required bool adding}) async {
    final s = S.of(context);
    final content = item.toJson()['content'] as Map;
    final action = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(item.title),
        content: SizedBox(
          width: 440,
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(s.householdLibraryPrivacy),
                const SizedBox(height: 16),
                if (item.kind == HouseholdTemplateKind.recipe) ...[
                  Text(
                    '${s.recipeTotalWeightLabel}: ${content['batchWeightG']}',
                  ),
                  for (final i in content['ingredients'] as List)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(i['name'] as String),
                      subtitle: Text(
                        '${i['amount']} ${i['unit']} · ${i['grams']} g',
                      ),
                    ),
                ] else ...[
                  for (final e in content['exercises'] as List) ...[
                    Text(
                      e['name'] as String,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    for (final set in e['sets'] as List)
                      Text(
                        '${set['targetRepsMin'] ?? '—'}–${set['targetRepsMax'] ?? '—'} ${s.trainingReps} · ${set['restSeconds']} s',
                      ),
                  ],
                ],
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(s.dialogCloseLabel),
          ),
          if (!adding)
            Semantics(
              identifier: 'household-library-copy-code',
              child: TextButton(
                onPressed: () => Navigator.pop(context, 'copy'),
                child: Text(s.householdCopyTemplate),
              ),
            ),
          Semantics(
            identifier: 'household-library-confirm',
            child: FilledButton(
              onPressed: () => Navigator.pop(context, adding ? 'add' : 'use'),
              child: Text(
                adding ? s.householdLibraryAdd : s.householdLibraryUseCopy,
              ),
            ),
          ),
        ],
      ),
    );
    if (action == null || !mounted) return;
    await _run(() async {
      if (action == 'add') {
        final current = draft ?? await store.create();
        draft = await store.addTemplate(
          localOwnerId: current.localOwnerId,
          template: item,
        );
      } else if (action == 'copy') {
        await Clipboard.setData(ClipboardData(text: jsonEncode(item.toJson())));
      } else if (item.kind == HouseholdTemplateKind.recipe) {
        await SaveRecipeUseCase(
          recipes,
          ComputeRecipeNutritionUseCase(),
        ).save(item.toRecipe(), totalWeightOverridden: true);
      } else {
        await training.saveRoutine(item.toRoutine());
      }
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(S.of(context).householdLibrarySaved)),
        );
      }
    });
  }

  Future<void> _import() async {
    // The field owns its controller through its route lifecycle.
    var input = '';
    final text = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(S.of(context).householdImportTemplate),
        content: Semantics(
          identifier: 'household-library-import-code',
          child: TextField(
            minLines: 4,
            maxLines: 8,
            maxLength: 262144,
            onChanged: (v) => input = v,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(S.of(context).scannerManualEntryCancel),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, input),
            child: Text(S.of(context).importAction),
          ),
        ],
      ),
    );
    if (text == null || !mounted) return;
    try {
      if (utf8.encode(text).length > 256 * 1024) {
        throw const FormatException('Template too large');
      }
      final item = HouseholdTemplate.fromJson(
        Map<String, dynamic>.from(jsonDecode(text) as Map),
      );
      await _review(item, adding: true);
    } catch (_) {
      if (mounted) setState(() => error = S.of(context).householdLibraryError);
    }
  }
}
