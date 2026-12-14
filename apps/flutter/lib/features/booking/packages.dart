part of '../../main.dart';

extension FamilyPackages on AppState {
  Future<void> packages() async {
    if (!parent || busy) return;
    final current = generation;
    Data? response;
    await run(() async {
      response = await api.call('me/packages') as Data;
    });
    final data = response;
    if (!mounted || current != generation || data == null) return;
    final expired = await sheet<bool>(
      'Forfaits de suivi',
      (_) => PackagePanel(
        initial: data,
        learners: children.whereType<Data>().toList(),
        api: api,
      ),
    );
    if (mounted && current == generation && expired == true) {
      await run(() async => throw SessionExpired());
    }
  }
}

const _packageStatus = {
  'upcoming': 'À venir',
  'active': 'En cours',
  'exhausted': 'Épuisé',
  'expired': 'Expiré',
  'closed': 'Arrêté',
};

DateTime _todayAbidjan() {
  final now = DateTime.now().toUtc();
  return DateTime.utc(now.year, now.month, now.day);
}

String _packageDates(Data item) =>
    "Du ${_bookingDay(DateTime.parse(item['start']))} au ${_bookingDay(DateTime.parse(item['end']))}";

class PackagePanel extends StatefulWidget {
  const PackagePanel({
    super.key,
    required this.initial,
    required this.learners,
    required this.api,
  });
  final Data initial;
  final List<Data> learners;
  final Api api;
  @override
  State<PackagePanel> createState() => _PackagePanelState();
}

class _PackagePanelState extends State<PackagePanel> {
  late final session = widget.api.sessionId;
  late List<Data> rows = List<Data>.from(widget.initial['items']);
  late List<String> subjects = List<String>.from(widget.initial['subjects']);
  final quota = TextEditingController(text: '4');
  final first = TextEditingController(text: _bookingDay(_todayAbidjan()));
  final last = TextEditingController(
    text: _bookingDay(_todayAbidjan().add(const Duration(days: 27))),
  );
  String? child, subject, error, message;
  bool editing = false, busy = false;
  int limit = 6;

  @override
  void dispose() {
    first.dispose();
    last.dispose();
    quota.dispose();
    super.dispose();
  }

