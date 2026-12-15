part of '../../main.dart';

extension PrivateFamilyProfile on AppState {
  Future<void> learnerDetails() async {
    if (!parent) return;
    if (children.isEmpty) return newChild();
    final selected = await sheet<Data>(
      'Choisir un enfant',
      (ctx) => Column(
        children: [
          for (final c in children)
            ListTile(
              leading: const Icon(Icons.school_outlined),
              title: Text("${c['nickname']} · ${c['grade']}"),
              trailing: c['id'] == child?['id']
                  ? const Icon(Icons.check_circle)
                  : null,
              onTap: () => Navigator.pop(ctx, c as Data),
            ),
        ],
      ),
    );
    if (!mounted || selected == null || !parent) return;
    final result = await sheet<String>(
      'Fiche privée',
      (_) => LearnerDetailsPanel(api: api, learner: selected),
    );
    if (result == 'expired') throw SessionExpired();
    if (result == 'saved' && mounted) say('Fiche privée enregistrée.');
  }
}

class LearnerDetailsPanel extends StatefulWidget {
  const LearnerDetailsPanel({
    super.key,
    required this.api,
    required this.learner,
  });
  final Api api;
  final Data learner;
  @override
  State<LearnerDetailsPanel> createState() => _LearnerDetailsPanelState();
}

class _LearnerDetailsPanelState extends State<LearnerDetailsPanel> {
  static const labels = {
    'first_name': ('Prénom', 60),
    'age': ('Âge en années', 2),
    'school': ('Établissement', 120),
    'level': ('Niveau scolaire', 60),
    'stream': ('Série', 30),
    'difficulties': ('Matières difficiles', 300),
    'goals': ('Objectifs privés', 500),
    'availability': ('Jours et horaires disponibles', 300),
    'preferences': ('Préférences pédagogiques', 300),
    'bulletin': ('Synthèse du bulletin', 1000),
  };
  String get route => "household/learners/${widget.learner['id']}/details";
  Data? details, history;
  bool busy = false;
  String? error;
  final form = GlobalKey<FormState>();
  @override
  void initState() {
    super.initState();
    load(1);
  }

  Future<void> request(Future<void> Function() task) async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await task();
    } on SessionExpired {
      if (mounted) Navigator.pop(context, 'expired');
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> load(int page) => request(() async {
    final result = await widget.api.call('$route?page=$page') as Data;
    history = result;
    details ??= {
      'version': result['version'],
      'fields': Data.from(result['fields']),
    };
  });

  Future<void> save() async {
    if (!form.currentState!.validate()) return;
    form.currentState!.save();
    await request(() async {
      await widget.api.call(route, details, 'PUT');
      if (mounted) Navigator.pop(context, 'saved');
    });
  }

  @override
  Widget build(BuildContext context) {
    final h = history;
    final fields = details?['fields'];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        bold("${widget.learner['nickname']} · ${widget.learner['grade']}", 18),
        gap,
        txt(
          'Ces renseignements facultatifs sont réservés au parent. Ils ne sont pas transmis aux répétiteurs. Effacez une valeur et enregistrez pour la retirer.',
        ),
        space,
        if (h != null) ...[
          Form(
            key: form,
            child: Column(
              children: [
                for (final item in labels.entries)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: TextFormField(
                      key: ValueKey(item.key),
                      decoration: InputDecoration(labelText: item.value.$1),
                      enabled: !busy,
                      initialValue: fields[item.key]?.toString() ?? '',
                      keyboardType: item.key == 'age'
                          ? TextInputType.number
                          : TextInputType.multiline,
                      maxLength: item.value.$2,
                      maxLines: item.value.$2 > 120 ? 3 : 1,
                      validator: (s) {
                        if (item.key != 'age' || (s ?? '').trim().isEmpty)
                          return null;
                        final n = int.tryParse(s!.trim());
                        if (n == null || n < 1 || n > 99)
                          return 'Saisissez un âge de 1 à 99 ans.';
                        return null;
                      },
                      onSaved: (value) {
                        fields[item.key] = item.key == 'age'
                            ? int.tryParse(value!.trim())
                            : value!.trim();
                      },
                    ),
                  ),
              ],
            ),
          ),
          button('Enregistrer la fiche privée', busy ? null : save),
        ],
        if (busy) const LinearProgressIndicator(),
        if (error != null) ...[
          txt(error!),
          if (h == null) button('Réessayer', () => load(1)),
        ],
        if (h != null) ...[
          space,
          bold('Historique des modifications', 17),
          txt(
            'Les 100 dernières modifications, sans les anciennes valeurs.',
            14,
            muted,
          ),
          if (h['history'].isEmpty) txt('Aucune modification enregistrée.'),
          for (final row in h['history'])
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(
                (row['changed'] as List)
                    .map((key) => labels[key]?.$1 ?? key)
                    .join(' · '),
              ),
              subtitle: Text(dateStr(row['date'])),
            ),
          if (h['pages'] > 1)
            Wrap(
              children: [
                if (h['page'] > 1)
                  TextButton(
                    onPressed: busy ? null : () => load(h['page'] - 1),
                    child: const Text('Précédent'),
                  ),
                if (h['page'] < h['pages'])
                  TextButton(
                    onPressed: busy ? null : () => load(h['page'] + 1),
                    child: const Text('Suivant'),
                  ),
              ],
            ),
        ],
      ],
    );
  }
}
