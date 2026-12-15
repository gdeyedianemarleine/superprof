import 'dart:convert';
import 'package:file_picker/file_picker.dart';
import 'cms_desk.dart';
import 'platform_status.dart';
import 'payment_review.dart';
import 'billing_desk.dart';
import 'finance_monitor.dart';
import 'payout_desk.dart';
import 'incident_desk.dart';

import 'cost_ledger.dart';
import 'curriculum_desk.dart';

import 'verification_monitor.dart';
import 'tutor_invites.dart';
import 'marketing_optouts.dart';

import 'payment_options.dart';
import 'advisor_desk.dart';
import 'demand_report.dart';
import 'quality_insights.dart';
import 'report_templates.dart';

import 'duplicate_monitor.dart';
import 'finance_targets.dart';
import 'coverage_map.dart';
import 'account_records.dart';

import 'withdrawal_desk.dart';
import 'payout_history.dart';
import 'learning_monitor.dart';
import 'support_monitor.dart';

import 'plan_refund_desk.dart';
import 'subscription_monitor.dart';
import 'campaign_desk.dart';
import 'plan_desk.dart';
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
part 'permission_editor.dart';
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
  overview(
    'Synthèse',
    Icons.dashboard_outlined,
    'Activité générale et alertes',
  ),
  insights(
    'Indicateurs',
    Icons.query_stats_rounded,
    'Statistiques, tendances, export PDF et Excel',
  ),
  reservations(
    'Réservations',
    Icons.calendar_month_outlined,
    'Calendrier et historique des cours',
  ),
  finance(
    'Finances',
    Icons.account_balance_wallet_outlined,
    'Paiements, règlements et remboursements',
  ),
  coverage(
    'Couverture',
    Icons.travel_explore,
    'Demandes par commune et matière',
  ),
  zones('Secteurs', Icons.map_outlined, 'Zones et lieux desservis'),
  users(
    'Utilisateurs',
    Icons.people_outline,
    'Comptes parents et répétiteurs, candidatures',
  ),
  subjects('Catalogue', Icons.menu_book_outlined, 'Matières disponibles'),
  journal(
    'Journal',
    Icons.history_rounded,
    'Historique des interventions et accès',
  ),
  education(
    'Éducation',
    Icons.school_outlined,
    'Scolarisation et indicateurs nationaux',
  ),
  team(
    'Équipe',
    Icons.admin_panel_settings_outlined,
    'Personnel, rôles et droits',
  );

  const _Section(this.label, this.icon, this.hint);
  final IconData icon;
  final String hint;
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
  Future<void> openTool(String name) async {
    if (working) return;
    final next = _Section.values.where((item) => item.name == name).firstOrNull;
    if (next != null) {
      navigate(next);
      return;
    }
    final screen = switch (name) {
      'financeMonitor' => FinanceMonitor(api: widget.api),
      'withdrawals' => WithdrawalDesk(api: widget.api, admin: true),
      'payoutHistory' => PayoutHistory(api: widget.api, admin: true),
      'learning' => LearningMonitor(api: widget.api),
      'supportMonitor' => SupportMonitor(api: widget.api),
      'duplicates' => DuplicateMonitor(api: widget.api),
      'targets' => FinanceTargets(api: widget.api),
      'map' => CoverageMapDesk(api: widget.api, initialLayer: 'demand'),
      'familyRecords' => AccountRecords(api: widget.api, role: 'parent'),
      'tutorRecords' => AccountRecords(api: widget.api, role: 'teacher'),
      'methods' => PaymentOptions(api: widget.api, admin: true),
      'advisor' => AdvisorDesk(api: widget.api),
      'advisorSettings' => AdvisorDesk(api: widget.api, manage: true),
      'demand' => DemandReport(api: widget.api, section: 'activity'),
      'quality' => QualityInsights(api: widget.api, initialTab: 'reviews'),
      'templates' => ReportTemplates(api: widget.api),
      'verification' => VerificationMonitor(api: widget.api, admin: true),
      'newTutor' => TutorInvites(api: widget.api, admin: true),
      'editTutor' => TutorInvites(api: widget.api, admin: true, edit: true),
      'optouts' => MarketingOptouts(api: widget.api),
      'costLedger' => CostLedger(api: widget.api),
      'curriculum' => CurriculumDesk(api: widget.api, admin: true),
      'incidents' => IncidentDesk(api: widget.api, admin: true),
      'payouts' => PayoutDesk(api: widget.api),
      'planRefunds' => PlanRefundDesk(api: widget.api),
      'billing' => BillingDesk(api: widget.api, admin: true),
      'subscriptions' => SubscriptionMonitor(api: widget.api),
      'paymentReview' => PaymentReview(api: widget.api),
      'status' => PlatformStatus(api: widget.api),
      'cms' => CmsDesk(api: widget.api),
      'jobs' => RecruitmentDesk(api: widget.api),
      'campaigns' => CampaignDesk(api: widget.api, admin: true),
      'plans' => PlanDesk(api: widget.api, admin: true),
      _ => null,
    };
    if (screen == null) return;
    final session = widget.api.sessionId;
    final expired = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => Scaffold(
          appBar: AppBar(title: Text(_tools[name]!.label)),
          body: SafeArea(child: screen),
        ),
      ),
    );
    if (mounted && session == widget.api.sessionId && expired == true)
      widget.onExpired?.call();
  }

  Future<void> findTool() async {
    final session = widget.api.sessionId;
    final chosen = await showDialog<String>(
      context: context,
      builder: (_) => _ToolSearch(selected: section.name),
    );
    if (!mounted || chosen == null || session != widget.api.sessionId) return;
    openTool(chosen);
  }

  Widget desktopNavigation() => Padding(
    padding: const EdgeInsets.fromLTRB(16, 16, 0, 16),
    child: panel(
      SingleChildScrollView(
        primary: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final group in _toolGroups.entries) ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 14, 4, 6),
                child: bold(group.key, 13, muted),
              ),
              for (final name in group.value)
                Semantics(
                  selected: section.name == name,
                  child: TextButton(
                    style: TextButton.styleFrom(
                      backgroundColor: name == section.name
                          ? mint
                          : Colors.transparent,
                      alignment: Alignment.centerLeft,
                      minimumSize: const Size(48, 44),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 8,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    onPressed: working ? null : () => openTool(name),
                    child: Row(
                      children: [
                        Icon(
                          _tools[name]!.icon,
                          size: 20,
                          color: section.name == name ? green : muted,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: bold(
                            _tools[name]!.label,
                            14,
                            section.name == name ? green : ink,
                          ),
                        ),
                        if (_desks.containsKey(name))
                          const Icon(
                            Icons.open_in_new_rounded,
                            size: 15,
                            color: muted,
                          ),
                      ],
                    ),
                  ),
                ),
            ],
          ],
        ),
      ),
      padding: 8,
    ),
  );

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final scale = MediaQuery.textScalerOf(context);
      final desktop = box.maxWidth >= 1040 && scale.scale(14) <= 18;
      final tablet = box.maxWidth >= 680 && scale.scale(14) <= 18;
      final compact = box.maxWidth < 520 && scale.scale(16) >= 24;
      final content = ListView(
        controller: scroll,
        padding: const EdgeInsets.all(16),
        children: [
          Row(
            children: [
              Expanded(
                child: bold(
                  compact || box.maxWidth < 400 ? 'Admin' : 'Administration',
                  compact ? 17 : 22,
                ),
              ),
              if (tablet)
                TextButton.icon(
                  style: TextButton.styleFrom(
                    backgroundColor: mint,
                    foregroundColor: green,
                    minimumSize: const Size(48, 48),
                  ),
                  onPressed: working ? null : findTool,
                  icon: const Icon(Icons.search_rounded),
                  label: const Text('Chercher un outil'),
                )
              else
                IconButton.filledTonal(
                  tooltip: 'Chercher un outil',
                  style: IconButton.styleFrom(
                    backgroundColor: mint,
                    foregroundColor: green,
                  ),
                  onPressed: working ? null : findTool,
                  icon: const Icon(Icons.search_rounded),
                ),
              PopupMenuButton<String>(
                tooltip: 'Autres outils',
                enabled: !working,
                icon: const Icon(Icons.apps_outlined),
                itemBuilder: (_) => [
                  for (final item in [_Section.insights, _Section.reservations])
                    CheckedPopupMenuItem(
                      value: item.name,
                      checked: section == item,
                      child: Text(item.label),
                    ),
                  for (final item in [
                    for (final group in _toolGroups.values)
                      for (final name in group)
                        if (_desks.containsKey(name))
                          MapEntry(name, _desks[name]!),
                  ])
                    PopupMenuItem(
                      value: item.key,
                      child: Row(
                        children: [
                          Icon(item.value.icon, color: green, size: 20),
                          gap,
                          Flexible(child: Text(item.value.label)),
                        ],
                      ),
                    ),
                ],
                onSelected: openTool,
              ),
              IconButton(
                tooltip: 'Actualiser',
                onPressed: working ? null : () => refresh(),
                icon: const Icon(Icons.refresh),
              ),
            ],
          ),
          space,
          if (!desktop) ...[
            panel(
              Wrap(
                spacing: 2,
                runSpacing: compact ? 0 : 4,
                alignment: WrapAlignment.spaceEvenly,
                children: [
                  for (final item in _Section.values)
                    if (tablet ||
                        item == section ||
                        ![
                          _Section.insights,
                          _Section.reservations,
                        ].contains(item))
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
                          onPressed: working ? null : () => navigate(item),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (tablet) ...[
                                Icon(
                                  _tools[item.name]!.icon,
                                  size: 18,
                                  color: section == item ? Colors.white : green,
                                ),
                                gap,
                              ],
                              Flexible(
                                child: bold(
                                  item.label,
                                  14,
                                  section == item ? Colors.white : ink,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                ],
              ),
              padding: 4,
              radius: 16,
            ),
            space,
          ],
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
      );
      if (!desktop) return content;
      return Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1440),
          child: Row(
            textDirection: TextDirection.rtl,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(child: content),
              SizedBox(width: 268, child: desktopNavigation()),
            ],
          ),
        ),
      );
    },
  );
}

