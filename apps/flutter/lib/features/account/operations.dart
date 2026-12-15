import 'dart:convert';
import 'package:file_picker/file_picker.dart';
import 'cms_desk.dart';
import 'recruitment_desk.dart';
import 'package:flutter/material.dart';
import '../../network.dart';
import '../../ui.dart';
import 'education.dart';
import 'reconciliation.dart';
import 'refund_requests.dart';

part 'dashboard.dart';
part 'insights.dart';
part 'reservation_agenda.dart';
part 'coverage.dart';
part 'access.dart';
part 'personnel.dart';
part 'service_zones.dart';

class OperationsPanel extends StatefulWidget {
  const OperationsPanel({
    super.key,
    required this.api,
    this.onExpired,
    this.initialSection,
  });
  final String? initialSection;
  final Api api;
  final VoidCallback? onExpired;
  @override
  State<OperationsPanel> createState() => _OperationsPanelState();
}

enum _Section {
  overview('Synthèse'),
  insights('Indicateurs'),
  reservations('Réservations'),
  finance('Finances'),
  coverage('Couverture'),
  zones('Secteurs'),
  users('Utilisateurs'),
  subjects('Catalogue'),
  journal('Journal'),
  education('Éducation'),
  team('Équipe');

  const _Section(this.label);
  final String label;
}

class _OperationsPanelState extends State<OperationsPanel> {
  _Section section = _Section.overview;
  Data? snapshot;
  String? reservationState, reservationFlag, reservationSubject;
  DateTimeRange? agendaRange;
  int page = 1;
  String? status, role, financialStatus;
  String? coverageArea, coverageSubject;
  String query = '';
  String? accountScope, teamRole, teamStatus;
  bool dual = false;
  bool get team => section == _Section.team;
  void filterSubjects(String value, bool? active) => setState(() {
    subjectQuery = value;
    subjectActive = active;
  });
  String subjectQuery = '';
  bool? subjectActive;
  DateTimeRange? range;
  final prefix = TextEditingController();
  final scroll = ScrollController();

  @override
  void dispose() {
    prefix.dispose();
    scroll.dispose();
    super.dispose();
  }

  void navigate(_Section item) {
    if (working || section == item) return;
    section = item;
    page = 1;
    refresh();
  }

  String get accountsUrl => Uri(
    path: 'admin/accounts',
    queryParameters: {
      'page': '$page',
      if (team) ...{
        'scope': dual ? 'dual' : 'staff',
        if (teamRole != null) 'role': teamRole!,
        if (teamStatus != null) 'status': teamStatus!,
      } else ...{
        if (accountScope != null) 'scope': accountScope!,
        if (role != null) 'role': role!,
        if (status != null) 'status': status!,
        if (query.isNotEmpty) 'q': query,
      },
    },
  ).toString();

  String get financeUrl => Uri(
    path: 'admin/finance',
    queryParameters: {
      'page': '$page',
      if (financialStatus != null && section == _Section.finance)
        'status': financialStatus!,
      if (range != null) ...{
        'start': _iso(range!.start),
        'end': _iso(range!.end),
      },
    },
  ).toString();
  bool get journal => section == _Section.journal;
  bool working = false, truncated = false;
  Data? education;
  String? error, agent, operation, day;
  List rows = [], agents = [], operations = [];
  String get auditUrl {
    final query = <String, String>{
      if (day != null) 'date': day!,
      if (agent != null) 'agent': agent!,
      if (operation != null) 'operation': operation!,
    };
    return Uri(
      path: 'admin/audit',
      queryParameters: query.isEmpty ? null : query,
    ).toString();
  }

  @override
  void initState() {
    super.initState();
    section =
        _Section.values
            .where((item) => item.name == widget.initialSection)
            .firstOrNull ??
        _Section.overview;
    refresh();
  }

