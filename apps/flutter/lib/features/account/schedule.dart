import 'package:flutter/material.dart';
import '../../network.dart';
import '../../ui.dart';

Future<bool?> editSchedule(BuildContext context, Api api, Data profile) async {
  final result = await Navigator.push<Object>(
    context,
    MaterialPageRoute(
      fullscreenDialog: true,
      builder: (_) => _Schedule(api: api, profile: profile),
    ),
  );
  if (result is SessionExpired) throw result;
  return result as bool?;
}

const _days = [
  'Lundi',
  'Mardi',
  'Mercredi',
  'Jeudi',
  'Vendredi',
  'Samedi',
  'Dimanche',
];
typedef _Windows = List<List<int>>;
String _clock(int value) => '${two(value ~/ 60)}:${two(value % 60)}';
String _period(List<int> span) =>
    '${_clock(span.first)} – ${_clock(span.last)}';
String _day(String key) {
  if (key.length == 1) return _days[int.parse(key)];
  final date = DateTime.parse(key);
  return '${_days[date.weekday - 1]} ${two(date.day)}/${two(date.month)}/${date.year}';
}

int? _minute(String raw) {
  final match = RegExp(r'^(\d{1,2}):([0-5]\d)$').firstMatch(raw.trim());
  if (match == null) return null;
  final n = int.parse(match[1]!) * 60 + int.parse(match[2]!);
  return n <= 1440 ? n : null;
}

class _Schedule extends StatefulWidget {
  const _Schedule({required this.api, required this.profile});
  final Api api;
  final Data profile;
  @override
  State<_Schedule> createState() => _ScheduleState();
}

class _ScheduleState extends State<_Schedule> {
  final calendar = <String, _Windows>{};
  String current = '0';
  bool busy = false, dirty = false;
  late int version;
  String? error;
  List<String> get dates =>
      calendar.keys.where((k) => k.length > 1).toList()..sort();
  _Windows get slots => calendar[current] ?? [];
  bool get exceptional => current.length > 1;

  @override
  void initState() {
    super.initState();
    read(widget.profile);
  }

  void read(Data profile) {
    calendar.clear();
    (profile['calendar'] as Map).forEach((key, value) {
      calendar[key] = [for (final v in value) List<int>.from(v)];
    });
    version = profile['calendar_version'];
    current = '0';
    dirty = false;
    error = null;
  }