const _toolGroups = {
  'Pilotage': [
    'overview',
    'insights',
    'finance',
    'reservations',
    'demand',
    'supportMonitor',
    'incidents',
  ],
  'Personnes et accès': [
    'users',
    'team',
    'journal',
    'verification',
    'tutorRecords',
    'familyRecords',
    'newTutor',
    'editTutor',
    'jobs',
  ],
  'Suivi financier': [
    'financeMonitor',
    'targets',
    'payouts',
    'payoutHistory',
    'withdrawals',
    'paymentReview',
    'costLedger',
    'methods',
    'duplicates',
    'billing',
    'planRefunds',
  ],
  'Pédagogie': [
    'subjects',
    'education',
    'curriculum',
    'learning',
    'templates',
    'quality',
  ],
  'Offre et territoire': ['coverage', 'map', 'zones', 'plans', 'subscriptions'],
  'Communication': ['cms', 'campaigns', 'optouts'],
  'Administration technique': ['status', 'advisor', 'advisorSettings'],
};

typedef _Tool = ({IconData icon, String label, String hint});
final Map<String, _Tool> _tools = {
  for (final item in _Section.values)
    item.name: (label: item.label, icon: item.icon, hint: item.hint),
  ..._desks,
};
const Map<String, _Tool> _desks = {
  'financeMonitor': (
    label: 'Supervision financière',
    icon: Icons.monitor_heart_outlined,
    hint: 'Soldes, remboursements et état des renouvellements',
  ),
  'withdrawals': (
    label: 'Demandes de retrait',
    icon: Icons.payments_outlined,
    hint: 'Examiner les demandes des répétiteurs',
  ),
  'payoutHistory': (
    label: 'Historique des reversements',
    icon: Icons.history,
    hint: 'Versements confirmés et pièces par période',
  ),
  'learning': (
    label: 'Suivi pédagogique',
    icon: Icons.school_outlined,
    hint: 'Dossiers, diagnostics et progression par période',
  ),
  'supportMonitor': (
    label: 'Suivi de l’assistance',
    icon: Icons.support_agent,
    hint: 'Tickets, délais et réaffectation',
  ),
  'duplicates': (
    label: 'Paiements en double',
    icon: Icons.difference_outlined,
    hint: 'Contrôler les opérations à rapprocher',
  ),
  'targets': (
    label: 'Budgets mensuels',
    icon: Icons.savings_outlined,
    hint: 'Objectifs de commission et écarts',
  ),
  'map': (
    label: 'Carte de couverture',
    icon: Icons.map_outlined,
    hint: 'Offre, demande et rapport anonymisé',
  ),
  'familyRecords': (
    label: 'Dossiers familles',
    icon: Icons.family_restroom,
    hint: 'Profil familial et activité',
  ),
  'tutorRecords': (
    label: 'Dossiers répétiteurs',
    icon: Icons.badge_outlined,
    hint: 'Offres, prestations et modifications',
  ),
  'methods': (
    label: 'Moyens de paiement',
    icon: Icons.credit_card,
    hint: 'Carte bancaire et disponibilité de Jèko',
  ),
  'advisor': (
    label: 'Assistant IA',
    icon: Icons.auto_awesome_outlined,
    hint: 'Préparer des brouillons à vérifier',
  ),
  'advisorSettings': (
    label: 'Configuration de l’assistant',
    icon: Icons.settings_outlined,
    hint: 'Activer le service par rôle et suivre les usages',
  ),
  'demand': (
    label: 'Rapport des réservations',
    icon: Icons.show_chart,
    hint: 'Activité, demandes et prévisions',
  ),
  'quality': (
    label: 'Qualité des séances',
    icon: Icons.reviews_outlined,
    hint: 'Indicateurs des avis et rapports',
  ),
  'templates': (
    label: 'Modèles de rapports',
    icon: Icons.article_outlined,
    hint: 'Consignes pédagogiques et versions',
  ),
  'verification': (
    label: 'Suivi des candidatures',
    icon: Icons.verified_outlined,
    hint: 'Vérifier les affectations des dossiers',
  ),
  'newTutor': (
    label: 'Inviter un répétiteur',
    icon: Icons.person_add_outlined,
    hint: 'Demander une candidature à un compte vérifié',
  ),
  'editTutor': (
    label: 'Proposer une modification',
    icon: Icons.manage_accounts_outlined,
    hint: 'Langue de cours avec accord du répétiteur',
  ),
  'optouts': (
    label: 'Désabonnements',
    icon: Icons.unsubscribe_outlined,
    hint: 'Contrôler les demandes de retrait du consentement',
  ),
  'costLedger': (
    label: 'Journal des charges',
    icon: Icons.account_balance_outlined,
    hint: 'Dépenses, fiscalité et résultat indicatif',
  ),
  'curriculum': (
    label: 'Référentiel scolaire',
    icon: Icons.menu_book_outlined,
    hint: 'Programmes, établissements et examens',
  ),
  'incidents': (
    label: 'Signalements confidentiels',
    icon: Icons.health_and_safety_outlined,
    hint: 'Protection des mineurs et suivi des incidents',
  ),
  'payouts': (
    label: 'Reversements et commissions',
    icon: Icons.account_balance_wallet_outlined,
    hint: 'Contrôler les montants à verser aux répétiteurs',
  ),
  'planRefunds': (
    label: 'Remboursements des abonnements',
    icon: Icons.currency_exchange_outlined,
    hint: 'Demandes, décisions et suivi des versements',
  ),
  'billing': (
    label: 'Facturation',
    icon: Icons.receipt_long_outlined,
    hint: 'Reçus PDF, avoirs, export comptable CSV',
  ),
  'subscriptions': (
    label: 'Suivi des abonnements',
    icon: Icons.query_stats,
    hint: 'Encaissements, échéances et paiements à contrôler',
  ),
  'paymentReview': (
    label: 'Contrôle des paiements',
    icon: Icons.fact_check_outlined,
    hint: 'Jèko, commissions, échecs et anomalies',
  ),
  'status': (
    label: 'Supervision',
    icon: Icons.monitor_heart_outlined,
    hint: 'Serveur, disponibilité API, migrations et intégrations',
  ),
  'campaigns': (
    label: 'Campagnes',
    icon: Icons.campaign_outlined,
    hint: 'Annonces et lettres d’information, newsletter',
  ),
  'plans': (
    label: 'Formules',
    icon: Icons.subscriptions_outlined,
    hint: 'Abonnements, tarifs et remises',
  ),
  'cms': (
    label: 'Contenus',
    icon: Icons.article_outlined,
    hint: 'Pages et publications',
  ),
  'jobs': (
    label: 'Recrutement',
    icon: Icons.work_outline,
    hint: 'Offres d’emploi et candidatures',
  ),
};

