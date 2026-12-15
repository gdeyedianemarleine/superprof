import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'features/guide.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'features/account/plan_desk.dart';
import 'features/booking/checkout_choice.dart';
import 'features/booking/quick_replies.dart';
import 'features/account/professional_desk.dart';
import 'features/account/public_tutor.dart';
import 'features/account/guardian_desk.dart';
import 'features/account/homework_desk.dart';
import 'features/account/agenda_desk.dart';
import 'features/account/price_history.dart';
import 'features/account/platform_status.dart';
import 'features/account/payment_review.dart';
import 'features/account/billing_desk.dart';
import 'features/account/plan_refund_desk.dart';
import 'features/account/allowance_desk.dart';
import 'features/account/subscription_monitor.dart';
import 'features/account/alert_center.dart';
import 'features/account/campaign_desk.dart';
import 'features/account/neighbourhood.dart';
import 'features/account/cms_desk.dart';
import 'features/account/library_desk.dart';
import 'features/account/recruitment_desk.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:file_picker/file_picker.dart';
import 'package:geolocator/geolocator.dart';
import 'network.dart';
import 'features/account/inbox.dart';
import 'package:url_launcher/url_launcher.dart';
import 'features/account/operations.dart';
import 'features/account/travel_estimate.dart';
import 'features/account/finance_monitor.dart';
import 'features/account/payout_desk.dart';
import 'features/account/incident_desk.dart';

import 'features/account/cost_ledger.dart';
import 'features/account/curriculum_desk.dart';
import 'features/account/teacher_goals.dart';
import 'features/account/study_goals.dart';
import 'features/account/whiteboard.dart';
import 'features/account/lesson_clock.dart';

import 'features/account/verification_monitor.dart';
import 'features/account/tutor_invites.dart';
import 'features/account/marketing_optouts.dart';

import 'features/account/payment_options.dart';
import 'features/account/advisor_desk.dart';
import 'features/account/demand_report.dart';
import 'features/account/quality_insights.dart';
import 'features/account/report_templates.dart';

import 'features/account/duplicate_monitor.dart';
import 'features/account/finance_targets.dart';
import 'features/account/coverage_map.dart';
import 'features/account/account_records.dart';
import 'features/account/learner_progress.dart';

import 'features/account/withdrawal_desk.dart';
import 'features/account/payout_history.dart';
import 'features/account/learning_monitor.dart';
import 'features/account/support_monitor.dart';
import 'features/account/review_desk.dart';

import 'features/account/refund_requests.dart';
import 'features/account/consent.dart';
import 'features/account/email.dart';
import 'features/account/schedule.dart';
import 'features/account/application.dart';
import 'features/account/offer_preview.dart';
import 'ui.dart';
import 'features/account/location_picker.dart';
import 'features/account/grade_field.dart';
import 'features/discovery/feed.dart';
import 'features/discovery/public_subjects.dart';
import 'features/discovery/national.dart';
import 'features/discovery/map.dart';
import 'features/account/privacy_export.dart';
export 'features/booking/checkout_choice.dart';

part 'features/discovery/shortlist.dart';
part 'features/discovery/history.dart';
part 'features/discovery/explorer.dart';
part 'features/account/account.dart';
part 'features/account/destinations.dart';
part 'features/booking/family_budget.dart';
part 'features/booking/school.dart';
part 'features/account/welcome.dart';
part 'features/account/public_pages.dart';
part 'features/account/tool_finder.dart';
part 'features/account/parent_home.dart';
part 'features/account/learner_details.dart';
part 'features/account/home_locations.dart';
part 'features/account/teacher_home.dart';
part 'features/account/language.dart';
part 'features/account/verification.dart';
part 'features/account/privacy.dart';
part 'features/account/recovery.dart';
part 'features/booking/booking.dart';
part 'features/booking/weekly.dart';
part 'features/booking/refunds.dart';
part 'features/booking/packages.dart';
part 'features/booking/materials.dart';
part 'features/discovery/waitlist.dart';
part 'features/booking/reschedule.dart';
part 'features/booking/assessment.dart';
part 'features/booking/dashboard.dart';
part 'features/booking/checkout.dart';
part 'features/booking/message_cases.dart';
part 'features/booking/moderation.dart';

final transport = Provider((ref) => Api());
void main() => runApp(const ProviderScope(child: Minprof()));

