part of '../../main.dart';

extension InterfaceLanguage on AppState {
  String get city => me?['city'] ?? 'Abidjan';
  List<String> get serviceAreas =>
      List<String>.from(me?['areas'] ?? const ['Cocody', 'Angré']);
  String tr(String fr, String en) => english ? en : fr;
  Widget languageChoice() => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Wrap(
        spacing: 6,
        runSpacing: 6,
        children: [
          for (final option in const [false, true])
            ChoiceChip(
              label: Text(option ? 'English' : 'Français'),
              selected: english == option,
              onSelected: (_) => change(() => english = option),
            ),
        ],
      ),
      if (english)
        txt(
          'English preview. Some screens and service messages remain in French.',
          13,
          muted,
        ),
    ],
  );
}
