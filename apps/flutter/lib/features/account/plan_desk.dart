import 'package:flutter/material.dart';
import '../../network.dart';

class PlanDesk extends StatefulWidget {
  const PlanDesk({super.key, required this.api, required this.admin});
  final Api api;
  final bool admin;
  @override
  State<PlanDesk> createState() => _PlanState();
}

class _PlanState extends State<PlanDesk> {
  Data? result, edit;
  bool busy = false;
  int page = 1;
  String? error;
  String get base => widget.admin ? 'admin/plans' : 'me/plans';
  final scroll = ScrollController();
  @override
  void initState() {
    super.initState();
    load();
  }

  @override
  void dispose() {
    scroll.dispose();
    super.dispose();
  }

  void top() {
    if (scroll.hasClients) scroll.jumpTo(0);
  }

  Future<void> load({
    String? path,
    Data? body,
    String? method,
    int number = 1,
  }) async {
    if (busy) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      if (body != null) {
        await widget.api.call(path ?? base, body, method);
        if (!mounted) return;
        edit = null;
        result = null;
        page = 1;
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('Demande enregistrée')));
      }
      result = await widget.api.call('$base?page=$number');
      page = number;
    } on SessionExpired {
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      error = e is String ? e : 'Connexion interrompue. Réessayez.';
    } finally {
      if (mounted) {
        setState(() => busy = false);
        top();
      }
    }
  }

  void form([Data? row]) {
    setState(() {
      error = null;
      edit = row == null
          ? {
              'tier': 'Gratuit',
              'published': false,
              'name': '',
              'price': 0,
              'trial': 0,
              'hours': 0,
              'sponsor': '',
              'coupon': '',
              'discount': 0,
              'children': 1,
            }
          : Data.from(row);
    });
    top();
  }

  Future<void> confirm(Data row, String mode) async {
    String code = '';
    final cancel = mode == 'cancel', quote = mode == 'quote';
    final label = switch (mode) {
      'cancel' => 'Confirmer l’annulation',
      'quote' => 'Demander un devis',
      'trial' => 'Commencer l’essai',
      _ => 'Activer gratuitement',
    };
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(row['name']),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                cancel
                    ? 'Fin immédiate. Un essai utilisé ne pourra pas être repris.'
                    : quote
                    ? "${row['price']} F CFA avant réduction. Aucun paiement ni accès payant."
                    : "${mode == 'trial' ? row['trial'] : row['days']} jours sans frais, sans renouvellement automatique.",
              ),
              if (quote && row['discount'] > 0)
                TextField(
                  decoration: const InputDecoration(
                    labelText: 'Coupon facultatif',
                  ),
                  maxLength: 32,
                  onChanged: (value) => code = value.trim(),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Retour'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(label),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    await load(
      path: cancel ? "$base/${row['id']}/cancel" : base,
      body: {
        'version': row['version'],
        if (!cancel) ...{'plan': row['id'], 'mode': mode, 'coupon': code},
      },
    );
  }

  Widget heading(String title) =>
      Text(title, style: Theme.of(context).textTheme.titleLarge);
  Widget section(List<Widget> children) => Card(
    margin: const EdgeInsets.symmetric(vertical: 8),
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: children,
      ),
    ),
  );
  List<Widget> editor(Data row) {
    const numbers = {
      'price': 'Tarif en F CFA',
      'days': 'Durée (1 à 366 jours)',
      'trial': 'Essai (0 à 90 jours)',
      'hours': 'Forfait horaire (0 si aucun)',
      'children': 'Enfants couverts (1 à 50)',
      'discount': 'Réduction en % (0 à 99)',
    };
    return [
      heading(
        row['id'] == null
            ? 'Créer une formule'
            : "Nouvelle version de la formule",
      ),
      const Text(
        'Les abonnements existants conservent leurs conditions. Les heures et le sponsoring sont descriptifs.',
      ),
      DropdownButtonFormField<String>(
        initialValue: row['tier'],
        decoration: const InputDecoration(labelText: 'Catégorie'),
        items: [
          for (final tier in ['Gratuit', 'Premium', 'Professionnel'])
            DropdownMenuItem(value: tier, child: Text(tier)),
        ],
        onChanged: (v) => row['tier'] = v,
      ),
      for (final e in {
        'name': 'Nom',
        ...numbers,
        'coupon': 'Coupon associé à la réduction',
        'sponsor': 'Sponsor facultatif',
      }.entries)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: TextFormField(
            initialValue: "${row[e.key] ?? ''}",
            keyboardType: numbers.containsKey(e.key)
                ? TextInputType.number
                : TextInputType.text,
            decoration: InputDecoration(
              labelText: e.value,
              border: const OutlineInputBorder(),
            ),
            onChanged: (v) => row[e.key] = numbers.containsKey(e.key)
                ? int.tryParse(v.trim())
                : v.trim(),
          ),
        ),
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: const Text('Proposer aux parents'),
        value: row['published'],
        onChanged: (v) => setState(() => row['published'] = v),
      ),
      FilledButton(
        onPressed: () {
          final data = Data.from(row);
          final id = data.remove('id');
          load(
            path: id == null ? base : '$base/$id',
            method: id == null ? 'POST' : 'PUT',
            body: data,
          );
        },
        child: const Text('Enregistrer la formule'),
      ),
      TextButton(
        onPressed: () => load(number: page).then((_) {
          if (mounted && error == null) setState(() => edit = null);
        }),
        child: const Text('Annuler'),
      ),
    ];
  }

  List<Widget> dashboard(Data data) {
    final stats = data['stats'];
    final history = List<Data>.from(data['history'] ?? []);
    final active = history.any((e) => e['open'] == true);
    return [
      if (widget.admin) ...[
        heading('Abonnements en cours'),
        Text(
          "${stats['free']} gratuits · ${stats['trial']} essais · ${stats['quotes']} devis",
        ),
        const Text(
          'Revenus récurrents indisponibles. Les devis sont exclus du chiffre d’affaires.',
        ),
        FilledButton.icon(
          onPressed: () => form(),
          icon: const Icon(Icons.add),
          label: const Text('Créer une formule'),
        ),
      ] else ...[
        const Text(
          'Aucun débit ni renouvellement automatique. Pour changer de formule, annulez la demande en cours ou attendez sa fin.',
        ),
        if (history.isNotEmpty) heading('Mes 10 dernières demandes'),
        for (final item in history)
          section([
            Text("${item['name']} · v${item['revision']}"),
            Text("${item['state']} · ${item['quote']} F CFA"),
            Text(
              "Échéance prévue le ${item['expires'].toString().substring(0, 10)}",
            ),
            if (item['open'])
              OutlinedButton(
                onPressed: () => confirm(item, 'cancel'),
                child: const Text('Annuler maintenant'),
              ),
          ]),
      ],
      const SizedBox(height: 16),
      heading('Formules'),
      if (data['items'].isEmpty) const Text('Aucune formule disponible.'),
      for (final row in data['items'])
        section([
          heading(row['name']),
          Text("${row['tier']} · v${row['version']}"),
          Text("${row['price']} F CFA pour ${row['days']} jours"),
          Text("Enfants couverts · ${row['children']}"),
          if (row['hours'] > 0) Text("Forfait de ${row['hours']} h"),
          if (row['sponsor'] != '') Text("Sponsor · ${row['sponsor']}"),
          if (row['discount'] > 0)
            Text("Réduction avec coupon · ${row['discount']} %"),
          if (widget.admin) ...[
            Text(row['published'] ? 'Publiée' : 'Non publiée'),
            OutlinedButton(
              onPressed: () => form(row),
              child: const Text('Modifier'),
            ),
          ] else if (!active) ...[
            if (row['eligible'] == true)
              FilledButton(
                onPressed: () => confirm(row, 'trial'),
                child: Text("Essayer ${row['trial']} jours"),
              ),
            if (row['price'] == 0)
              FilledButton(
                onPressed: () => confirm(row, 'free'),
                child: Text(
                  history.any((e) => e['plan'] == row['id'])
                      ? 'Renouveler gratuitement'
                      : 'Activer gratuitement',
                ),
              )
            else
              OutlinedButton(
                onPressed: () => confirm(row, 'quote'),
                child: const Text('Demander un devis'),
              ),
          ],
        ]),
      Wrap(
        children: [
          if (page > 1)
            TextButton(
              onPressed: () => load(number: page - 1),
              child: const Text('Précédent'),
            ),
          if (data['more'])
            TextButton(
              onPressed: () => load(number: page + 1),
              child: const Text('Suivant'),
            ),
        ],
      ),
    ];
  }

  @override
  Widget build(BuildContext context) => SafeArea(
    child: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 700),
        child: AbsorbPointer(
          absorbing: busy,
          child: ListView(
            controller: scroll,
            padding: const EdgeInsets.all(16),
            children: [
              if (busy) const LinearProgressIndicator(),
              if (error != null)
                Semantics(
                  liveRegion: true,
                  child: Text(
                    error!,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ),
              if (edit == null)
                Align(
                  alignment: Alignment.centerRight,
                  child: IconButton(
                    tooltip: 'Actualiser',
                    onPressed: () => load(number: page),
                    icon: const Icon(Icons.refresh),
                  ),
                ),
              if (edit != null)
                ...editor(edit!)
              else if (result != null)
                ...dashboard(result!),
            ],
          ),
        ),
      ),
    ),
  );
}
