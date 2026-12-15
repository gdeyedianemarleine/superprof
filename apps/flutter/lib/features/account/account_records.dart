import 'package:flutter/material.dart';

import '../../network.dart';
import '../../ui.dart';

const _root = 'admin/account-records';
const _sections = {
  'profile': 'Synthèse',
  'services': 'Prestations',
  'changes': 'Modifications',
};
const _purposes = {
  'support': 'Assistance',
  'audit': 'Contrôle interne',
  'dispute': 'Litige',
};
const _roles = {'teacher': 'Répétiteurs', 'parent': 'Parents'};

String _alias(String id) =>
    id.replaceAll('-', '').substring(0, 10).toUpperCase();

class AccountRecords extends StatefulWidget {
  const AccountRecords({
    super.key,
    required this.api,
    this.role = 'teacher',
    this.section = 'profile',
  });
  final Api api;
  final String role, section;

  @override
  State<AccountRecords> createState() => _AccountRecordsState();
}

class _AccountRecordsState extends State<AccountRecords> {
  late final String session;
  late String role, section;
  final query = TextEditingController();
  String? account, reason, problem;
  String prefix = '';
  Data? result;
  int page = 1, directoryPage = 1;
  bool busy = false;
  final scroll = ScrollController();

  @override
  void initState() {
    super.initState();
    session = widget.api.sessionId;
    role = widget.role;
    section = widget.section;
    load(1);
  }

  @override
  void dispose() {
    query.dispose();
    scroll.dispose();
    super.dispose();
  }

  Future<void> load(int target) async {
    if (busy) return;
    setState(() {
      busy = true;
      page = target;
      result = null;
      problem = null;
    });
    if (scroll.hasClients) scroll.jumpTo(0);
    try {
      if (session != widget.api.sessionId) throw SessionExpired();
      final Data response;
      if (account == null) {
        directoryPage = target;
        final suffix = prefix.isEmpty ? '' : '&q=$prefix';
        response = await widget.api.call(
          '$_root?role=$role&page=$target$suffix',
        );
      } else {
        response = await widget.api.call('$_root/$account/open', {
          'section': section,
          'reason': reason,
          'page': target,
          'role': role,
        });
      }
      if (!mounted) return;
      if (session != widget.api.sessionId) throw SessionExpired();
      setState(() {
        result = response;
        page = response['page'];
        if (account == null) directoryPage = page;
        busy = false;
      });
    } catch (e) {
      if (!mounted) return;
      if (e is SessionExpired || session != widget.api.sessionId) {
        Navigator.of(context).pop(true);
        return;
      }
      setState(() {
        busy = false;
        problem = e is String ? e : 'Consultation indisponible.';
      });
    }
  }

