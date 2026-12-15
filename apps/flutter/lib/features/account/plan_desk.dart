import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import '../booking/checkout_choice.dart';
import '../../network.dart';
import '../../ui.dart' show money;
import 'plan_refund_desk.dart';
import 'renewal_desk.dart';

class PlanDesk extends StatefulWidget {
  const PlanDesk({super.key, required this.api, required this.admin});
  final Api api;
  final bool admin;
  @override
  State<PlanDesk> createState() => _PlanState();
}

class _PlanState extends State<PlanDesk> {
  Data? result, edit;
  Uri? redirect;
  String? redirectFor;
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
      redirect = null;
      redirectFor = null;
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
                    ? "${row['price']} F CFA avant réduction. Le devis ne déclenche aucun débit. Vous pourrez ensuite choisir de le régler si Jèko est disponible."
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

  Future<void> pay(Data item, {List? methods}) async {
    if (busy || widget.admin) return;
    final session = widget.api.sessionId;
    final first = methods != null;
    String? method;
    if (first) {
      method = await showModalBottomSheet<String>(
        context: context,
        useSafeArea: true,
        isScrollControlled: true,
        builder: (ctx) => SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              heading(item['name']),
              Text(
                "${item['days']} jours à compter de la validation du paiement. Aucun débit automatique.",
              ),
              const SizedBox(height: 12),
              CheckoutChoice(methods: methods, amount: item['quote']),
            ],
          ),
        ),
      );
      if (!mounted || method == null || session != widget.api.sessionId || busy)
        return;
    }
    setState(() {
      busy = true;
      error = null;
      redirect = null;
      redirectFor = null;
    });
    try {
      final Data payment = await widget.api.call(
        "me/plans/${item['id']}/payment",
        {
          'version': item['version'],
          'action': first ? 'start' : 'check',
          if (first) ...{'amount': item['quote'], 'method': method},
        },
      );
      if (!mounted || session != widget.api.sessionId) return;
      if (payment['status'] == 'pending' && payment['redirect'] is String) {
        redirect = checkoutLink(payment['redirect']);
        redirectFor = item['id'];
      }
      result = null;
      final Data updated = await widget.api.call('$base?page=$page');
      if (!mounted || session != widget.api.sessionId) return;
      result = updated;
    } on SessionExpired {
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      // A lost response can follow a successful charge. Never retry a POST on its own.
      result = null;
      error =
          'Vérifiez l’état de la demande avec Actualiser avant toute autre action.';
    } finally {
      if (mounted) {
        setState(() => busy = false);
        top();
      }
    }
  }

  Future<void> launchPayment(Uri url) async {
    try {
      if (await launchUrl(
        url,
        mode: LaunchMode.externalApplication,
        webOnlyWindowName: '_blank',
      ))
        return;
    } catch (_) {}
    if (mounted)
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Impossible d’ouvrir Jèko. Vérifiez les fenêtres bloquées.',
          ),
        ),
      );
  }

  List<Widget> paymentActions(Data item, List methods) {
    final status = item['payment'] ?? '';
    final open = item['open'] == true;
    final url = redirectFor == item['id'] ? redirect : null;
    final canStart = open && item['quote'] > 0 && status == '';
    return [
      if (canStart)
        if (methods.any(paymentNames.containsKey) && item['days'] is int)
          FilledButton.icon(
            onPressed: () => pay(item, methods: methods),
            icon: const Icon(Icons.lock_outline),
            label: Text("Régler ${money(item['quote'])} avec Jèko"),
          )
        else
          const Text(
            'Paiement en ligne indisponible. Ce devis ne donne aucun accès payant.',
          ),
      if (status == 'paid') const Text('Paiement vérifié par le serveur.'),
      if (status == 'failed')
        const Text(
          'Paiement refusé. Demandez un nouveau devis après avoir annulé celui-ci.',
        ),
      if (status == 'review')
        const Text(
          'Contrôle en cours. Ne payez pas une seconde fois. Contactez l’assistance si nécessaire.',
        ),
      if (status == 'pending') ...[
        const Text(
          'Après avoir autorisé le paiement chez Jèko, revenez ici et vérifiez le paiement. Si vous avez déjà payé, ne recommencez pas.',
        ),
        if (url != null && open)
          FilledButton.icon(
            onPressed: () => launchPayment(url),
            icon: const Icon(Icons.open_in_new),
            label: const Text('Ouvrir Jèko'),
          ),
      ],
      if (status == 'pending')
        OutlinedButton.icon(
          onPressed: () => pay(item),
          icon: const Icon(Icons.sync),
          label: const Text('Vérifier le paiement'),
        ),
      if (open && (status == '' || status == 'failed'))
        OutlinedButton(
          onPressed: () => confirm(item, 'cancel'),
          child: const Text('Annuler maintenant'),
        ),
    ];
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
        'Les abonnements existants conservent leurs conditions. Le décompte des heures et la limite d’enfants concernent les formules payées. Le sponsoring est descriptif.',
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

  Future<void> manage(String title, Widget desk) async {
    final current = widget.api.sessionId;
    final expired = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => Scaffold(
          appBar: AppBar(title: Text(title)),
          body: SafeArea(child: desk),
        ),
      ),
    );
    if (!mounted) return;
    if (expired == true || current != widget.api.sessionId) {
      Navigator.pop(context, true);
      return;
    }
    await load(number: page);
  }

  List<Widget> dashboard(Data data) {
    final stats = data['stats'];
    final history = List<Data>.from(data['history'] ?? []);
    final active = history.any(
      (e) =>
          e['open'] == true ||
          const ['pending', 'review'].contains(e['payment']),
    );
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
          'Pour une formule payante, confirmez chaque règlement. Aucun débit automatique.',
        ),
        Wrap(
          spacing: 8,
          children: [
            TextButton.icon(
              onPressed: () =>
                  manage('Renouvellement', RenewalDesk(api: widget.api)),
              icon: const Icon(Icons.autorenew),
              label: const Text('Renouvellement'),
            ),
          ],
        ),
        if (history.isNotEmpty) heading('Mes 10 dernières demandes'),
        for (final item in history)
          section([
            Text("${item['name']} · v${item['revision']}"),
            Text("${item['state']} · ${item['quote']} F CFA"),
            Text(
              "Échéance prévue le ${item['expires'].toString().substring(0, 10)}",
            ),
            ...paymentActions(item, data['methods'] ?? []),
            if (item['payment'] == 'paid')
              TextButton.icon(
                onPressed: () => manage(
                  'Remboursements',
                  PlanRefundDesk(api: widget.api, enrollment: item['id']),
                ),
                icon: const Icon(Icons.currency_exchange),
                label: const Text('Remboursements'),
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
          if (row['hours'] > 0 && row['price'] > 0) ...[
            Text("Forfait de ${row['hours']} h"),
            const Text(
              'Après paiement, utilisez vos heures pour les séances terminées et non réglées pendant la période. Le remboursement intégral peut être demandé avant la première utilisation.',
            ),
          ],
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
