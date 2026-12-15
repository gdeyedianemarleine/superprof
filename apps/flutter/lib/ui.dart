import 'package:flutter/material.dart';

const ink = Color(0xff142d43),
    green = Color(0xff006758),
    mint = Color(0xffd8f3e8),
    paper = Color(0xfff3f7f5),
    line = Color(0xffd9e4e0),
    muted = Color(0xff506574),
    warm = Color(0xffffdfb6);
const gap = SizedBox(width: 8, height: 8),
    space = SizedBox(width: 16, height: 16);
Text txt(
  String t, [
  double size = 15,
  Color color = ink,
  FontWeight weight = FontWeight.w600,
]) => Text(
  t,
  style: TextStyle(
    fontSize: size,
    color: color,
    fontWeight: weight,
    fontVariations: [FontVariation.weight(weight.value.toDouble())],
    height: 1.38,
  ),
);
Text bold(String t, [double s = 16, Color c = ink]) =>
    txt(t, s, c, FontWeight.w800);
String money(dynamic n) =>
    '${n.toString().replaceAllMapped(RegExp(r"(\d)(?=(\d{3})+$)"), (m) => "${m[1]} ")} F';
String two(int x) => x.toString().padLeft(2, '0');
String dateStr(dynamic s) {
  final d = DateTime.parse(s).toUtc();
  return '${two(d.day)}/${two(d.month)} à ${two(d.hour)} h ${two(d.minute)}';
}

Widget panel(
  Widget child, {
  double padding = 20,
  Color color = Colors.white,
  Color edge = line,
  double radius = 20,
}) => Container(
  padding: EdgeInsets.all(padding),
  decoration: BoxDecoration(
    color: color,
    borderRadius: BorderRadius.circular(radius),
    border: Border.all(color: edge),
    boxShadow: const [
      BoxShadow(color: Color(0x0516322b), blurRadius: 8, offset: Offset(0, 3)),
    ],
  ),
  child: child,
);
Widget badge(
  String label, {
  Color bg = mint,
  Color fg = green,
  IconData? icon,
}) => Container(
  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
  decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(30)),
  child: Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      if (icon != null) ...[
        Icon(icon, size: 15, color: fg),
        const SizedBox(width: 5),
      ],
      Flexible(child: bold(label, 13, fg)),
    ],
  ),
);
Widget avatar(String name, [double size = 56]) => CircleAvatar(
  radius: size / 2,
  backgroundColor: mint,
  child: bold(
    name.trim().isEmpty ? '?' : name.trim().characters.first,
    18,
    green,
  ),
);
Widget button(
  String label,
  VoidCallback? action, {
  bool secondary = false,
  IconData? icon,
}) {
  final content = Row(
    mainAxisSize: MainAxisSize.min,
    mainAxisAlignment: MainAxisAlignment.center,
    children: [
      Flexible(child: Text(label)),
      if (icon != null) ...[gap, Icon(icon, size: 19)],
    ],
  );
  return secondary
      ? OutlinedButton(onPressed: action, child: content)
      : FilledButton(onPressed: action, child: content);
}

ThemeData theme() {
  const shape = RoundedRectangleBorder(
    borderRadius: BorderRadius.all(Radius.circular(13)),
  );
  const style = ButtonStyle(
    minimumSize: WidgetStatePropertyAll(Size(48, 48)),
    padding: WidgetStatePropertyAll(
      EdgeInsets.symmetric(horizontal: 18, vertical: 9),
    ),
    shape: WidgetStatePropertyAll(shape),
    textStyle: WidgetStatePropertyAll(
      TextStyle(
        fontFamily: 'Manrope',
        fontSize: 15,
        fontVariations: [FontVariation.weight(750)],
        fontWeight: FontWeight.w800,
      ),
    ),
  );
  const readable = TextStyle(
    fontFamily: 'Manrope',
    fontWeight: FontWeight.w600,
    fontVariations: [FontVariation.weight(650)],
  );
  return ThemeData(
    chipTheme: const ChipThemeData(labelStyle: readable),
    textButtonTheme: const TextButtonThemeData(
      style: ButtonStyle(textStyle: WidgetStatePropertyAll(readable)),
    ),
    navigationBarTheme: const NavigationBarThemeData(
      labelTextStyle: WidgetStatePropertyAll(
        TextStyle(
          fontFamily: 'Manrope',
          fontSize: 12,
          fontVariations: [FontVariation.weight(670)],
        ),
      ),
    ),
    listTileTheme: const ListTileThemeData(
      titleTextStyle: TextStyle(
        fontFamily: 'Manrope',
        fontSize: 16,
        color: ink,
        fontVariations: [FontVariation.weight(650)],
      ),
    ),
    appBarTheme: const AppBarTheme(
      backgroundColor: Colors.white,
      foregroundColor: ink,
      titleTextStyle: TextStyle(
        color: ink,
        fontFamily: 'Manrope',
        fontSize: 19,
        fontVariations: [FontVariation.weight(760)],
      ),
    ),

    useMaterial3: true,
    fontFamily: 'Manrope',
    scaffoldBackgroundColor: paper,
    colorScheme: ColorScheme.fromSeed(
      seedColor: green,
      primary: green,
      surface: Colors.white,
      onSurface: ink,
    ),
    filledButtonTheme: const FilledButtonThemeData(style: style),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: style.copyWith(
        side: const WidgetStatePropertyAll(BorderSide(color: line)),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
    ),
  );
}