  void search() {
    if (busy) return;
    final value = query.text.trim().toLowerCase();
    if (value.isNotEmpty &&
        !RegExp(
          r'^(?:[a-f0-9]{4,32}|[a-f0-9]{8}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{12})$',
        ).hasMatch(value)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Saisissez au moins quatre caractères de la référence du compte.',
          ),
        ),
      );
      return;
    }
    prefix = value;
    load(1);
  }

  Future<void> choose(String id) async {
    final purpose = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        scrollable: true,
        title: const Text('Motif de consultation'),
        content: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            txt('Compte ${_alias(id)} · ${_sections[section]}'),
            gap,
            txt(
              'Chaque consultation est consignée dans le journal administratif.',
              14,
              muted,
            ),
            space,
            for (final item in _purposes.entries)
              OutlinedButton(
                onPressed: () => Navigator.pop(ctx, item.key),
                child: Text(item.value),
              ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Annuler'),
          ),
        ],
      ),
    );
    if (!mounted || purpose == null) return;
    account = id;
    reason = purpose;
    await load(1);
  }

  void back() {
    reason = account = null;
    load(directoryPage);
  }

  Widget header() {
    if (account != null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextButton.icon(
            onPressed: busy ? null : back,
            icon: const Icon(Icons.arrow_back),
            label: const Text('Liste des comptes'),
          ),
          bold('${_roles[role]} · ${_alias(account!)}', 18),
          gap,
          txt('Motif · ${_purposes[reason]}', 14, muted),
          space,
          Wrap(
            spacing: 6,
            runSpacing: 4,
            children: [
              for (final entry in _sections.entries)
                ChoiceChip(
                  label: Text(entry.value),
                  selected: section == entry.key,
                  onSelected: busy
                      ? null
                      : (_) {
                          section = entry.key;
                          load(1);
                        },
                ),
            ],
          ),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 8,
          children: [
            for (final entry in _roles.entries)
              ChoiceChip(
                label: Text(entry.value),
                selected: role == entry.key,
                onSelected: busy
                    ? null
                    : (_) {
                        role = entry.key;
                        section = 'profile';
                        prefix = '';
                        query.clear();
                        load(1);
                      },
              ),
          ],
        ),
        space,
        TextField(
          controller: query,
          enabled: !busy,
          autocorrect: false,
          enableSuggestions: false,
          textInputAction: TextInputAction.search,
          decoration: InputDecoration(
            labelText: 'Référence du compte',
            hintText: '4 caractères ou plus',
            suffixIcon: IconButton(
              tooltip: 'Effacer',
              icon: const Icon(Icons.clear),
              onPressed: () {
                query.clear();
                search();
              },
            ),
            border: const OutlineInputBorder(),
          ),
          onSubmitted: (_) => search(),
        ),
        gap,
        button('Rechercher', busy ? null : search, icon: Icons.search),
        space,
        txt(
          'Ouvrir la rubrique « ${_sections[section]} » nécessite un motif. Les noms et les coordonnées restent privés.',
          14,
          muted,
        ),
      ],
    );
  }

  Widget block(String label, String detail) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: panel(
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [bold(label), gap, txt(detail, 14, muted)],
      ),
      padding: 14,
    ),
  );

  List<Widget> teachingSummary(Data data) {
    final qualification = switch (data['diploma']) {
      'verified' => 'Justificatif validé',
      'submitted' => 'Justificatif reçu, validation non confirmée',
      'missing' => 'Aucun justificatif déposé',
      _ => 'Statut indisponible',
    };
    final minutes = data['weeklyMinutes'] as int?;
    final days = data['weeklyDays'] as int?;
    final communes = data['communes'] as List?;
    final minimum = data['minimumTeachers'] as int?;
    final duration = minutes == null || days == null
        ? 'Volume indisponible'
        : days == 0
        ? 'Aucune plage hebdomadaire déclarée'
        : '${minutes ~/ 60} h ${two(minutes % 60)} sur $days ${days > 1 ? "jours" : "jour"}';
    return [
      block('Diplôme', qualification),
      block(
        'Disponibilités habituelles',
        '$duration\nVolume déclaré hors exceptions et réservations.',
      ),
      block(
        'Communes desservies',
        [
          if (communes == null)
            'Synthèse indisponible'
          else if (communes.isEmpty)
            'Aucune commune affichable'
          else
            communes.join(' · '),
          if (minimum != null)
            'Seuls les secteurs comptant au moins $minimum répétiteurs actifs et validés sont pris en compte.',
        ].join('\n'),
      ),
    ];
  }

  List<Widget> rows(Data data) {
    if (account == null) {
      return [
        bold('Comptes trouvés · ${data["total"]}'),
        gap,
        for (final item in data['items']) ...[
          panel(
            Wrap(
              spacing: 18,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                bold(_alias(item['id'])),
                badge(
                  item['active'] ? 'Actif' : 'Suspendu',
                  bg: item['active'] ? mint : warm,
                ),
                button(
                  'Consulter',
                  busy ? null : () => choose(item['id']),
                  secondary: true,
                ),
              ],
            ),
            padding: 14,
          ),
          gap,
        ],
      ];
    }
    if (section == 'profile') {
      return [
        panel(
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              bold(
                data['active'] ? 'Compte actif' : 'Compte suspendu',
                18,
                green,
              ),
              gap,
              txt('Inscription · ${_date(data["created"])}'),
              txt(
                data['emailVerified'] ? 'E-mail vérifié' : 'E-mail non vérifié',
              ),
              if (role == 'teacher')
                txt('Candidature · ${data["validation"]}')
              else ...[
                txt('Enfants associés · ${data["children"]}'),
                gap,
                txt(
                  data['smsVerified'] == true
                      ? 'Session parent vérifiée par SMS'
                      : 'Aucune vérification SMS active confirmée',
                ),
                txt(
                  'Seules les sessions parent encore valides sont prises en compte.',
                  14,
                  muted,
                ),
              ],
              txt('Réservations · ${data["bookings"]}'),
              txt('Séances terminées · ${data["completed"]}'),
            ],
          ),
          color: mint,
        ),
        if (role == 'teacher') ...[
          space,
          ...teachingSummary(data),
          space,
          bold('Offres actives · ${data["total"]}'),
          gap,
          for (final offer in data['offers'])
            block(
              '${offer["subject"]} · ${offer["grade"]}',
              '${money(offer["hourly"])} CFA / h',
            ),
        ],
      ];
    }
    if (data['total'] == 0) return [txt('Aucune donnée pour cette rubrique.')];
    if (section == 'services') {
      return [
        for (final entry in data['services'])
          block(
            '${entry["subject"]} · ${entry["state"]}',
            _date(entry['start']),
          ),
      ];
    }
    return [
      txt(
        'Seules les modifications autorisées figurent dans cet historique.',
        14,
        muted,
      ),
      gap,
      for (final change in data['changes'])
        block(change['label'], _date(change['at'])),
    ];
  }

  String _date(String value) {
    final date = DateTime.parse(value).toUtc();
    return '${two(date.day)}/${two(date.month)}/${date.year} à ${two(date.hour)} h ${two(date.minute)} GMT';
  }

  @override
  Widget build(BuildContext context) {
    final data = session == widget.api.sessionId ? result : null;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 760),
        child: ListView(
          controller: scroll,
          padding: const EdgeInsets.all(16),
          children: [
            Row(
              children: [
                Expanded(child: bold('Dossiers administratifs', 22)),
                IconButton(
                  onPressed: busy ? null : () => load(page),
                  tooltip: 'Actualiser',
                  icon: const Icon(Icons.refresh),
                ),
              ],
            ),
            space,
            header(),
            space,
            if (busy) const LinearProgressIndicator(),
            if (problem != null) ...[
              txt(problem!),
              button('Réessayer', () => load(page)),
            ],
            if (data != null) ...[
              ...rows(data),
              if (data['pages'] > 1)
                Wrap(
                  alignment: WrapAlignment.center,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    IconButton(
                      tooltip: 'Page précédente',
                      onPressed: page > 1 ? () => load(page - 1) : null,
                      icon: const Icon(Icons.chevron_left),
                    ),
                    txt('$page / ${data["pages"]}'),
                    IconButton(
                      tooltip: 'Page suivante',
                      onPressed: page < data['pages']
                          ? () => load(page + 1)
                          : null,
                      icon: const Icon(Icons.chevron_right),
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
