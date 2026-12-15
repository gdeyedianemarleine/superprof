import 'package:flutter/material.dart';
import '../../ui.dart';
import 'inbox.dart';

/// Uses the session's existing stream, polling fallback and in-memory read flags.
class AlertCenter extends StatefulWidget {
  const AlertCenter({
    super.key,
    required this.inbox,
    required this.actionLabel,
    this.english = false,
    this.onPlans,
    this.onRevenue,
  });
  final Inbox inbox;
  final String Function(String action) actionLabel;
  final bool english;
  final VoidCallback? onPlans, onRevenue;
  @override
  State<AlertCenter> createState() => _AlertCenterState();
}

class _AlertCenterState extends State<AlertCenter> {
  final search = TextEditingController();
  bool unreadOnly = false;

  String tr(String fr, String en) => widget.english ? en : fr;

  @override
  void dispose() {
    search.dispose();
    super.dispose();
  }

  String fold(String s) => s
      .trim()
      .toLowerCase()
      .replaceAll(RegExp('[éèêë]'), 'e')
      .replaceAll(RegExp('[àâä]'), 'a')
      .replaceAll(RegExp('[ïî]'), 'i')
      .replaceAll(RegExp('[ùûü]'), 'u')
      .replaceAll(RegExp('[ôö]'), 'o')
      .replaceAll('ç', 'c');

  @override
  Widget build(BuildContext context) {
    final inbox = widget.inbox;
    return ListenableBuilder(
      listenable: inbox,
      builder: (context, _) {
        final q = fold(search.text);
        final results = <Widget>[];
        String? previousDay;
        for (final row in inbox.rows) {
          final unread = inbox.isUnread(row);
          if (unreadOnly && !unread) continue;
          final action = row['action'] as String? ?? '';
          final label = widget.actionLabel(action);
          if (!fold(label).contains(q)) continue;
          final date = DateTime.tryParse(
            row['created']?.toString() ?? '',
          )?.toUtc();
          final day = date == null
              ? tr('Date inconnue', 'Unknown date')
              : '${two(date.day)}/${two(date.month)}/${date.year}';
          if (day != previousDay) {
            previousDay = day;
            results.add(
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: bold(day, 14, muted),
              ),
            );
          }
          results.add(
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: panel(
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      unread
                          ? Icons.notifications_active_outlined
                          : Icons.notifications_none,
                      semanticLabel: unread
                          ? tr('Non lue', 'Unread')
                          : tr('Lue', 'Read'),
                      color: unread ? green : muted,
                    ),
                    gap,
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          txt(
                            label,
                            15,
                            ink,
                            unread ? FontWeight.w800 : FontWeight.w500,
                          ),
                          if (date != null)
                            txt(
                              '${two(date.hour)}:${two(date.minute)} GMT',
                              13,
                              muted,
                            ),
                          if (widget.onPlans != null &&
                              action.startsWith('Abonnement •'))
                            TextButton(
                              onPressed: widget.onPlans,
                              child: Text(
                                tr('Voir mes formules', 'View my plans'),
                              ),
                            ),
                          if (widget.onRevenue != null &&
                              action == 'Versement confirmé')
                            TextButton(
                              onPressed: widget.onRevenue,
                              child: Text(
                                tr('Voir mes reversements', 'View payouts'),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
                padding: 14,
                color: unread ? mint : Colors.white,
              ),
            ),
          );
        }
        return Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 760),
            child: RefreshIndicator(
              onRefresh: inbox.sync,
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.all(16),
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: bold(
                          inbox.failed
                              ? tr('Actualisation impossible', 'Refresh failed')
                              : inbox.offline
                              ? tr(
                                  'Actualisation toutes les 15 s',
                                  'Refreshing every 15 s',
                                )
                              : tr('En direct', 'Live'),
                          16,
                          inbox.failed
                              ? Theme.of(context).colorScheme.error
                              : green,
                        ),
                      ),
                      IconButton(
                        onPressed: inbox.sync,
                        tooltip: tr('Actualiser', 'Refresh'),
                        icon: const Icon(Icons.refresh),
                      ),
                    ],
                  ),
                  txt(
                    tr(
                      '50 dernières notifications au maximum. Lecture mémorisée pendant cette session.',
                      'Up to 50 recent notifications. Read status lasts for this session.',
                    ),
                    13,
                    muted,
                  ),
                  space,
                  TextField(
                    controller: search,
                    onChanged: (_) => setState(() {}),
                    decoration: InputDecoration(
                      labelText: tr('Rechercher', 'Search'),
                      prefixIcon: const Icon(Icons.search),
                      suffixIcon: search.text.isEmpty
                          ? null
                          : IconButton(
                              tooltip: tr('Effacer', 'Clear'),
                              icon: const Icon(Icons.close),
                              onPressed: () => setState(search.clear),
                            ),
                    ),
                  ),
                  gap,
                  Wrap(
                    spacing: 12,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      FilterChip(
                        label: Text(
                          '${tr("Non lues", "Unread")} (${inbox.unread})',
                        ),
                        selected: unreadOnly,
                        onSelected: (v) => setState(() => unreadOnly = v),
                      ),
                      if (inbox.unread > 0 && q.isEmpty && !inbox.failed)
                        TextButton.icon(
                          onPressed: inbox.markRead,
                          icon: const Icon(Icons.done_all),
                          label: Text(
                            tr('Tout marquer comme lu', 'Mark all as read'),
                          ),
                        ),
                    ],
                  ),
                  if (results.isEmpty && !inbox.failed) ...[
                    space,
                    txt(
                      q.isNotEmpty
                          ? tr('Aucun résultat.', 'No results.')
                          : unreadOnly
                          ? tr('Tout est lu.', 'All caught up.')
                          : tr('Aucune notification.', 'No notifications.'),
                    ),
                  ],
                  ...results,
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
