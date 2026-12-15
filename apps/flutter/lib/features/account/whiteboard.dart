import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../ui.dart';

/// Page de brouillon en mémoire, indépendante des comptes et des séances.
class Whiteboard extends StatefulWidget {
  const Whiteboard({super.key});

  @override
  State<Whiteboard> createState() => _Board();
}

enum _Tool {
  pen('Crayon', Icons.draw_outlined),
  line('Segment', Icons.horizontal_rule),
  arrow('Flèche', Icons.north_east),
  rectangle('Rectangle', Icons.crop_square),
  triangle('Triangle rectangle', Icons.change_history),
  circle('Cercle', Icons.circle_outlined),
  formula('Formule', Icons.functions);

  const _Tool(this.label, this.icon);
  final String label;
  final IconData icon;
}

final _palette = {
  ink: 'Bleu nuit',
  green: 'Vert',
  Color(0xffB4332C): 'Rouge',
  Color(0xff5437AB): 'Violet',
};

class _Mark {
  _Mark(this.tool, this.color, Offset origin, {this.formula})
    : points = [origin];
  final _Tool tool;
  final Color color;
  final String? formula;
  final List<Offset> points;
}

class _Board extends State<Whiteboard> {
  final done = <_Mark>[];
  final undone = <_Mark>[];
  final repaint = ValueNotifier<int>(0);
  _Tool tool = _Tool.pen;
  Color color = ink;
  Size? paperSize;
  _Mark? preview;
  int? pointer;
  bool grid = false;

  @override
  void dispose() {
    done.clear();
    undone.clear();
    repaint.dispose();
    super.dispose();
  }

  void undo() {
    if (done.isEmpty || pointer != null) return;
    setState(() => undone.add(done.removeLast()));
  }

  void redo() {
    if (undone.isEmpty || pointer != null) return;
    setState(() => done.add(undone.removeLast()));
  }