  Future<bool> discard() async {
    if (!dirty) return true;
    return await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            scrollable: true,
            title: bold('Abandonner les modifications ?', 19),
            content: txt('Les horaires non enregistrés seront perdus.'),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Continuer à modifier'),
              ),
              button('Abandonner', () => Navigator.pop(ctx, true)),
            ],
          ),
        ) ??
        false;
  }

  Future<void> save({bool reload = false}) async {
    if (busy) return;
    if (reload && !await discard()) return;
    if (!mounted) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      if (reload) {
        final data = await widget.api.call('me');
        if (mounted) read(data);
      } else {
        final response = await widget.api.call('me/calendar', {
          'calendar': calendar,
          'version': version,
        }, 'PUT');
        if (response['version'] is! int) throw 'Enregistrement non confirmé.';
        if (mounted) Navigator.pop(context, true);
      }
    } on SessionExpired catch (e) {
      if (mounted) Navigator.pop(context, e);
    } catch (e) {
      error = e is String
          ? e
          : 'Connexion interrompue. Rechargez les horaires pour vérifier la sauvegarde.';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  void edit(_Windows ranges) {
    setState(() {
      ranges.sort((a, b) => a.first.compareTo(b.first));

      final next = <List<int>>[];
      for (final pair in ranges) {
        if (next.isNotEmpty && next.last.last == pair.first) {
          next.last = [next.last.first, pair.last];
        } else {
          next.add(pair);
        }
      }
      calendar[current] = next;
      dirty = true;
    });
  }

  Future<void> addDate() async {
    if (dates.length >= 366) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Maximum de 366 exceptions atteint.')),
      );
      return;
    }
    final today = DateTime.now().toUtc();
    final d = await showDatePicker(
      context: context,
      firstDate: today,
      lastDate: today.add(const Duration(days: 365)),
      helpText: 'Jour exceptionnel à Abidjan',
      cancelText: 'Annuler',
      confirmText: 'Choisir',
    );
    if (!mounted || d == null) return;
    final key = '${d.year}-${two(d.month)}-${two(d.day)}';
    setState(() {
      current = key;
      if (!calendar.containsKey(key)) {
        calendar[key] = [...?calendar['${d.weekday - 1}']];
        dirty = true;
      }
    });
  }

  Future<void> addSlot([int? index]) async {
    if (index == null && slots.length >= 24) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Maximum de 24 plages par jour atteint.')),
      );
      return;
    }
    final existing = index == null ? null : slots[index];
    String from = existing == null ? '' : _clock(existing.first);
    String until = existing == null ? '' : _clock(existing.last);
    String? warning;
    final pair = await showDialog<List<int>>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, local) {
          void apply() {
            final a = _minute(from), b = _minute(until);
            if (a == null || b == null || a >= b) {
              local(
                () => warning =
                    'Saisissez des heures de 00:00 à 24:00 avec une fin après le début.',
              );
              return;
            }
            for (final entry in slots.asMap().entries) {
              if (entry.key != index &&
                  a < entry.value.last &&
                  entry.value.first < b) {
                local(
                  () => warning = 'Chevauchement avec ${_period(entry.value)}.',
                );
                return;
              }
            }
            Navigator.pop(ctx, [a, b]);
          }

          return AlertDialog(
            scrollable: true,
            insetPadding: const EdgeInsets.symmetric(
              horizontal: 16,
              vertical: 24,
            ),
            title: bold(_day(current), 20),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                txt('Heure d’Abidjan · format 24 h', 14, muted),
                space,
                TextFormField(
                  initialValue: from,
                  keyboardType: TextInputType.datetime,
                  textInputAction: TextInputAction.next,
                  decoration: const InputDecoration(
                    labelText: 'Début',
                    hintText: '08:00',
                  ),
                  onChanged: (s) => from = s,
                ),
                space,
                TextFormField(
                  initialValue: until,
                  keyboardType: TextInputType.datetime,
                  decoration: const InputDecoration(
                    labelText: 'Fin',
                    hintText: '12:00',
                  ),
                  onChanged: (s) => until = s,
                  onFieldSubmitted: (_) => apply(),
                ),
                if (warning != null) ...[
                  gap,
                  Semantics(
                    liveRegion: true,
                    child: txt(warning!, 14, const Color(0xffa12a34)),
                  ),
                ],
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Annuler'),
              ),
              button('Valider la plage', apply),
            ],
          );
        },
      ),
    );
    if (pair != null && mounted)
      edit([
        for (final entry in slots.asMap().entries)
          if (entry.key != index) entry.value,
        pair,
      ]);
  }

  Widget editor() => panel(
    Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        bold('Semaine type', 20),
        gap,
        Wrap(
          spacing: 6,
          runSpacing: 4,
          children: [
            for (int i = 0; i < 7; i++)
              ChoiceChip(
                label: Text(_days[i]),
                selected: current == '$i',
                onSelected: (_) => setState(() => current = '$i'),
              ),
          ],
        ),
        const Divider(height: 32, color: line),
        bold('Exceptions', 18),
        gap,
        txt('Une date remplace les horaires habituels de ce jour.', 14, muted),
        gap,
        if (dates.isNotEmpty)
          Wrap(
            spacing: 6,
            children: [
              for (final date in dates)
                ChoiceChip(
                  label: Text(_day(date)),
                  selected: current == date,
                  onSelected: (_) => setState(() => current = date),
                ),
            ],
          ),
        button(
          'Ajouter une date',
          addDate,
          secondary: true,
          icon: Icons.event_outlined,
        ),
        const Divider(height: 32, color: line),
        Semantics(
          header: true,
          liveRegion: true,
          child: bold(_day(current), 19, green),
        ),
        if (exceptional) ...[
          gap,
          txt('Exception · les horaires habituels sont suspendus.', 14, muted),
        ],
        gap,
        if (slots.isEmpty)
          Align(
            alignment: Alignment.centerLeft,
            child: badge(
              'Jour fermé',
              bg: warm,
              fg: ink,
              icon: Icons.event_busy,
            ),
          ),
        for (final entry in slots.asMap().entries)
          Row(
            children: [
              Expanded(
                child: TextButton(
                  onPressed: () => addSlot(entry.key),
                  child: Text(_period(entry.value)),
                ),
              ),
              IconButton(
                tooltip: 'Modifier ${_period(entry.value)}',
                onPressed: () => addSlot(entry.key),
                icon: const Icon(Icons.edit_outlined, color: green, size: 20),
              ),
              IconButton(
                tooltip: 'Retirer ${_period(entry.value)}',
                onPressed: () => edit([...slots]..removeAt(entry.key)),
                icon: const Icon(Icons.remove_circle_outline, size: 20),
              ),
            ],
          ),
        space,
        button(
          'Ajouter une plage',
          slots.length >= 24 ? null : addSlot,
          icon: Icons.add,
        ),
        if (slots.isNotEmpty)
          TextButton(
            onPressed: () => edit([]),
            child: const Text('Fermer cette journée'),
          ),
        if (exceptional)
          TextButton(
            onPressed: () => setState(() {
              calendar.remove(current);
              current = '${DateTime.parse(current).weekday - 1}';
              dirty = true;
            }),
            child: const Text('Supprimer cette exception'),
          ),
      ],
    ),
    padding: 16,
  );

  Widget preview() => panel(
    Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        bold('Aperçu de l’agenda', 20),
        gap,
        txt(
          'Les plages adjacentes sont réunies. Les pauses restent indisponibles. Les séances déjà confirmées sont conservées.',
          14,
          muted,
        ),
        gap,
        for (final key in [for (int i = 0; i < 7; i++) '$i', ...dates]) ...[
          const Divider(color: line, height: 16),
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            spacing: 8,
            runSpacing: 4,
            children: [
              bold(_day(key), 15, key.length > 1 ? green : ink),
              txt(
                (calendar[key] ?? []).isEmpty
                    ? 'Fermé'
                    : calendar[key]!.map(_period).join(' · '),
                14,
                muted,
              ),
            ],
          ),
        ],
      ],
    ),
    padding: 16,
  );

  @override
  Widget build(BuildContext context) => PopScope<Object>(
    canPop: !busy && !dirty,
    onPopInvokedWithResult: (popped, result) async {
      if (!popped && !busy && await discard() && context.mounted)
        Navigator.pop(context);
    },
    child: Scaffold(
      appBar: AppBar(
        title: const Text('Mon agenda'),
        leading: const CloseButton(),
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1000),
            child: LayoutBuilder(
              builder: (ctx, c) {
                final wide =
                    c.maxWidth >= 820 &&
                    MediaQuery.textScalerOf(ctx).scale(16) < 22;
                return AbsorbPointer(
                  absorbing: busy,
                  child: ListView(
                    padding: const EdgeInsets.all(16),
                    children: [
                      txt(
                        'Heure d’Abidjan · horaires des cours à domicile',
                        15,
                        muted,
                      ),
                      space,
                      if (wide)
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(child: editor()),
                            space,
                            Expanded(child: preview()),
                          ],
                        )
                      else ...[
                        editor(),
                        space,
                        preview(),
                      ],
                    ],
                  ),
                );
              },
            ),
          ),
        ),
      ),
      bottomNavigationBar: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (error != null) ...[
                Semantics(
                  liveRegion: true,
                  child: txt(error!, 14, const Color(0xffa12a34)),
                ),
                TextButton(
                  onPressed: busy ? null : () => save(reload: true),
                  child: const Text('Recharger l’agenda'),
                ),
              ],
              if (busy)
                const LinearProgressIndicator()
              else
                button(
                  'Enregistrer l’agenda',
                  dirty ? () => save() : null,
                  icon: Icons.check,
                ),
            ],
          ),
        ),
      ),
    ),
  );
}