  Future<void> refresh({Data? update, String? create}) async {
    if (working) return;
    if (scroll.hasClients) scroll.jumpTo(0);
    final session = widget.api.sessionId;
    bool alive() => mounted && widget.api.sessionId == session;
    setState(() {
      working = true;
      error = null;
      rows = [];
      education = null;
      snapshot = null;
    });
    try {
      if (create != null) {
        await widget.api.call('admin/subjects', {'title': create});
        if (!alive()) return;
      }
      if (update != null) {
        await widget.api.call("admin/subjects/${update['id']}", {
          'active': !update['active'],
          'version': update['version'],
        });
        if (!alive()) return;
      }
      if (section == _Section.overview) {
        // Garder le catalogue disponible même si les statistiques sont indisponibles.
        try {
          rows = await widget.api.call('admin/subjects');
        } on SessionExpired {
          rethrow;
        } catch (_) {
          rows = [];
        }
        if (!alive()) return;
      }
      final response = await widget.api.call(switch (section) {
        _Section.overview || _Section.finance => financeUrl,
        _Section.users || _Section.team => accountsUrl,
        _Section.coverage => coverageUrl,
        _Section.insights => insightsUrl,
        _Section.reservations => agendaUrl,
        _Section.zones => 'admin/zones',
        _Section.journal => auditUrl,
        _Section.subjects => 'admin/subjects',
        _Section.education => 'admin/education',
      });
      if (!alive()) return;
      if (section == _Section.education) {
        education = response as Data;
      } else if ([
        _Section.overview,
        _Section.insights,
        _Section.reservations,
        _Section.finance,
        _Section.coverage,
        _Section.users,
        _Section.team,
      ].contains(section)) {
        if (response['fixture'] == true ||
            (response['items'] is List &&
                (response['items'] as List).whereType<Map>().any(
                  (row) => row['fixture'] == true,
                ))) {
          throw const FormatException();
        }
        snapshot = response as Data;
        if (snapshot!['page'] is int) page = snapshot!['page'];
      } else if (journal) {
        rows = response['items'];
        agents = response['agents'];
        operations = response['operations'];
        truncated = response['truncated'];
      } else {
        rows = response;
      }
    } on SessionExpired {
      if (mounted) {
        error = 'Session terminée. Reconnectez-vous.';
        widget.onExpired?.call();
      }
    } catch (e) {
      if (alive())
        error = e == 'Administration interdite.'
            ? 'Accès réservé à l’administration.'
            : create != null
            ? (e is String ? e : 'Ajout non confirmé. Actualisez le catalogue.')
            : update == null
            ? 'Chargement impossible. Vérifiez votre connexion.'
            : 'Modification non confirmée. Actualisez pour vérifier l’état de la matière.';
    } finally {
      if (mounted) setState(() => working = false);
    }
  }

