import 'package:flutter/material.dart';
import 'package:opennutritracker/core/domain/entity/intake_type_entity.dart';
import 'package:opennutritracker/generated/l10n.dart';

class CopyYesterdayDialog extends StatefulWidget {
  const CopyYesterdayDialog({super.key});

  @override
  State<CopyYesterdayDialog> createState() => _CopyYesterdayDialogState();
}

class _CopyYesterdayDialogState extends State<CopyYesterdayDialog> {
  final _selected = IntakeTypeEntity.values.toSet();

  @override
  Widget build(BuildContext context) {
    final allSelected = _selected.length == IntakeTypeEntity.values.length;
    return AlertDialog(
      title: Text(S.of(context).copyYesterdayLabel),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Semantics(
              identifier: 'copy-yesterday-all-meals',
              child: CheckboxListTile(
                value: allSelected,
                title: Text(S.of(context).allMealsLabel),
                onChanged: (selected) => setState(() {
                  _selected.clear();
                  if (selected ?? false) {
                    _selected.addAll(IntakeTypeEntity.values);
                  }
                }),
              ),
            ),
            for (final type in IntakeTypeEntity.values)
              Semantics(
                identifier: 'copy-yesterday-${type.name}',
                child: CheckboxListTile(
                  value: _selected.contains(type),
                  title: Text(_label(context, type)),
                  onChanged: (selected) => setState(() {
                    if (selected ?? false) {
                      _selected.add(type);
                    } else {
                      _selected.remove(type);
                    }
                  }),
                ),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(S.of(context).dialogCancelLabel),
        ),
        Semantics(
          identifier: 'copy-yesterday-confirm',
          child: FilledButton(
            onPressed: _selected.isEmpty
                ? null
                : () => Navigator.pop(context, Set.of(_selected)),
            child: Text(S.of(context).copyActionLabel),
          ),
        ),
      ],
    );
  }

  String _label(BuildContext context, IntakeTypeEntity type) => switch (type) {
    IntakeTypeEntity.breakfast => S.of(context).breakfastLabel,
    IntakeTypeEntity.lunch => S.of(context).lunchLabel,
    IntakeTypeEntity.dinner => S.of(context).dinnerLabel,
    IntakeTypeEntity.snack => S.of(context).snackLabel,
  };
}