class Minprof extends StatelessWidget {
  const Minprof({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'MINPROF',
    debugShowCheckedModeBanner: false,
    theme: theme(),
    home: const Shell(),
  );
}

class Shell extends ConsumerStatefulWidget {
  const Shell({super.key});
  @override
  ConsumerState<Shell> createState() => AppState();
}

class AppState extends ConsumerState<Shell> with WidgetsBindingObserver {
  late final api = ref.read(transport);
  late final feed = Feed(api);
  late final inbox = Inbox(api);
  Data? me, child, home;
  List children = [], homes = [], bookings = [], admin = [], offers = [];
  String subject = 'Physique-chimie', language = '', problem = '';
  LessonFocus? lessonFocus;
  int duration = 90, budget = 1000000, radius = 5000, tab = 0;
  bool showMap = false, busy = false, ready = false;
  DateTime? start;
  Timer? refresh, gps;
  String? live;
  DateTime? until;
  Position? lastPosition;
  String adminSection = "overview";
  String entryPath = kIsWeb ? Uri.base.path : "/";
  bool foreground = true;
  int seq = 0, generation = 0;
  String get role => me?['role'] ?? '';
  bool english = false;
  bool get parent => role == 'parent';
  bool get teacher => role == 'teacher';
  bool get staff => !parent && !teacher;
  final lessonClocks = LessonClocks();
  final scroll = ScrollController();
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    boot();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    scroll.dispose();
    refresh?.cancel();
    inbox.dispose();
    feed.dispose();
    stopGps();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    foreground = state == AppLifecycleState.resumed;
    if (state != AppLifecycleState.resumed && gps != null) stopGps();
    if (state == AppLifecycleState.resumed && me != null && !busy) {
      unawaited(verifySession());
      if (api.sessionId.isNotEmpty) unawaited(inbox.sync());
    }
  }

  Future<void> verifySession() async {
    final current = generation;
    try {
      await api.call('me');
    } on SessionExpired {
      if (current != generation || !mounted) return;
      await reset();
      api.clearIdentity();
      say('Session terminée. Reconnectez-vous.');
    } catch (_) {
      /* La reprise réseau est assurée par Feed. */
    }
  }

  void change(VoidCallback f) {
    if (mounted) setState(f);
  }

