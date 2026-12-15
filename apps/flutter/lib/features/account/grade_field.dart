import 'package:flutter/material.dart';

/// Same spelling in the family profile and in the tutor's offer.
class GradeField extends StatelessWidget {
  const GradeField({
    super.key,
    required this.initial,
    required this.onSelected,
  });
  final String initial;
  final ValueChanged<String> onSelected;
  static const levels = {
    'Primaire': ['CP1', 'CP2', 'CE1', 'CE2', 'CM1', 'CM2'],
    'Collège': ['6e', '5e', '4e', '3e'],
    'Lycée': ['2nde', '1re', 'Terminale'],
    'Supérieur': [
      'BTS 1',
      'BTS 2',
      'Licence 1',
      'Licence 2',
      'Licence 3',
      'Master 1',
      'Master 2',
    ],
  };

  @override
  Widget build(BuildContext context) => DropdownButtonFormField<String>(
    isExpanded: true,
    initialValue: initial.isEmpty ? null : initial,
    decoration: const InputDecoration(labelText: 'Niveau scolaire'),
    hint: const Text('Choisir une classe'),
    items: [
      if (initial.isNotEmpty &&
          !levels.values.expand((x) => x).contains(initial))
        DropdownMenuItem(value: initial, child: Text(initial)),
      for (final group in levels.entries) ...[
        DropdownMenuItem(
          enabled: false,
          child: Text(group.key, style: Theme.of(context).textTheme.labelLarge),
        ),
        for (final level in group.value)
          DropdownMenuItem(value: level, child: Text(level)),
      ],
    ],
    onChanged: (value) {
      if (value != null) onSelected(value);
    },
  );
}
