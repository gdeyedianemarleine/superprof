import 'dart:async';
import 'package:flutter/material.dart';
import '../../network.dart';
import '../../ui.dart';
import '../account/grade_field.dart';

class PublicSubjects extends StatefulWidget {
  const PublicSubjects({super.key, required this.api});
  final Api api;
  @override
  State<PublicSubjects> createState() => _SubjectsState();
}

class _SubjectsState extends State<PublicSubjects> {
  final query = TextEditingController();
  Timer? debounce;
  String grade = '', area = '';
  int revision = 0, page = 1;
  List<String> areas = [];
  List<Data> items = [];
  bool more = false, busy = true, failed = false;

  @override
  void initState() {
    super.initState();
    fetch(++revision);
  }

  @override
  void dispose() {
    debounce?.cancel();
    query.dispose();
    super.dispose();
  }

  void search({bool delay = false, int target = 1}) {
    debounce?.cancel();
    final id = ++revision;
    setState(() {
      page = target;
      busy = true;
      failed = false;
    });
    if (delay) {
      debounce = Timer(const Duration(milliseconds: 350), () => fetch(id));
    } else {
      fetch(id);
    }
  }

  Future<void> fetch(int id) async {
    final route = Uri(
      path: 'public/subjects',
      queryParameters: {
        'page': '$page',
        if (query.text.trim().isNotEmpty) 'q': query.text.trim(),
        if (grade.isNotEmpty) 'grade': grade,
        if (area.isNotEmpty) 'area': area,
      },
    );
    try {
      final Data data = await widget.api.call(route.toString());
      if (!mounted || revision != id) return;
      items = List<Data>.from(data['items']);
      if (page == 1) areas = List<String>.from(data['areas']);
      more = data['more'] == true;
    } catch (_) {
      if (!mounted || revision != id) return;
      failed = true;
    }
    setState(() => busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final level = GradeField(
      key: ValueKey(grade),
      initial: grade,
      onSelected: (value) {
        grade = value;
        search();
      },
    );
    final zone = DropdownButtonFormField<String>(
      key: ValueKey('area-$area'),
      initialValue: area,
      isExpanded: true,
      decoration: const InputDecoration(labelText: 'Secteur'),
      items: [
        const DropdownMenuItem(value: '', child: Text('Tous les secteurs')),
        for (final a in areas)
          DropdownMenuItem(
            value: a,
            child: Text(a, overflow: TextOverflow.ellipsis),
          ),
      ],
      onChanged: (value) {
        area = value ?? '';
        search();
      },
    );
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 800),
        child: ListView(
          padding: const EdgeInsets.all(18),
          children: [
            txt('Cours à domicile', 24, ink, FontWeight.bold),
            gap,
            txt(
              'Consultez les offres publiées. Connectez-vous pour trouver un répétiteur près de chez vous et vérifier ses disponibilités.',
              15,
              muted,
            ),
            space,
            TextField(
              controller: query,
              maxLength: 80,
              decoration: const InputDecoration(
                prefixIcon: Icon(Icons.search),
                labelText: 'Matière',
                counterText: '',
              ),
              onChanged: (_) => search(delay: true),
              textInputAction: TextInputAction.search,
              onSubmitted: (_) => search(),
            ),
            space,
            LayoutBuilder(
              builder: (_, box) => box.maxWidth >= 550
                  ? Row(
                      children: [
                        Expanded(child: level),
                        space,
                        Expanded(child: zone),
                      ],
                    )
                  : Column(children: [level, space, zone]),
            ),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton.icon(
                icon: const Icon(Icons.refresh),
                label: const Text('Réinitialiser'),
                onPressed: () {
                  query.clear();
                  grade = '';
                  area = '';
                  search();
                },
              ),
            ),
            if (busy)
              const LinearProgressIndicator()
            else if (failed) ...[
              txt('Impossible de charger les matières.'),
              OutlinedButton(
                onPressed: () => search(target: page),
                child: const Text('Réessayer'),
              ),
            ] else ...[
              if (items.isEmpty)
                txt('Aucune offre publiée pour cette recherche.'),
              for (final item in items)
                Card(
                  child: ListTile(
                    leading: const CircleAvatar(
                      backgroundColor: mint,
                      child: Icon(Icons.menu_book_outlined, color: green),
                    ),
                    title: txt(item['subject'], 17),
                    subtitle: item['multiple'] == true
                        ? const Text('Au moins trois répétiteurs')
                        : null,
                  ),
                ),
              if (page > 1 || more)
                Wrap(
                  alignment: WrapAlignment.center,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    if (page > 1)
                      TextButton(
                        onPressed: () => search(target: page - 1),
                        child: const Text('Précédent'),
                      ),
                    txt('Page $page'),
                    if (more)
                      TextButton(
                        onPressed: () => search(target: page + 1),
                        child: const Text('Suivant'),
                      ),
                  ],
                ),
            ],
          ],
        ),
      ),
    );
  }
}
