import 'package:flutter/material.dart';
import '../../network.dart';
import '../../ui.dart';

Future<bool> confirmOffer(BuildContext context, Api api, Data offer) async {
  final result = await api.call('me/offers/preview', offer);
  if (!context.mounted) return false;
  final durations = (offer['durations'] as List).toSet();
  if (result is! Data ||
      result['published'] != false ||
      [
        'subject',
        'grade',
        'area',
        'hourly',
        'travel',
        'radius',
      ].any((key) => result[key] != offer[key]) ||
      result['prices'] is! List ||
      durations.isEmpty ||
      (result['prices'] as List).length != durations.length ||
      !(result['prices'] as List).every(
        (p) =>
            p is Data &&
            p['total'] is int &&
            p['total'] >= 0 &&
            durations.remove(p['duration']),
      )) {
    throw 'Aperçu incomplet. Vérifiez les tarifs avant de publier.';
  }
  return await showModalBottomSheet<bool>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        constraints: const BoxConstraints(maxWidth: 560),
        builder: (ctx) => SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Align(
                  alignment: Alignment.centerLeft,
                  child: badge(
                    'Avant publication',
                    icon: Icons.visibility_outlined,
                  ),
                ),
                gap,
                bold("${result['subject']} · ${result['grade']}", 23),
                space,
                panel(
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const Icon(Icons.location_on_outlined, color: green),
                          gap,
                          Expanded(child: bold(result['area'], 19, green)),
                        ],
                      ),
                      gap,
                      txt(
                        "Sur rendez-vous dans ce quartier. Pour une demande immédiate, le rayon maximal est de ${result['radius'] ~/ 1000} km autour de votre position active.",
                        14,
                      ),
                      gap,
                      txt(
                        'Cet aperçu ne relève pas votre position.',
                        13,
                        muted,
                      ),
                    ],
                  ),
                  padding: 16,
                  color: mint,
                  edge: mint,
                ),
                space,
                bold('Total payé par la famille', 18),
                gap,
                txt(
                  "${money(result['hourly'])} par heure · ${money(result['travel'])} de déplacement par séance",
                  14,
                  muted,
                ),
                gap,
                for (final p in result['prices']) ...[
                  const Divider(),
                  Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    spacing: 12,
                    children: [
                      txt("${p['duration']} min"),
                      bold(money(p['total']), 18, green),
                    ],
                  ),
                ],
                space,
                button(
                  'Confirmer l’offre',
                  () => Navigator.pop(ctx, true),
                  icon: Icons.check,
                ),
                gap,
                button(
                  'Revenir',
                  () => Navigator.pop(ctx, false),
                  secondary: true,
                ),
              ],
            ),
          ),
        ),
      ) ??
      false;
}