String _fold(String text) => text
    .toLowerCase()
    .trim()
    .replaceAll(RegExp('[èéêë]'), 'e')
    .replaceAll(RegExp('[âàä]'), 'a')
    .replaceAll(RegExp('[îï]'), 'i')
    .replaceAll(RegExp('[ôö]'), 'o')
    .replaceAll(RegExp('[ûùü]'), 'u')
    .replaceAll('ç', 'c');

class _ToolSearch extends StatefulWidget {
  const _ToolSearch({required this.selected});
  final String selected;
  @override
  State<_ToolSearch> createState() => _ToolSearchState();
}

class _ToolSearchState extends State<_ToolSearch> {
  String term = '';
  @override
  Widget build(BuildContext context) {
    final terms = _fold(term).split(RegExp(r'\s+'));
    final matches = _tools.entries.where((e) {
      final haystack = _fold('${e.value.label} ${e.value.hint}');
      return terms.every(haystack.contains);
    }).toList();
    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 20),
      backgroundColor: Colors.white,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 540, maxHeight: 540),
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 12, 4, 12),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      autofocus: true,
                      textInputAction: TextInputAction.search,
                      decoration: InputDecoration(
                        hintText: 'Chercher un outil',
                        prefixIcon: const Icon(Icons.search_rounded),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(16),
                          borderSide: BorderSide.none,
                        ),
                        filled: true,
                        fillColor: paper,
                      ),
                      onChanged: (text) => setState(() => term = text),
                      onSubmitted: (_) {
                        if (matches.isNotEmpty)
                          Navigator.pop(context, matches.first.key);
                      },
                    ),
                  ),
                  const CloseButton(),
                ],
              ),
            ),
            const Divider(height: 1),
            Expanded(
              child: ListView(
                key: ValueKey(term),
                padding: const EdgeInsets.all(10),
                children: [
                  if (matches.isEmpty)
                    Padding(
                      padding: const EdgeInsets.all(14),
                      child: txt(
                        'Aucun outil trouvé. Essayez « paiement » ou « calendrier ».',
                      ),
                    ),
                  for (final match in matches)
                    ListTile(
                      leading: Icon(match.value.icon, color: green),
                      selected: match.key == widget.selected,
                      selectedTileColor: mint,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                      title: bold(match.value.label, 15),
                      subtitle: txt(match.value.hint, 13, muted),
                      onTap: () => Navigator.pop(context, match.key),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
