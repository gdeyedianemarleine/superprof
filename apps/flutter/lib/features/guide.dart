import 'package:flutter/material.dart';
import '../ui.dart';

/// The preview is local. Only the explicit shortcut changes the current tab.
class GuidedTour extends StatefulWidget {
  const GuidedTour({super.key, required this.role, required this.english});
  final String role;
  final bool english;
  @override
  State<GuidedTour> createState() => _TourState();
}

class _TourState extends State<GuidedTour> {
  int current = 0;
  String tr(String fr, String en) => widget.english ? en : fr;
  @override
  Widget build(BuildContext context) {
    final steps = switch (widget.role) {
      'parent' => [
        (
          Icons.person_add_alt_1,
          3,
          tr('Préparer le cours', 'Prepare a lesson'),
          tr(
            'Dans Compte, ajoutez un enfant et confirmez votre domicile. Le surnom et la classe suffisent.',
            'In Account, add a child and confirm your home. Use a nickname and a grade.',
          ),
        ),
        (
          Icons.explore_outlined,
          0,
          tr('Trouver un répétiteur', 'Find a tutor'),
          tr(
            'Dans Explorer, choisissez l’enfant, sa classe, le lieu et les matières. Les profils couvrant le plus de matières passent en premier, puis les plus proches en direct.',
            'Choose a learner, grade, location and subjects. Tutors covering more subjects come first, then the nearest available tutors.',
          ),
        ),
        (
          Icons.lock_outline,
          1,
          tr('Confirmer ensemble', 'Confirm together'),
          tr(
            'Dans Séances, suivez la réponse du répétiteur. Gardez vos coordonnées privées jusqu’à l’accord des deux parties.',
            'Check Lessons for the reply. Keep contact details private until both sides agree.',
          ),
        ),
        (
          Icons.task_alt,
          4,
          tr('Suivre les progrès', 'Track progress'),
          tr(
            'Après le cours, validez la séance effectuée. Retrouvez ensuite le suivi des forfaits dans Bilan.',
            'Confirm completed lessons only. See your lesson plan balance in Overview.',
          ),
        ),
      ],
      'teacher' => [
        (
          Icons.badge_outlined,
          3,
          tr('Préparer mon dossier', 'Prepare my profile'),
          tr(
            'Ouvrez Compte pour compléter votre candidature et vérifier les matières de votre offre.',
            'Complete your application and review your subjects in Account.',
          ),
        ),
        (
          Icons.radar,
          0,
          tr('Annoncer ma disponibilité', 'Set availability'),
          tr(
            'Ouvrez Disponibilité quand vous pouvez vous déplacer. Arrêtez le partage à la fin de votre disponibilité.',
            'Open Availability when ready to travel. Stop sharing when you are no longer available.',
          ),
        ),
        (
          Icons.home_outlined,
          1,
          tr('Organiser le déplacement', 'Plan the visit'),
          tr(
            'Vérifiez l’horaire dans Séances. Attendez l’accord des deux parties avant d’utiliser les coordonnées du foyer.',
            'Check the time in Lessons. Wait until both sides agree before using household contact details.',
          ),
        ),
        (
          Icons.receipt_long_outlined,
          4,
          tr('Vérifier les reversements', 'Check payouts'),
          tr(
            'Dans Bilan, ouvrez Reversements Jèko. Le net versé correspond aux seuls paiements confirmés.',
            'In Overview, open Reversements Jèko. Only confirmed payouts count toward the net paid.',
          ),
        ),
      ],
      'admin' => [
        (
          Icons.manage_accounts_outlined,
          0,
          tr('Vérifier les accès', 'Review access'),
          tr(
            'Ouvrez Utilisateurs, sélectionnez le rôle et contrôlez l’identifiant avant toute modification.',
            'Open Utilisateurs, select a role and check the identifier before making changes.',
          ),
        ),
        (
          Icons.account_balance_outlined,
          0,
          tr('Contrôler les paiements', 'Review payments'),
          tr(
            'Dans Finances, sélectionnez la période. Examinez les litiges et les remboursements en attente.',
            'In Finances, pick a date range. Review disputes and pending refunds.',
          ),
        ),
        (
          Icons.history,
          0,
          tr('Relire les actions', 'Review actions'),
          tr(
            'Consultez le journal pour retrouver les interventions du personnel et leurs motifs.',
            'Use the audit log to review staff actions and their reasons.',
          ),
        ),
      ],
      _ => [
        (
          Icons.folder_open,
          0,
          tr('Ouvrir mes dossiers', 'Review my cases'),
          tr(
            'Consultez les dossiers qui vous sont attribués. Gardez les informations privées dans la plateforme.',
            'Review your assigned cases. Keep private data on the platform.',
          ),
        ),
        (
          Icons.fact_check_outlined,
          0,
          tr('Motiver ma décision', 'Explain my decision'),
          tr(
            'Vérifiez les éléments fournis puis relisez le motif avant de confirmer votre décision.',
            'Check the evidence and review your reasons before confirming a decision.',
          ),
        ),
      ],
    };
    final (icon, tab, title, description) = steps[current];
    final reduced = MediaQuery.disableAnimationsOf(context);
    final last = current == steps.length - 1;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LinearProgressIndicator(
          value: (current + 1) / steps.length,
          backgroundColor: mint,
          color: green,
          minHeight: 5,
        ),
        space,
        txt(
          '${tr("Étape", "Step")} ${current + 1} / ${steps.length}',
          14,
          muted,
        ),
        gap,
        panel(
          Column(
            children: [
              ExcludeSemantics(
                child: TweenAnimationBuilder<double>(
                  key: ValueKey(current),
                  tween: Tween(begin: 0, end: 1),
                  duration: reduced
                      ? Duration.zero
                      : const Duration(milliseconds: 1250),
                  builder: (_, v, child) => SizedBox(
                    height: 98,
                    width: 180,
                    child: Stack(
                      alignment: Alignment.center,
                      children: [
                        Transform.scale(
                          scale: v < .65
                              ? 1 - .12 * Curves.easeIn.transform(v / .65)
                              : .88 +
                                    .12 *
                                        Curves.easeOut.transform(
                                          (v - .65) / .35,
                                        ),
                          child: CircleAvatar(
                            radius: 38,
                            backgroundColor: v < .65 ? Colors.white : green,
                            child: Icon(
                              icon,
                              size: 38,
                              color: v < .65 ? green : Colors.white,
                            ),
                          ),
                        ),
                        Positioned(
                          right:
                              5 +
                              36 *
                                  Curves.easeOut.transform(
                                    (v / .65).clamp(0, 1),
                                  ),
                          bottom:
                              15 *
                              Curves.easeOut.transform((v / .65).clamp(0, 1)),
                          child: Icon(
                            v < .65
                                ? Icons.touch_app_rounded
                                : Icons.check_circle_rounded,
                            color: ink,
                            size: 33,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              Semantics(liveRegion: true, child: bold(title, 20, green)),
              gap,
              txt(description),
            ],
          ),
          color: mint,
          edge: mint,
        ),
        space,
        button(
          last ? tr('Terminer', 'Done') : tr('Suivant', 'Next'),
          () {
            if (last) {
              Navigator.pop(context);
              return;
            }
            setState(() => current++);
          },
          icon: last ? Icons.done : Icons.arrow_forward,
        ),
        gap,
        button(
          widget.role == "admin"
              ? tr("Ouvrir l’administration", "Open administration")
              : tr('Ouvrir cette rubrique', 'Open this section'),
          () => Navigator.pop(context, tab),
          secondary: true,
          icon: Icons.open_in_new,
        ),
        if (current > 0)
          TextButton(
            onPressed: () => setState(() => current--),
            child: Text(tr('Précédent', 'Previous')),
          ),
      ],
    );
  }
}
