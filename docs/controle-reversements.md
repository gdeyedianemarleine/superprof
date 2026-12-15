# Contrôle financier et relevés de reversement

## Historique

Un répétiteur vérifié consulte ses versements dans **Revenus → Historique**. L’administration Web vérifiée accède au registre global dans **Finances → Historique des reversements**. Ces écrans utilisent les écritures de reversement rattachées à un encaissement Jèko vérifié. Les remboursements aux parents ne constituent pas des revenus du répétiteur.

Les dates de sélection correspondent à l’enregistrement du versement par MINPROF, à l’heure d’Abidjan. Les plages sont le jour, la semaine du lundi au dimanche, le mois ou l’année civile de la date choisie. Le brut réparti additionne le net effectivement reversé et la commission de chaque écriture. Le montant du transport est présenté seulement lorsqu’un versement intégral concorde avec le devis et que la ventilation peut être établie.

Les totaux couvrent le filtre complet. Les pages contiennent au maximum 20 lignes. L’export CSV couvre toutes les pages du filtre, jusqu’à 5 000 mouvements par fichier. Le PDF individuel est un justificatif non fiscal. Ces fichiers sont privés et restent sur l’appareil après déconnexion. Ils ne comportent ni numéro de téléphone, ni adresse, ni données du compte de paiement. Chaque consultation ou export est journalisé.

## Contrôle des doubles paiements potentiels

Dans **Finances → Paiements en double**, sélectionner une fenêtre de 7, 30 ou 90 jours. Les deux confirmations doivent se trouver dans la fenêtre. Le contrôle porte exclusivement sur les encaissements rapprochés. Réduire la fenêtre si le filtre dépasse 20 000 mouvements. Les demandes en échec ou non vérifiées restent à examiner dans les registres de paiement et d’abonnement.

Deux indices sont calculés à partir des écritures de MINPROF.

- Une référence Jèko commune à un paiement de séance et à un abonnement.
- Deux confirmations consécutives de même montant, dans un intervalle de dix minutes au plus, pour la même famille et une même formule ou le même couple élève et répétiteur.

Ces indices peuvent correspondre à des opérations légitimes. Un double débit qui ne figure que chez le prestataire ne peut pas être détecté par comparaison des seuls registres internes. Le contrôle ne rapproche pas les montants remboursés. Consulter séparément les avoirs émis.

Comparer les deux numéros de reçu avec le registre de facturation, les dossiers d’origine, les remboursements et le relevé du prestataire. L’administrateur peut signaler un contrôle à effectuer auprès du prestataire, classer les opérations comme distinctes ou rouvrir le dossier. Chaque changement est journalisé. Aucune décision ne déclenche de contact externe, de paiement, d’annulation ou de remboursement. Lors d’un conflit, actualiser la liste pour examiner le dernier état.

## Retraits

Un remboursement en attente bloque le versement du solde. L’enregistrement définitif d’un remboursement, même partiel, clôture toute demande de retrait en attente ou approuvée sur ce paiement. Réexaminer manuellement le nouveau solde. En cas d’écart entre le montant approuvé et le devis, les références de versement restent masquées jusqu’à résolution. Voir aussi la [procédure de reversement](reversements.md).

## Recette

Depuis `apps/services/api`, en environnement isolé, exécuter `python manage.py test core.test_payout_history core.test_billing core.test_duplicate_monitor core.test_withdrawals core.test_payouts core.test_settlements`. Depuis `apps/flutter`, exécuter `flutter test test/payout_history_test.dart test/duplicate_monitor_test.dart`.

## Journal des dépenses et prévision mensuelle

Seul l’administrateur Web vérifié peut consulter ou modifier le journal de gestion. Sélectionner le mois, puis inscrire chaque dépense ponctuelle, charge ou taxe effectivement versée une seule fois. Le montant est exprimé en francs CFA entiers. La date doit appartenir au mois sélectionné et ne peut pas être future.

Employer un code de pièce interne unique, de 3 à 40 caractères, commençant par une lettre. Éviter les noms, numéros de téléphone et références bancaires. La référence est convertie en majuscules et stockée sous forme chiffrée. Une empreinte assure l’unicité entre mois, postes et administrateurs. Une nouvelle soumission de la même référence et des mêmes données ne crée pas de seconde ligne. Deux références distinctes pour la même pièce nécessitent un contrôle humain.

Une erreur de montant, de date ou de poste se corrige par annulation motivée et nouvelle saisie sous une autre référence. La ligne initiale reste visible et sa référence reste réservée. Le CSV de gestion couvre le mois entier, avec les annulations, et comporte une colonne de montant retenu égale à zéro pour les annulations. Le fichier est limité à 5 000 lignes et doit être conservé dans un espace privé.

Le résultat de gestion soustrait les dépenses non annulées du mois aux commissions effectivement inscrites sur les versements de séances vérifiées. Il exclut les encaissements d’abonnements et les sommes collectées pour le compte des répétiteurs. Le journal ne détermine aucune taxe et ne remplace pas les déclarations fiscales, le compte de résultat officiel ou la comptabilité réglementaire.

La prévision est la différence entre l’objectif de commissions enregistré dans les budgets et le total mensuel des dépenses prévues saisi par l’administrateur. Une prévision de zéro dépense doit être saisie explicitement. Un objectif absent ou désactivé, ou un budget de dépenses manquant, laisse le résultat prévu indéterminé. Une prévision pour un mois passé est en lecture seule.

## Simuler les déplacements

À partir d’un devis sans frais ni remise supplémentaires, la famille peut multiplier le coût du cours et le déplacement facturé par le nombre de séances envisagées. Le calcul n’envoie aucune nouvelle demande de cours.

Depuis **Simuler mes revenus**, le répétiteur choisit l’offre, la durée et le nombre de séances, puis ouvre **Estimer le net après trajet**. Si le taux de commission est absent, le simulateur attend une hypothèse explicite avant d’afficher un montant net. La commission porte sur le cours seul et est arrondie par séance au franc le plus proche, avec les demi-francs arrondis vers le haut. Le coût réel ou prévisionnel de l’aller-retour est ensuite déduit pour estimer le reste après trajet. Les autres charges et impôts ne sont pas inclus.

Le calcul se fait sur l’appareil. Aucune adresse ni position GPS n’est nécessaire. Les hypothèses et le coût de déplacement personnel ne sont ni conservés ni transmis au serveur. Le simulateur ne modifie pas les tarifs, les devis ou les montants du registre.