  Future<void> clear() async {
    if (pointer != null || (done.isEmpty && undone.isEmpty)) return;
    final accepted = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        scrollable: true,
        title: const Text('Effacer le tableau ?'),
        content: const Text(
          'Les tracés, les formules et l’historique seront supprimés définitivement.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Annuler'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Tout effacer'),
          ),
        ],
      ),
    );
    if (!mounted || accepted != true) return;
    setState(() {
      done.clear();
      undone.clear();
      paperSize = null;
    });
  }

  void commit(_Mark mark) {
    setState(() {
      done.add(mark);
      undone.clear();
    });
  }

  Future<void> formula(Offset at) async {
    final value = await showDialog<String>(
      context: context,
      builder: (_) => const _FormulaInput(),
    );
    if (!mounted || value == null) return;
    commit(_Mark(_Tool.formula, color, at, formula: value));
  }

  void begin(PointerDownEvent event) {
    if (pointer != null || event.buttons != 1) return;
    if (done.length >= 300) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Tableau plein. Annulez un tracé ou effacez le tableau.',
          ),
        ),
      );
      return;
    }
    if (tool == _Tool.formula) {
      formula(event.localPosition);
      return;
    }
    pointer = event.pointer;
    setState(() => preview = _Mark(tool, color, event.localPosition));
  }

  void move(PointerEvent event) {
    if (event.pointer != pointer || preview == null) return;
    final points = preview!.points;
    final bounded = Offset(
      event.localPosition.dx.clamp(0.0, paperSize!.width),
      event.localPosition.dy.clamp(0.0, paperSize!.height),
    );
    if (preview!.tool == _Tool.pen) {
      if ((points.last - bounded).distanceSquared < 1 || points.length >= 4096)
        return;
      points.add(bounded);
    } else if (points.length == 1) {
      points.add(bounded);
    } else {
      points[1] = bounded;
    }
    repaint.value++;
  }

  void finish(PointerEvent event) {
    if (event.pointer != pointer || preview == null) return;
    final mark = preview!;
    move(event);
    pointer = null;
    preview = null;
    if (event is PointerCancelEvent ||
        (mark.tool != _Tool.pen &&
            (mark.points.first - mark.points.last).distance < 2)) {
      setState(() {});
      return;
    }
    commit(mark);
  }

  Widget toolbar() => SingleChildScrollView(
    scrollDirection: Axis.horizontal,
    child: Row(
      children: [
        PopupMenuButton<_Tool>(
          tooltip: 'Outil de tracé',
          initialValue: tool,
          onSelected: (value) => setState(() => tool = value),
          itemBuilder: (_) => [
            for (final value in _Tool.values)
              PopupMenuItem(
                value: value,
                child: Row(
                  children: [
                    Icon(value.icon, color: green),
                    gap,
                    Flexible(child: Text(value.label)),
                  ],
                ),
              ),
          ],
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
            child: Row(
              children: [
                Icon(tool.icon, color: green),
                gap,
                bold(tool.label, 14),
                const Icon(Icons.arrow_drop_down),
              ],
            ),
          ),
        ),
        PopupMenuButton<Color>(
          tooltip: 'Couleur du tracé',
          initialValue: color,
          icon: Icon(
            Icons.circle,
            color: color,
            semanticLabel: _palette[color],
          ),
          onSelected: (value) => setState(() => color = value),
          itemBuilder: (_) => [
            for (final entry in _palette.entries)
              PopupMenuItem(
                value: entry.key,
                child: Row(
                  children: [
                    Icon(Icons.circle, color: entry.key),
                    gap,
                    Flexible(child: Text(entry.value)),
                  ],
                ),
              ),
          ],
        ),
        IconButton(
          tooltip: 'Annuler le tracé',
          onPressed: done.isEmpty ? null : undo,
          icon: const Icon(Icons.undo),
        ),
        IconButton(
          tooltip: 'Rétablir le tracé',
          onPressed: undone.isEmpty ? null : redo,
          icon: const Icon(Icons.redo),
        ),
        IconButton(
          tooltip: grid ? 'Masquer le quadrillage' : 'Afficher le quadrillage',
          onPressed: () => setState(() => grid = !grid),
          icon: Icon(grid ? Icons.grid_off : Icons.grid_on),
        ),
        IconButton(
          tooltip: 'Effacer le tableau',
          onPressed: done.isEmpty && undone.isEmpty ? null : clear,
          icon: const Icon(Icons.delete_outline),
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final locked = pointer != null;
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyZ, control: true): undo,
        const SingleActivator(LogicalKeyboardKey.keyY, control: true): redo,
        const SingleActivator(LogicalKeyboardKey.keyZ, meta: true): undo,
        const SingleActivator(LogicalKeyboardKey.keyZ, meta: true, shift: true):
            redo,
      },
      child: Focus(
        autofocus: true,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AbsorbPointer(absorbing: locked, child: toolbar()),
            if (MediaQuery.sizeOf(context).height > 430)
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
                child: txt(
                  tool == _Tool.formula
                      ? 'Touchez le tableau pour placer une formule.'
                      : 'Brouillon local · Fermer le tableau efface son contenu.',
                  13,
                  muted,
                ),
              ),
            Expanded(
              child: ColoredBox(
                color: line,
                child: LayoutBuilder(
                  builder: (context, c) {
                    // Le papier garde le même rapport largeur/hauteur après rotation.
                    if (c.maxWidth <= 0 || c.maxHeight <= 0)
                      return const SizedBox.shrink();
                    final size = paperSize ??= Size(c.maxWidth, c.maxHeight);
                    return Center(
                      child: FittedBox(
                        fit: BoxFit.contain,
                        child: SizedBox.fromSize(
                          size: size,
                          child: Semantics(
                            label: 'Tableau blanc · ${done.length} tracés',
                            child: MouseRegion(
                              cursor: SystemMouseCursors.precise,
                              child: Listener(
                                key: const ValueKey('board-surface'),
                                behavior: HitTestBehavior.opaque,
                                onPointerDown: begin,
                                onPointerMove: move,
                                onPointerUp: finish,
                                onPointerCancel: finish,
                                child: RepaintBoundary(
                                  child: CustomPaint(
                                    painter: _Drawing(
                                      done,
                                      preview,
                                      grid,
                                      repaint,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Drawing extends CustomPainter {
  _Drawing(this.done, this.preview, this.grid, ValueNotifier<int> changes)
    : super(repaint: changes);
  final List<_Mark> done;
  final _Mark? preview;
  final bool grid;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    canvas.drawColor(Colors.white, BlendMode.src);
    if (grid) {
      final pen = Paint()
        ..color = line
        ..strokeWidth = 0.7;
      for (double x = 24; x < size.width; x += 24) {
        canvas.drawLine(Offset(x, 0), Offset(x, size.height), pen);
      }
      for (double y = 24; y < size.height; y += 24) {
        canvas.drawLine(Offset(0, y), Offset(size.width, y), pen);
      }
    }
    for (final mark in done) {
      draw(canvas, size, mark);
    }
    if (preview != null) draw(canvas, size, preview!);
    canvas.restore();
  }

  void draw(Canvas canvas, Size size, _Mark mark) {
    final a = mark.points.first, b = mark.points.last;
    final pen = Paint()
      ..color = mark.color
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..style = PaintingStyle.stroke;
    switch (mark.tool) {
      case _Tool.pen:
        if (mark.points.length == 1) {
          canvas.drawCircle(a, 1.5, pen..style = PaintingStyle.fill);
          return;
        }
        canvas.drawPath(Path()..addPolygon(mark.points, false), pen);
      case _Tool.line:
        canvas.drawLine(a, b, pen);
      case _Tool.arrow:
        canvas.drawLine(a, b, pen);
        final angle = (a - b).direction;
        final length = math.min(16.0, (a - b).distance * 0.4);
        for (final offset in [-0.5, 0.5]) {
          canvas.drawLine(
            b,
            b + Offset.fromDirection(angle + offset, length),
            pen,
          );
        }
      case _Tool.rectangle:
        canvas.drawRect(Rect.fromPoints(a, b), pen);
      case _Tool.triangle:
        canvas.drawPath(
          Path()..addPolygon([a, b, Offset(a.dx, b.dy)], true),
          pen,
        );
      case _Tool.circle:
        final radius = [
          (a - b).distance,
          a.dx,
          a.dy,
          size.width - a.dx,
          size.height - a.dy,
        ].reduce(math.min);
        canvas.drawCircle(a, radius, pen);
      case _Tool.formula:
        final text = TextPainter(
          text: TextSpan(
            text: mark.formula,
            style: TextStyle(
              color: mark.color,
              fontSize: 22,
              fontWeight: FontWeight.w600,
            ),
          ),
          textDirection: TextDirection.ltr,
        )..layout(maxWidth: size.width);
        text.paint(
          canvas,
          Offset(
            a.dx.clamp(0.0, math.max(0.0, size.width - text.width)),
            a.dy.clamp(0.0, math.max(0.0, size.height - text.height)),
          ),
        );
        text.dispose();
    }
  }

  @override
  bool shouldRepaint(_Drawing oldDelegate) => true;
}

class _FormulaInput extends StatefulWidget {
  const _FormulaInput();
  @override
  State<_FormulaInput> createState() => _FormulaState();
}

class _FormulaState extends State<_FormulaInput> {
  final controller = TextEditingController();
  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  void insert(String symbol) {
    final current = controller.value;
    final selected = current.selection;
    final start = selected.isValid ? selected.start : current.text.length;
    final end = selected.isValid ? selected.end : current.text.length;
    final value = current.text.replaceRange(start, end, symbol);
    if (value.characters.length > 60) return;
    controller.value = TextEditingValue(
      text: value,
      selection: TextSelection.collapsed(offset: start + symbol.length),
    );
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    scrollable: true,
    insetPadding: const EdgeInsets.all(12),
    title: const Text('Formule mathématique'),
    content: SizedBox(
      width: 440,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            autofocus: true,
            controller: controller,
            maxLength: 60,
            enableSuggestions: false,
            enableIMEPersonalizedLearning: false,
            autocorrect: false,
            decoration: const InputDecoration(labelText: 'Expression'),
          ),
          Wrap(
            children: [
              for (final symbol in const [
                '+',
                '−',
                '×',
                '÷',
                '=',
                '²',
                '³',
                '√',
                'π',
                '≤',
                '≥',
                '≠',
                '∞',
                '∑',
                'Δ',
                '°',
                '±',
                '≈',
                '∠',
                '∫',
                'α',
                'β',
                'θ',
                'λ',
              ])
                TextButton(
                  style: TextButton.styleFrom(minimumSize: const Size(44, 44)),
                  onPressed: () => insert(symbol),
                  child: Text(symbol, style: const TextStyle(fontSize: 18)),
                ),
            ],
          ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Annuler'),
      ),
      FilledButton(
        onPressed: () {
          final text = controller.text.trim();
          if (text.isNotEmpty) Navigator.pop(context, text);
        },
        child: const Text('Placer'),
      ),
    ],
  );
}