  Future<void> addSubject() async {
    String name = '';
    final session = widget.api.sessionId;
    final title = await showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, update) => AlertDialog(
          scrollable: true,
          title: bold('Ajouter une matière', 20),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              txt(
                'La matière sera immédiatement proposée aux familles et aux répétiteurs.',
              ),
              space,
              TextField(
                autofocus: true,
                maxLength: 80,
                decoration: const InputDecoration(
                  labelText: 'Nom de la matière',
                ),
                onChanged: (value) => update(() => name = value.trim()),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Annuler'),
            ),
            button(
              'Publier',
              name.length < 2 ? null : () => Navigator.pop(ctx, name),
            ),
          ],
        ),
      ),
    );
    if (title != null && mounted && widget.api.sessionId == session)
      await refresh(create: title);
  }

  Future<void> toggle(Data item) async {
    final active = item['active'] as bool;
    final verb = active ? 'Désactiver' : 'Réactiver';
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        scrollable: true,
        title: bold("$verb ${item['title']} ?", 20),
        content: txt(
          active
              ? 'La matière disparaîtra des recherches et des nouvelles offres. Les réservations existantes seront conservées.'
              : 'La matière sera de nouveau disponible pour les offres et recherches.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Annuler'),
          ),
          button('Confirmer', () => Navigator.pop(ctx, true)),
        ],
      ),
    );
    if (confirm == true && mounted) await refresh(update: item);
  }

  Widget subjectCard(Data item) {
    final active = item['active'] as bool;
    return panel(
      Wrap(
        spacing: 16,
        runSpacing: 12,
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              bold(item['title'], 18),
              gap,
              badge(
                active ? 'Active' : 'Inactive',
                bg: active ? mint : paper,
                fg: active ? green : muted,
              ),
            ],
          ),
          button(
            active ? 'Désactiver' : 'Réactiver',
            () => toggle(item),
            secondary: true,
          ),
        ],
      ),
      padding: 16,
    );
  }

  Widget eventCard(Data row) {
    final d = DateTime.parse(row['created']).toUtc();
    return panel(
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          bold(row['operation']),
          gap,
          txt(
            "${row['agent']} · ${two(d.day)}/${two(d.month)}/${d.year} à ${two(d.hour)} h ${two(d.minute)}",
            14,
            muted,
          ),
        ],
      ),
      padding: 16,
    );
  }

  Widget selector(
    String label,
    String? value,
    Map<String, String> values,
    ValueChanged<String?> apply,
  ) {
    return DropdownButtonFormField<String>(
      key: ValueKey((label, value)),
      initialValue: values.containsKey(value) ? value : '',
      decoration: InputDecoration(labelText: label),
      isExpanded: true,
      items: [
        const DropdownMenuItem(value: '', child: Text('Tous les choix')),
        for (final entry in values.entries)
          DropdownMenuItem(
            value: entry.key,
            child: Text(entry.value, overflow: TextOverflow.ellipsis),
          ),
      ],
      onChanged: working
          ? null
          : (v) {
              apply(v == '' ? null : v);
              refresh();
            },
    );
  }

  Future<void> dateFilter() async {
    final today = DateTime.now().toUtc();
    final d = await showDatePicker(
      context: context,
      initialDate: day == null ? today : DateTime.parse(day!),
      firstDate: DateTime(2000),
      lastDate: today,
      helpText: 'Jour à Abidjan',
      confirmText: 'Filtrer',
      cancelText: 'Annuler',
    );
    if (d == null || !mounted) return;
    day = '${d.year}-${two(d.month)}-${two(d.day)}';
    await refresh();
  }

  Widget filters() => panel(
    Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        selector('Agent', agent, {
          for (final a in agents) a['id']: a['name'],
        }, (v) => agent = v),
        space,
        selector('Opération', operation, {
          for (final op in operations) op: op,
        }, (v) => operation = v),
        gap,
        Wrap(
          spacing: 12,
          children: [
            button(
              day ?? 'Toutes les dates',
              working ? null : dateFilter,
              secondary: true,
              icon: Icons.calendar_today_outlined,
            ),
            TextButton(
              onPressed: working
                  ? null
                  : () {
                      day = agent = operation = null;
                      refresh();
                    },
              child: const Text('Réinitialiser'),
            ),
          ],
        ),
      ],
    ),
    padding: 16,
  );
  @override
  Widget build(BuildContext context) {
    final compact =
        MediaQuery.sizeOf(context).width < 520 &&
        MediaQuery.textScalerOf(context).scale(16) >= 24;
    const more = [_Section.insights, _Section.reservations];
    final wide = MediaQuery.sizeOf(context).width >= 1000;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 1050),
        child: ListView(
          controller: scroll,
          padding: const EdgeInsets.all(16),
          children: [
            Row(
              children: [
                Expanded(
                  child: bold(
                    compact ? 'Admin' : 'Administration',
                    compact ? 19 : 24,
                  ),
                ),
                PopupMenuButton<String>(
                  tooltip: 'Autres outils',
                  enabled: !working,
                  icon: const Icon(Icons.apps_outlined),
                  itemBuilder: (_) => [
                    for (final item in more)
                      CheckedPopupMenuItem(
                        value: item.name,
                        checked: section == item,
                        child: Text(item.label),
                      ),
                    const PopupMenuItem(value: 'cms', child: Text('Contenus')),
                    const PopupMenuItem(
                      value: 'jobs',
                      child: Text('Recrutement'),
                    ),
                  ],
                  onSelected: (value) {
                    final item = more
                        .where((item) => item.name == value)
                        .firstOrNull;
                    if (item != null) {
                      navigate(item);
                      return;
                    }
                    final cms = value == 'cms';
                    Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => Scaffold(
                          appBar: AppBar(
                            title: Text(cms ? 'Contenus' : 'Recrutement'),
                          ),
                          body: SafeArea(
                            child: cms
                                ? CmsDesk(api: widget.api)
                                : RecruitmentDesk(api: widget.api),
                          ),
                        ),
                      ),
                    );
                  },
                ),
                IconButton(
                  tooltip: 'Actualiser',
                  onPressed: working ? null : () => refresh(),
                  icon: const Icon(Icons.refresh),
                ),
              ],
            ),
            space,
            panel(
              Wrap(
                spacing: 2,
                runSpacing: compact ? 0 : 4,
                alignment: WrapAlignment.spaceEvenly,
                children: [
                  for (final item in _Section.values)
                    if (wide || !more.contains(item))
                      Semantics(
                        selected: section == item,
                        child: TextButton(
                          style: TextButton.styleFrom(
                            backgroundColor: section == item
                                ? green
                                : Colors.transparent,
                            minimumSize: const Size(48, 48),
                            padding: EdgeInsets.symmetric(
                              horizontal: compact ? 4 : 10,
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                          onPressed: working
                              ? null
                              : () {
                                  navigate(item);
                                },
                          child: bold(
                            item.label,
                            14,
                            section == item ? Colors.white : ink,
                          ),
                        ),
                      ),
                ],
              ),
              padding: 4,
              radius: 16,
            ),
            space,
            if (journal || section == _Section.subjects) ...[
              txt(
                journal
                    ? 'Interventions du personnel · heure d’Abidjan'
                    : 'Gérez les matières disponibles pour les nouvelles offres.',
                14,
                muted,
              ),
              space,
            ],
            if (section == _Section.subjects) ...[
              button(
                'Ajouter une matière',
                working ? null : addSubject,
                icon: Icons.add,
              ),
              space,
            ],
            if (journal) ...[filters(), space],
            if (section == _Section.users) ...[userFilters(), space],
            if (team) ...[teamFilters(), space],
            if (section == _Section.finance ||
                section == _Section.insights ||
                section == _Section.coverage ||
                section == _Section.overview) ...[
              periodFilters(),
              space,
            ],
            if (working)
              const LinearProgressIndicator()
            else if (error != null) ...[
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Semantics(
                    liveRegion: true,
                    child: txt(error!, 15, const Color(0xffa12a34)),
                  ),
                  gap,
                  button('Réessayer', () => refresh()),
                ],
              ),
              if (section == _Section.reservations) resetAgendaButton(),
              if (section == _Section.coverage && coverageFiltered)
                clearCoverageButton(),
              if (section == _Section.overview && rows.isNotEmpty) ...[
                space,
                bold('Matières disponibles'),
                gap,
                for (final item in rows) ...[subjectCard(item), gap],
              ],
            ] else if (snapshot != null) ...[
              if (team || section == _Section.users)
                ...userList(snapshot!)
              else if (section == _Section.overview)
                ...overview(snapshot!)
              else if (section == _Section.reservations)
                ...agenda(snapshot!)
              else if (section == _Section.insights)
                ...insights(snapshot!)
              else if (section == _Section.coverage)
                ...coverageReport(snapshot!)
              else
                ...finance(snapshot!),
            ] else if (education != null)
              EducationView(snapshot: education!)
            else if (section == _Section.zones)
              ZoneManager(
                api: widget.api,
                rows: rows,
                onRefresh: () => refresh(),
                onExpired: widget.onExpired,
              )
            else if (section == _Section.subjects)
              ...catalogue()
            else if (rows.isEmpty)
              txt(
                journal
                    ? 'Aucune opération pour ces critères.'
                    : 'Aucune matière dans le catalogue.',
              )
            else ...[
              if (journal && truncated) ...[
                txt(
                  '100 dernières opérations affichées. Affinez les filtres pour retrouver une intervention.',
                  14,
                ),
                space,
              ],
              for (final row in rows) ...[
                journal ? eventCard(row) : subjectCard(row),
                gap,
              ],
            ],
          ],
        ),
      ),
    );
  }
}