  Future<void> request(String route, [Data? payload]) async {
    if (busy) return;
    setState(() {
      busy = true;
      error = message = null;
    });
    try {
      if (session != widget.api.sessionId) throw SessionExpired();
      final response = await widget.api.call(route, payload) as Data;
      if (!mounted) return;
      if (session != widget.api.sessionId) throw SessionExpired();
      if (payload == null) {
        rows = List<Data>.from(response['items']);
        subjects = List<String>.from(response['subjects']);
      } else {
        final index = rows.indexWhere((r) => r['id'] == response['id']);
        if (index == -1) {
          rows.insert(0, response);
        } else {
          rows[index] = response;
        }
        message = editing
            ? 'Forfait de suivi créé.'
            : 'Suivi arrêté. Les réservations sont conservées.';
        editing = false;
      }
    } on SessionExpired {
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted)
        error = e is String
            ? e
            : 'Réponse non reçue. Actualisez la liste avant de réessayer.';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<bool> confirm(String title, String note, String action) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        scrollable: true,
        title: Text(title),
        content: txt(note),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Annuler'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(action),
          ),
        ],
      ),
    );
    return mounted && ok == true;
  }

  Future<void> closePackage(Data row) async {
    if (await confirm(
      'Arrêter le suivi ?',
      "${row['nickname']} · ${row['subject']}\n${_packageDates(row)}\n\nAucune nouvelle séance ne sera décomptée. Les réservations et paiements restent inchangés.",
      'Confirmer l’arrêt',
    )) {
      await request("me/packages/${row['id']}/close", {});
    }
  }

  DateTime? parseDay(String value) {
    final m = RegExp(r'^(\d{2})/(\d{2})/(\d{4})$').firstMatch(value.trim());
    if (m == null) return null;
    final result = DateTime.utc(
      int.parse(m[3]!),
      int.parse(m[2]!),
      int.parse(m[1]!),
    );
    return _bookingDay(result) == value.trim() ? result : null;
  }

  Future<void> chooseDay(TextEditingController controller, String title) async {
    final now = _todayAbidjan();
    final selected = parseDay(controller.text) ?? now;
    final value = selected.isBefore(now) ? now : selected;
    final picked = await showDatePicker(
      context: context,
      initialDate: DateTime(value.year, value.month, value.day),
      firstDate: DateTime(now.year, now.month, now.day),
      lastDate: DateTime(9999, 12, 31),
      helpText: title,
      cancelText: 'Annuler',
      confirmText: 'Choisir',
    );
    if (mounted && picked != null) controller.text = _bookingDay(picked);
  }

  Future<void> submit() async {
    FocusScope.of(context).unfocus();
    final start = parseDay(first.text);
    final end = parseDay(last.text);
    final n = int.tryParse(quota.text.trim());
    void invalid(String warning) => setState(() => error = warning);
    if (child == null || subject == null) {
      invalid('Sélectionnez un élève et une matière.');
      return;
    }
    if (n == null ||
        n < 1 ||
        n > 100 ||
        !RegExp(r'^[0-9]{1,3}$').hasMatch(quota.text.trim())) {
      invalid('Indiquez un nombre entier de 1 à 100 séances.');
      return;
    }
    if (start == null ||
        end == null ||
        start.isBefore(_todayAbidjan()) ||
        end.isBefore(start) ||
        end.difference(start).inDays >= 366) {
      invalid(
        'Vérifiez les dates au format JJ/MM/AAAA. Début dès aujourd’hui et durée maximale de 366 jours, dates incluses.',
      );
      return;
    }
    final data = <String, dynamic>{
      'child': child,
      'subject': subject,
      'quota': n,
      'start': start.toIso8601String().substring(0, 10),
      'end': end.toIso8601String().substring(0, 10),
    };
    final learner = widget.learners.firstWhere((l) => l['id'] == child);
    if (await confirm(
      'Confirmer le forfait ?',
      "${learner['nickname']} · $subject\n${_packageDates(data)}\n$n séance${n > 1 ? 's' : ''}\n\nAucun paiement ni réservation automatique.",
      'Créer le forfait',
    )) {
      await request('me/packages', data);
    }
  }

  Widget dateField(TextEditingController controller, String label) => TextField(
    controller: controller,
    enabled: !busy,
    keyboardType: TextInputType.datetime,
    decoration: InputDecoration(
      labelText: label,
      hintText: 'JJ/MM/AAAA',
      suffixIcon: IconButton(
        tooltip: 'Choisir la date de ${label.toLowerCase()}',
        onPressed: busy ? null : () => chooseDay(controller, label),
        icon: const Icon(Icons.calendar_today_outlined),
      ),
    ),
  );

  Widget packageCard(Data row) {
    final used = row['used'] as int;
    final total = row['quota'] as int;
    return panel(
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            spacing: 8,
            runSpacing: 6,
            children: [
              bold("${row['nickname']} · ${row['subject']}", 17),
              badge(
                _packageStatus[row['status']] ?? 'À vérifier',
                bg: row['status'] == 'active' ? mint : paper,
                fg: ink,
              ),
            ],
          ),
          gap,
          txt(_packageDates(row), 14, muted),
          space,
          bold("Séances décomptées · $used / $total", 18, green),
          gap,
          LinearProgressIndicator(
            value: used / total,
            minHeight: 8,
            color: green,
            backgroundColor: mint,
            borderRadius: BorderRadius.circular(8),
            semanticsLabel: 'Séances décomptées',
            semanticsValue: '$used sur $total',
          ),
          gap,
          txt(
            "${const ['closed', 'expired'].contains(row['status']) ? 'Unités inutilisées' : 'Séances restantes'} · ${row['remaining']}",
            14,
          ),
          if (row['restored'] > 0)
            txt("Unités restituées · ${row['restored']}", 14, green),
          if (const [
            'active',
            'upcoming',
            'exhausted',
          ].contains(row['status'])) ...[
            space,
            button(
              'Arrêter le suivi',
              busy ? null : () => closePackage(row),
              secondary: true,
            ),
          ],
        ],
      ),
      padding: 16,
    );
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        txt(
          'Une séance est décomptée quand vous validez son bilan. Ce suivi ne déclenche aucun paiement et ne réserve aucun cours.',
          14,
          muted,
        ),
        space,
        if (editing) ...[
          bold('Nouveau forfait', 19),
          gap,
          DropdownButtonFormField<String>(
            isExpanded: true,
            initialValue: child,
            decoration: const InputDecoration(labelText: 'Élève'),
            items: [
              for (final learner in widget.learners)
                DropdownMenuItem(
                  value: learner['id'] as String,
                  child: Text(
                    "${learner['nickname']} · ${learner['grade']}",
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
            ],
            onChanged: busy ? null : (v) => child = v,
          ),
          space,
          DropdownButtonFormField<String>(
            isExpanded: true,
            initialValue: subject,
            decoration: const InputDecoration(labelText: 'Matière'),
            items: [
              for (final title in subjects)
                DropdownMenuItem(
                  value: title,
                  child: Text(title, overflow: TextOverflow.ellipsis),
                ),
            ],
            onChanged: busy ? null : (v) => subject = v,
          ),
          space,
          TextField(
            controller: quota,
            enabled: !busy,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(labelText: 'Nombre de séances'),
          ),
          space,
          dateField(first, 'Début'),
          space,
          dateField(last, 'Fin'),
          gap,
          txt(
            'Dates incluses à Abidjan. Le début du cours doit tomber dans la période. Les bilans déjà validés ne sont pas repris.',
            14,
            muted,
          ),
          space,
          if (error != null) ...[
            Semantics(
              liveRegion: true,
              child: txt(error!, 14, Theme.of(context).colorScheme.error),
            ),
            space,
          ],
          button('Vérifier le forfait', busy ? null : submit),
          gap,
          button(
            'Retour à la liste',
            busy
                ? null
                : () => setState(() {
                    editing = false;
                    error = null;
                  }),
            secondary: true,
          ),
        ] else ...[
          if (widget.learners.isEmpty)
            txt('Ajoutez un enfant depuis votre compte pour commencer.')
          else if (subjects.isEmpty)
            txt('Aucune matière ouverte pour le moment.')
          else
            button(
              'Nouveau forfait',
              busy
                  ? null
                  : () => setState(() {
                      editing = true;
                      child = widget.learners.length == 1
                          ? widget.learners.single['id']
                          : null;
                      subject = subjects.length == 1 ? subjects.single : null;
                      error = message = null;
                    }),
              icon: Icons.add,
            ),
          TextButton.icon(
            onPressed: busy ? null : () => request('me/packages'),
            icon: const Icon(Icons.refresh),
            label: const Text('Actualiser la liste'),
          ),
          if (message != null || error != null) ...[
            Semantics(
              liveRegion: true,
              child: txt(
                error ?? message!,
                14,
                error == null ? green : Theme.of(context).colorScheme.error,
              ),
            ),
            space,
          ],
          if (rows.isEmpty) panel(bold('Aucun forfait de suivi'), color: paper),
          for (final row in rows.take(limit)) ...[packageCard(row), gap],
          if (rows.length > limit)
            button(
              'Afficher la suite',
              busy ? null : () => setState(() => limit += 6),
              secondary: true,
            ),
        ],
      ],
    );
  }
}