  void say(Object e) {
    if (mounted)
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(e.toString())));
  }

  Future<void> run(Future<void> Function() f) async {
    if (busy) return;
    change(() => busy = true);
    try {
      await f();
    } on SessionExpired {
      await reset();
      api.clearIdentity();
      say('Session terminée. Reconnectez-vous.');
    } catch (e) {
      say(e);
    } finally {
      change(() => busy = false);
    }
  }

  static const apiReady = bool.fromEnvironment(
    'MINPROF_API_READY',
    defaultValue: true,
  );

  bool registrationAvailable = apiReady;

  Future<void> boot({bool retry = false}) async {
    if (!registrationAvailable && !retry) {
      ready = true;
      return;
    }
    problem = '';
    try {
      await load();
      registrationAvailable = true;
    } on SessionExpired {
      registrationAvailable = true;
      await reset();
      api.clearIdentity();
    } catch (e) {
      if (me != null) await reset();
      registrationAvailable =
          e == 'Connectez-vous avec votre numéro de téléphone.' ||
          e == 'Espace du personnel disponible sur le Web uniquement.';
      problem = registrationAvailable
          ? e.toString()
          : tr(
              'Connexion au service impossible. Vérifiez votre réseau et réessayez.',
              'Unable to connect. Check your connection and try again.',
            );
    } finally {
      change(() => ready = true);
      if (me == null && registrationAvailable) openPublicPage();
    }
  }

  Future<void> reset() async {
    generation++;
    lessonClocks.clear();
    inbox.stop();
    refresh?.cancel();
    feed.stop();
    feed.selectedSubjects.clear();
    feed.resetPreferences();
    adminSection = "overview";
    final stopping = stopGps();
    me = child = home = null;
    lessonFocus = null;
    tab = 0;
    start = null;
    children = [];
    homes = [];
    bookings = [];
    offers = [];
    admin = [];
    live = null;
    problem = '';
    showMap = false;
    subject = 'Physique-chimie';
    language = '';
    duration = 90;
    budget = 1000000;
    radius = 5000;
    if (mounted) {
      Navigator.of(context).popUntil((r) => r.isFirst);
      ScaffoldMessenger.of(context).clearSnackBars();
      change(() {});
    }
    await stopping;
  }

  Future<void> load() async {
    final id = generation;
    final profile = await api.call('me');
    if (id != generation) return;
    if (profile['fixture'] == true) {
      await reset();
      api.clearIdentity();
      throw 'Connectez-vous avec votre numéro de téléphone.';
    }
    if (!kIsWeb && !['parent', 'teacher'].contains(profile['role'])) {
      await reset();
      api.clearIdentity();
      throw 'Espace du personnel disponible sur le Web uniquement.';
    }
    final firstLoad = me == null;
    me = profile;
    if (firstLoad && !staff) tab = 5;
    if (parent) {
      final subjects = me!['subjects'] as List;
      if (subjects.isNotEmpty && !subjects.contains(subject))
        subject = subjects.first;
      children = await api.call('household/learners');
      homes = await api.call('addresses');
      child =
          children.where((x) => x['id'] == child?['id']).firstOrNull ??
          children.firstOrNull;
      home =
          homes.where((x) => x['id'] == home?['id']).firstOrNull ??
          homes.firstOrNull;
      if (child != null && home != null && tab == 0) search();
    } else if (teacher) {
      offers = await api.call('me/offers');
      live = me!['presence']?['id'];
      if (live != null) until = DateTime.parse(me!['presence']['end']);
    } else if (role != 'admin') {
      admin = await api.call(
        role == 'support' ? 'admin/tickets' : 'admin/applications',
      );
    }
    refresh?.cancel();
    bool fetching = false;
    refresh = Timer.periodic(const Duration(seconds: 5), (timer) async {
      if (!foreground || fetching || id != generation) return;
      if (timer.tick % 6 == 0) await verifySession();
      if (id != generation || !mounted) return;
      if (!staff &&
          ModalRoute.of(context)?.isCurrent == true &&
          (tab == 1 || tab == 2 || tab == 4 || tab == 5 || teacher) &&
          !busy) {
        try {
          fetching = true;
          final list = await api.call('bookings');
          if (id == generation && !busy) change(() => bookings = list);
        } on SessionExpired {
          if (id == generation) {
            await reset();
            api.clearIdentity();
          }
        } catch (_) {
        } finally {
          fetching = false;
        }
      }
    });
    if (!staff) bookings = await api.call('bookings');
    if (!mounted || id != generation) return;
    inbox.start(api.sessionId);
    if (firstLoad) openDestination();
    change(() {});
  }

  Future<void> visit(int i, {String? replacement}) async {
    if (i == tab || i < 0 || i > (staff ? 1 : 5)) return;
    final session = generation;
    if (i != 0) {
      feed.stop();
      if (gps != null && i != 1) await stopGps();
    }
    if (!mounted || generation != session) return;
    change(() {
      tab = i;
      if (i != 1) lessonFocus = null;
    });
    if (i == 0 && parent && child != null && home != null)
      search(replacement: replacement);
    if (!staff && (i == 1 || i == 2 || i == 4 || i == 5)) {
      final list = await api.call('bookings');
      if (generation == session) change(() => bookings = list);
    }
  }

  Future<T?> sheet<T>(String title, Widget Function(BuildContext) content) =>
      showModalBottomSheet<T>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        backgroundColor: Colors.white,
        constraints: const BoxConstraints(maxWidth: 540),
        builder: (ctx) => Padding(
          padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(ctx).bottom),
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(24, 16, 24, 32),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Expanded(child: bold(title, 22)),
                    IconButton(
                      onPressed: () => Navigator.pop(ctx),
                      tooltip: 'Fermer',
                      icon: const Icon(Icons.close),
                    ),
                  ],
                ),
                space,
                content(ctx),
              ],
            ),
          ),
        ),
      );
  Future<String?> choose(String title, List values, [dynamic selected]) =>
      sheet<String>(
        title,
        (ctx) => Column(
          children: [
            for (final x in values)
              ListTile(
                title: txt('$x'),
                trailing: x == selected
                    ? const Icon(Icons.check_circle, color: green)
                    : null,
                onTap: () => Navigator.pop(ctx, '$x'),
              ),
          ],
        ),
      );
  Future<Data?> form(
    String title,
    Map<String, String> fields, {
    String action = 'Enregistrer',
    String? note,
    Data? initial,
  }) {
    final data = <String, dynamic>{
      for (final k in fields.keys) k: initial?[k]?.toString() ?? '',
    };
    return sheet<Data>(
      title,
      (ctx) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (note != null) ...[txt(note, 15, muted), space],
          for (final k in fields.keys) ...[
            if (k == 'area')
              AreaSelector(
                areas: serviceAreas,
                initial: data[k],
                onSelected: (v) => data[k] = v,
              )
            else if (k == 'grade')
              GradeField(initial: data[k], onSelected: (v) => data[k] = v)
            else
              TextFormField(
                initialValue: data[k],
                obscureText: k == 'code',
                enableSuggestions: k != 'code',
                autocorrect: k != 'code',
                keyboardType: k == 'code'
                    ? TextInputType.number
                    : k == 'phone'
                    ? TextInputType.phone
                    : null,
                decoration: InputDecoration(labelText: fields[k]),
                onChanged: (s) => data[k] = s,
              ),
            space,
          ],
          button(action, () {
            if (fields.containsKey('grade') && data['grade'].trim().isEmpty) {
              showDialog<void>(
                context: ctx,
                builder: (dialog) => AlertDialog(
                  content: const Text('Choisissez le niveau scolaire.'),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.pop(dialog),
                      child: const Text('Compris'),
                    ),
                  ],
                ),
              );
              return;
            }
            Navigator.pop(ctx, data);
          }),
        ],
      ),
    );
  }

  List<String> get labels => staff
      ? [
          role == 'admin'
              ? 'Administration'
              : role == 'support'
              ? tr('Litiges', 'Disputes')
              : tr('Dossiers', 'Applications'),
          tr('Compte', 'Account'),
        ]
      : [
          parent
              ? tr('Explorer', 'Find tutors')
              : tr('Disponibilité', 'Availability'),
          tr('Séances', 'Lessons'),
          'Messages',
          tr('Compte', 'Account'),
          tr('Bilan', 'Overview'),
          tr('Accueil', 'Home'),
        ];
  List<IconData> get icons => staff
      ? [Icons.folder_outlined, Icons.person_outline]
      : [
          parent ? Icons.explore_outlined : Icons.radar,
          Icons.calendar_today_outlined,
          Icons.chat_bubble_outline_rounded,
          Icons.person_outline,
          Icons.dashboard_outlined,
          Icons.home_outlined,
        ];
  Widget get brand => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      const Icon(Icons.school_rounded, color: green, size: 36),
      gap,
      RichText(
        text: const TextSpan(
          style: TextStyle(
            fontFamily: 'Manrope',
            fontVariations: [FontVariation.weight(850)],
            fontWeight: FontWeight.w900,
            fontSize: 23,
            letterSpacing: -.8,
            color: ink,
          ),
          children: [
            TextSpan(text: 'MIN'),
            TextSpan(
              text: 'PROF',
              style: TextStyle(color: green),
            ),
          ],
        ),
      ),
    ],
  );
  Widget header(bool desktop) => Container(
    color: Colors.white,
    child: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 1360),
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: desktop ? 40 : 16),
          child: Row(
            children: [
              if (desktop)
                brand
              else
                Expanded(
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: FittedBox(fit: BoxFit.scaleDown, child: brand),
                  ),
                ),
              if (desktop)
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          for (final i in staff ? [0] : [5, 0, 1, 2, 4])
                            InkWell(
                              onTap: () => run(() => visit(i)),
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 24,
                                ),
                                decoration: BoxDecoration(
                                  border: Border(
                                    bottom: BorderSide(
                                      color: tab == i
                                          ? green
                                          : Colors.transparent,
                                      width: 3,
                                    ),
                                  ),
                                ),
                                child: Row(
                                  children: [
                                    Icon(
                                      icons[i],
                                      size: 20,
                                      color: tab == i ? green : muted,
                                    ),
                                    gap,
                                    bold(
                                      labels[i],
                                      15,
                                      tab == i ? green : muted,
                                    ),
                                  ],
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              if (!staff)
                IconButton(
                  tooltip: tr('Chercher un outil', 'Find a tool'),
                  onPressed: busy ? null : findTool,
                  icon: const Icon(Icons.manage_search_rounded, color: green),
                ),
              IconButton(
                tooltip: tr('Guide animé', 'Guided tour'),
                icon: const Icon(
                  Icons.play_circle_outline_rounded,
                  color: green,
                ),
                onPressed: busy
                    ? null
                    : () async {
                        final session = generation;
                        final dest = await sheet<int>(
                          tr('Guide animé', 'Guided tour'),
                          (_) => GuidedTour(role: role, english: english),
                        );
                        if (mounted && dest != null && session == generation)
                          await run(() => visit(dest));
                      },
              ),
              ListenableBuilder(
                listenable: inbox,
                builder: (_, _) {
                  final unread = inbox.unread;
                  return Semantics(
                    liveRegion: true,
                    label: unread == 0
                        ? null
                        : tr('$unread non lues', '$unread unread'),
                    child: IconButton(
                      onPressed: () => run(alerts),
                      tooltip: 'Notifications',
                      icon: Badge.count(
                        count: unread,
                        isLabelVisible: unread > 0,
                        child: const Icon(
                          Icons.notifications_none_rounded,
                          size: 25,
                        ),
                      ),
                    ),
                  );
                },
              ),
              if (desktop)
                const SizedBox(height: 28, child: VerticalDivider(width: 36)),
              InkWell(
                onTap: busy ? null : switcher,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    CircleAvatar(
                      backgroundColor: mint,
                      child: bold(
                        (me!['name'] as String? ?? '').characters.firstOrNull ??
                            '?',
                        18,
                        green,
                      ),
                    ),
                    if (desktop &&
                        MediaQuery.sizeOf(context).width >= 1460 &&
                        MediaQuery.textScalerOf(context).scale(16) <= 17) ...[
                      gap,
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 180),
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              bold(me!['name'], 14),
                              txt(roleName(), 12, muted),
                            ],
                          ),
                        ),
                      ),
                    ],
                    const Icon(Icons.keyboard_arrow_down_rounded),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
  @override
  Widget build(BuildContext context) {
    if (!ready)
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    if (me == null) return welcome();
    return CallbackShortcuts(
      bindings: {
        if (!staff) ...{
          const SingleActivator(LogicalKeyboardKey.keyK, control: true):
              findTool,
          const SingleActivator(LogicalKeyboardKey.keyK, meta: true): findTool,
        },
      },
      child: Focus(
        autofocus: true,
        canRequestFocus: true,
        skipTraversal: true,
        child: Scaffold(
          body: SafeArea(
            child: LayoutBuilder(
              builder: (context, c) {
                final desktop =
                    c.maxWidth >=
                        1220 *
                            MediaQuery.textScalerOf(
                              context,
                            ).scale(16).clamp(16, 21) /
                            16 &&
                    MediaQuery.textScalerOf(context).scale(16) < 21;
                final rail =
                    !desktop && c.maxWidth >= 600 && c.maxHeight >= 520;
                final labelsFit =
                    c.maxWidth >= 980 &&
                    MediaQuery.textScalerOf(context).scale(16) <= 18;
                final order = staff ? [0, 1] : [5, 0, 1, 2, 4, 3];
                final content = tab == (staff ? 1 : 3)
                    ? account()
                    : role == 'admin'
                    ? OperationsPanel(
                        initialSection: adminSection,
                        api: api,
                        onExpired: () => run(() async {
                          throw SessionExpired();
                        }),
                      )
                    : staff
                    ? operations()
                    : tab == 5
                    ? (parent ? parentHome() : teacherHome())
                    : tab == 0
                    ? (parent ? explorer(desktop) : availability())
                    : tab == 4
                    ? dashboard()
                    : lessons(tab == 2);
                return Column(
                  children: [
                    SizedBox(height: desktop ? 78 : 68, child: header(desktop)),
                    const Divider(height: 1, color: line),
                    if (busy && ModalRoute.isCurrentOf(context) == true)
                      const LinearProgressIndicator(minHeight: 2),
                    Expanded(
                      child: Row(
                        children: [
                          if (rail)
                            NavigationRail(
                              extended: labelsFit,
                              minExtendedWidth: 200,
                              indicatorColor: mint,
                              backgroundColor: Colors.white,
                              selectedIndex: order.indexOf(tab),
                              onDestinationSelected: (i) =>
                                  run(() => visit(order[i])),
                              destinations: [
                                for (final i in order)
                                  NavigationRailDestination(
                                    icon: Tooltip(
                                      message: labels[i],
                                      child: Icon(icons[i]),
                                    ),
                                    label: Text(labels[i]),
                                  ),
                              ],
                            ),
                          Expanded(
                            child: Center(
                              child: ConstrainedBox(
                                constraints: const BoxConstraints(
                                  maxWidth: 1360,
                                ),
                                child: content,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (!desktop && !rail)
                      NavigationBar(
                        labelBehavior: !staff && c.maxWidth < 620
                            ? NavigationDestinationLabelBehavior
                                  .onlyShowSelected
                            : NavigationDestinationLabelBehavior.alwaysShow,
                        selectedIndex: order.indexOf(tab),
                        onDestinationSelected: (i) =>
                            run(() => visit(order[i])),
                        indicatorColor: mint,
                        backgroundColor: Colors.white,
                        destinations: [
                          for (final i in order)
                            NavigationDestination(
                              icon: Icon(icons[i]),
                              label: labels[i],
                            ),
                        ],
                      ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  Widget page(String title, List<Widget> widgets) => Center(
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 760),
      child: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          bold(title, 27),
          space,
          for (final w in widgets) ...[w, space],
        ],
      ),
    ),
  );
}
