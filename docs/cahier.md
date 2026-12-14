# MINPROF • Cours à domicile
## Cahier des charges fonctionnel et technique | Version de conception 1.0

**Marché pilote proposé** — Abidjan, Côte d’Ivoire · Français · XOF · Africa/Abidjan · Android, iOS, Web.

**Promesse** — Un parent choisit le domicile où doit avoir lieu le cours. Il voit en premier le répétiteur éligible actuellement le plus proche, comprend l’incertitude de cette estimation, consulte le tarif complet et demande une séance. L’enseignant décide quand apparaître et accepte chaque demande. La famille garde la maîtrise de son adresse.

Ce document propose une extension de MINPROF. Aucune hypothèse de compatibilité avec les tables, les comptes ou les contrats du service existant ne vaut audit. Les montants, périodes, seuils et politiques ci-dessous constituent des paramètres de pilote à valider.

## 1. Le service vu par la famille

À Cocody, une mère au travail veut une séance de physique-chimie pour son enfant en 3e. Elle sélectionne « Maison » au lieu de sa position actuelle, choisit 90 minutes et demande une intervention dès que possible. Trois enseignants enseignent cette matière. Le premier se trouve à 400 m mais donne déjà cours. Le deuxième, libre à 850 m, apparaît en tête. Le troisième, à 1,6 km, reste proposé. Si le deuxième se déconnecte, sa fiche ouverte signale le changement et désactive l’envoi. Aucun remplacement automatique.

Pour un cours samedi prochain, un professeur situé aujourd’hui à Bouaké pourrait intervenir à Cocody samedi. Le mode « Planifier » examine sa zone déclarée et son agenda. L'interface affiche « Dessert votre quartier » et le prochain créneau compatible. Elle ne prédit jamais sa position future.

**Indicateur principal** — Part des recherches avec au moins une proposition qui aboutissent à une séance terminée dans les sept jours. Dénominateur par recherche unique, attribution à la recherche d’origine de la demande. Mesurer aussi recherches vides par commune, délai médian de réponse, annulations par partie, demandes expirées et incidents pour 100 séances. Exclure comptes de test et recherches internes. Grouper les faibles volumes pour préserver la confidentialité.

## 2. Responsabilités et droits

| Acteur | Autorisations | Limites imposées par le serveur |
|---|---|---|
| Visiteur | Lire présentation, tarifs indicatifs et FAQ | Aucun flux de présence ni dossier |
| Parent vérifié | Gérer son foyer, choisir le lieu, chercher, réserver, payer, contester | Ses enfants et ses réservations uniquement |
| Élève mineur | Bénéficier du cours, consulter un bilan avec le responsable | Pas de compte autonome, messagerie privée ou localisation de l’enfant au pilote |
| Répétiteur | Gérer offres, déplacements, agenda, bilans et recettes | Son dossier et les demandes qui lui sont affectées |
| Vérificateur | Lire pièces attribuées, motiver une décision | Ne valide ni son propre profil ni un paiement |
| Assistance | Consulter la chronologie d’un dossier attribué, ouvrir un litige | Adresse masquée, aucun accès général aux pièces ou au GPS |
| Finance | Rapprocher, proposer remboursement, exporter comptabilité | Aucune donnée pédagogique, seconde validation pour remboursement manuel |
| Administrateur | Configurer zones, matières, règles et rôles | Authentification renforcée, actions sensibles tracées, aucune carte de suivi nominative |

Un compte peut cumuler parent et enseignant après validation séparée. Changer de rôle ferme les flux privés, vide les caches de vue et recharge les droits. Interdire l’auto-réservation. Une suspension invalide les accès concernés, arrête la diffusion et place les séances futures en revue avec notification des familles.

## 3. Registre fonctionnel et recette

P0 constitue le pilote avec paiement direct après séance. P1 ajoute les paiements intégrés et la fidélisation. P2 dépend des retours terrain. Chaque ligne définit un comportement vérifiable.

| ID | Fonction | Critère d’acceptation |
|---|---|---|
| F01 P0 | Accueil par rôle | Le choix « Trouver un répétiteur » ou « Donner des cours » ouvre le parcours correspondant et reste modifiable. |
| F02 P0 | Accès par téléphone | Normaliser l’indicatif, limiter tentatives et renvois, invalider le code après usage. |
| F03 P0 | Récupération | Après vérification renforcée d’un changement de numéro, fermer les autres sessions et prévenir l’ancien contact. |
| F04 P0 | Consentements | Version, finalité, date et retrait sont consultables séparément pour GPS et communications commerciales. |
| F05 P0 | Enfants | Surnom, classe et objectifs suffisent. Changer d’enfant recharge besoins et historique sans mélange. |
| F06 P0 | Lieux favoris | Enregistrer Maison ou Autre, commune, quartier, repère et point confirmé. Supprimer un favori conserve les engagements actifs séparément. |
| F07 P0 | Saisie sans GPS | Déplacer le point sur la carte ou choisir un quartier. Un centre de quartier reste signalé comme approximatif. |
| F08 P0 | Inscription enseignant | Sauvegarder chaque étape et reprendre après perte de réseau sans publier le brouillon. |
| F09 P0 | Justificatifs | Contrôler identité et qualifications par pièce, afficher motif de reprise et supprimer les versions selon politique validée. |
| F10 P0 | Profil public | Montrer prénom, initiale, présentation, langues, matières, niveaux, tarif et portée exacte des badges. |
| F11 P0 | Offres | Associer matière, classe, durées proposées, prix horaire et déplacement. Empêcher les doublons actifs. |
| F12 P0 | Secteurs | Définir quartiers desservis et rayon immédiat. Prévisualiser les zones avant publication. |
| F13 P0 | Agenda | Combiner semaine type, pauses, indisponibilités et exceptions datées. Une exception prime sur la semaine type. |
| F14 P0 | Présence volontaire | À l’activation, expliquer précision, durée et arrêt. Afficher un compte à rebours et « Me retirer ». |
| F15 P0 | Origine | Demander « Où aura lieu le cours ? ». Ne jamais remplacer Maison par la position du téléphone sans confirmation. |
| F16 P0 | Besoin | Matière, classe, durée, maintenant ou date. Refuser une date passée et toute combinaison non enseignée. |
| F17 P0 | Filtres | Combiner rayon, plafond total et langue. Élargir uniquement après action du parent. |
| F18 P0 | Carte et liste | Sélectionner une zone met en évidence les fiches correspondantes. La liste fonctionne sans chargement du fond de carte. |
| F19 P0 | Plus proche | La première fiche éligible porte la mention de proximité et l’ancienneté du signal. Une publicité ne modifie jamais le rang. |
| F20 P0 | Actualisation | Retirer une présence expirée et conserver les filtres. Annoncer le changement sans arracher le focus. |
| F21 P0 | Résultat vide | Proposer d’élargir, planifier ou modifier la matière. Aucun faux profil de remplissage. |
| F22 P0 | Détail | Ouvrir disponibilités, avis et ventilation du prix. Revenir au même défilement et au même zoom. |
| F23 P0 | Devis | Afficher durée, frais, total et validité. Un changement du prix impose une nouvelle acceptation. |
| F24 P0 | Demande | Un double appui ou un renvoi après coupure retrouve la même demande. Afficher son échéance. |
| F25 P0 | Réponse | Accepter, refuser avec motif prédéfini ou laisser expirer. Le parent reçoit un seul statut final de réponse. |
| F26 P0 | Déplacement | L’enseignant confirme une heure d’arrivée plausible et peut annoncer un retard. Le parent peut refuser une modification. |
| F27 P0 | Adresse de rendez-vous | L’enseignant affecté débloque les indications dans la fenêtre autorisée. Annuler ferme immédiatement cet accès. |
| F28 P0 | Discussion | Ouvrir un fil par demande entre adultes, tracer lecture et envoi, bloquer et signaler depuis chaque message. |
| F29 P0 | Rappels | Programmer la veille et une heure avant si ces dates sont futures. Un report annule les précédents rappels. |
| F30 P0 | Arrivée | Le parent communique un code à usage unique sur place. Un code erroné ne démarre aucune séance. |
| F31 P0 | Fin | L’enseignant saisit le travail effectué. Le parent confirme ou ouvre une contestation. |
| F32 P0 | Bilan | Séparer acquis, difficultés, devoirs et prochaine étape. Aucun autre enseignant n’y accède par défaut. |
| F33 P0 | Paiement direct | Afficher séparément « Déclaré payé » et « Réception confirmée ». Divergence vers assistance. |
| F34 P0 | Historique | Filtrer par enfant, mois et état. Une séance annulée reste identifiable. |
| F35 P0 | Annulation | Montrer l’effet financier avant confirmation, libérer le créneau et tracer auteur et motif. |
| F36 P0 | Absence | Après délai de grâce, recevoir la déclaration et la réponse adverse. Aucun débit automatique. |
| F37 P0 | Évaluation | Un avis par séance terminée, note de 1 à 5 et texte modérable. Afficher le nombre d’avis publiés. |
| F38 P0 | Assistance | Remettre un numéro de dossier et suivre ouvert, en cours, décision, recours et clôture. |
| F39 P0 | Vérification interne | Attribuer le dossier, cocher les contrôles et justifier toute décision. La publication exige les validations requises. |
| F40 P0 | Référentiels | Désactiver une matière pour les nouvelles offres sans effacer les anciennes réservations. |
| F41 P0 | Modération | Masquer un contenu signalé, documenter la décision et permettre une demande de réexamen. |
| F42 P0 | Journal | Filtrer par date, agent et opération. Masquer secrets, contenu scolaire et coordonnées. |
| F43 P0 | Vie privée | Demander export ou fermeture, confirmer l’identité et expliquer les éléments encore conservés. |
| F44 P0 | Exploitation | Alerter sur les expirations en retard et les flux interrompus. Un incident cartographique laisse la liste utilisable. |
| F45 P1 | Favoris | Retrouver les profils enregistrés sans recevoir de notification de leurs déplacements. |
| F46 P1 | Comparaison | Comparer au plus trois offres sur une durée identique et un même lieu. |
| F47 P1 | Répétition | Générer les occurrences hebdomadaires, signaler chaque conflit et confirmer uniquement les dates choisies. |
| F48 P1 | Report négocié | Conserver l’ancien créneau jusqu’à l’acceptation atomique du nouveau. |
| F49 P1 | Mobile Money | Proposer Wave, Orange Money ou MTN selon contrat et disponibilité. Un retour navigateur ne valide jamais seul un règlement. |
| F50 P1 | Reçus | Après encaissement vérifié, produire une référence unique et un justificatif téléchargeable. |
| F51 P1 | Remboursement | Empêcher le cumul au-delà du montant encaissé. Montrer en attente jusqu’à confirmation externe. |
| F52 P1 | Revenus | Distinguer brut, commissions, montants contestés et net effectivement versé. |
| F53 P1 | Rapprochement | Importer un relevé, isoler références absentes, écarts de montant et doublons, exporter les écarts. |
| F54 P1 | Progression | Comparer des évaluations de même barème par matière, avec dates et commentaires. |
| F55 P1 | Documents pédagogiques | Limiter formats et taille, analyser les fichiers et délivrer un lien temporaire aux participants autorisés. |
| F56 P1 | Pilotage | Suivre recherches sans résultat et couverture par commune, période et discipline, sans points individuels. |
| F57 P2 | Liste d’attente | Alerter une famille sur une offre compatible sans lui réserver automatiquement le créneau. |
| F58 P2 | Forfaits | Décompter une unité par cours validé et restaurer le solde après décision de remboursement applicable. |
| F59 P2 | Multi-ville | Activer une nouvelle ville avec catalogue, tarifs, zones et support locaux indépendants. |
| F60 P2 | Langues | Changer la langue sans perdre la réservation en cours. Prévoir libellés longs et formats locaux. |

## 4. Moteur de proximité en temps réel

### 4.1 Acquisition et confidentialité

- **Parent** — Position ponctuelle facultative au clic. Afficher le quartier détecté et demander confirmation. L’origine est figée pour la recherche. Une adresse choisie sur la carte est utilisable même si le parent se trouve dans une autre commune. Si seul le quartier est connu, annoncer « Depuis le centre du quartier ». Exiger le point de rendez-vous avant la demande.
- **Enseignant** — Session volontaire au premier plan de 60 min renouvelable. Actualiser au déplacement de 100 m avec intervalle minimal de 10 s, ou toutes les 30 s à l’arrêt avec une mesure fraîche. À la mise en pause, envoyer arrêt si possible et fermer le capteur. Sur le Web utiliser HTTPS, vérifier la permission et arrêter le suivi à la fermeture de la vue. En reprise, demander une nouvelle activation si la session est close.
- **Serveur** — Un point courant par enseignant, jamais de parcours enregistré au pilote. Refuser précision hors de ]0, 150] m, date future au-delà de 5 s, mesure de plus de 45 s à réception, séquence antérieure ou session révoquée. Expiration au plus tôt entre mesure + 90 s et fin de session. Une simple connexion réseau ne renouvelle pas la mesure. Exclure dès l’échéance même si la tâche de purge est en retard. Supprimer le point à l’arrêt, purge de secours chaque minute.
- **Affichage** — Retourner une zone de quartier commune à plusieurs résultats et des tranches « moins de 1 km », « 1 à 2 km », « 2 à 5 km », « 5 à 10 km », « 10 km ou plus ». Aucun marqueur sur le point GPS réel. Limiter changements d’origine et requêtes par compte, détecter le balayage systématique, regrouper davantage les zones peu denses. Le rang lui-même peut révéler des indices de localisation. Tester ce risque avant ouverture publique.
- **Rendez-vous** — Seul le répétiteur affecté à une séance confirmée peut lire le point familial et les indications à partir de 60 min avant le début jusqu’à la fin ou annulation. Pour un départ immédiat, accès dès confirmation. Lecture dédiée et auditée, jamais dans le chat automatique, les notifications ou la recherche. Prévenir la famille qu’une adresse déjà lue peut avoir été mémorisée.

### 4.2 Sélection déterministe

1. Vérifier le parent, son origine confirmée, les limites de requêtes, la matière, la classe, la durée, le plafond et les exclusions réciproques.
2. En mode immédiat, proposer un début dans les 60 prochaines minutes. Conserver les enseignants approuvés, actifs, libres maintenant, diffusant une mesure valide, offrant la combinaison exacte et desservant le lieu. Vérifier rayon parent (2, 5 ou 10 km) et rayon enseignant simultanément, bornes incluses.
3. Calculer à vol d’oiseau sur la sphère terrestre avec un type géographique. Vérifier le temps de trajet estimé si le fournisseur est disponible, plus 10 min de marge et le temps avant la séance suivante. Sinon afficher « Arrivée à confirmer », bloquer la confirmation jusqu’à accord sur l’heure. Ne jamais convertir mécaniquement les kilomètres en minutes.
4. Écarter les offres au-dessus du plafond total. Retenir une seule offre par enseignant, la moins chère compatible. Trier par distance calculée croissante, puis début possible, prix total et identifiant stable. Appliquer les tranches après le tri. Si l’écart entre deux distances est inférieur à la somme des incertitudes des deux mesures et de deux fois celle de l’origine, indiquer « Distances proches, ordre estimé ». Si précision inconnue, garder la mention estimative.
5. En mode planifié, remplacer le point courant par la couverture de l’adresse, vérifier agenda et déplacements, trier par créneau compatible puis prix et identifiant. Ne pas utiliser le GPS du moment.
6. Retourner les 20 premiers résultats avec curseur rattaché à la version de recherche. Changement de filtre ou version périmée implique une nouvelle première page. Revalider au devis, à l’envoi et à l’acceptation. Une réservation confirmée reste valide quand le GPS se coupe.

Exemple SQL de présélection interne, paramètres liés. La vue des candidats intègre les droits, blocages, matières et disponibilités. Le service applique ensuite le contrôle de trajet avant pagination.
 
~~~sql
WITH origine AS (
  SELECT ST_SetSRID(ST_MakePoint(:longitude, :latitude),4326)::geography AS p
)
SELECT c.tutor_id, c.start_at, c.total_xof,
       ST_Distance(l.point, o.p) AS distance_m
FROM eligible_candidates c
JOIN live_presence l USING (tutor_id)
CROSS JOIN origine o
WHERE l.expires_at > CURRENT_TIMESTAMP
  AND l.accuracy_m > 0 AND l.accuracy_m <= 150
  AND ST_DWithin(l.point, o.p, :parent_radius_m)
  AND ST_DWithin(l.point, o.p, c.radius_m)
ORDER BY distance_m, c.start_at, c.total_xof, c.tutor_id;
~~~

### 4.3 Synchronisation

POST de recherche → instantané avec version et durée de validité → abonnement privé par jeton court lié au parent et à la recherche. Le serveur recalcule les recherches concernées par l’ancienne et la nouvelle zone. Envoyer un classement expurgé avec numéro croissant, y compris lorsqu’un enseignant sort du rayon. Ne jamais diffuser le flux GPS à tous les clients.

Écarter les doublons. En cas de trou dans la séquence, redemander l’instantané. Si le canal tombe, signaler « Mise à jour interrompue », consulter toutes les 30 s tant que la vue est ouverte et supprimer localement toute fiche expirée. Après 90 s sans état fiable, masquer le classement immédiat. Reconnexion avec attente progressive et aléatoire. Fermer l’abonnement au changement de compte. Conserver la sélection par identifiant même si le rang change.

## 5. Réservation, présence et argent

### 5.1 Deux agendas à protéger

Durées proposées de 60, 90 et 120 minutes. Intervalles semi-ouverts [début, fin[ stockés en UTC. Ajouter des marges de trajet au calendrier enseignant. Une demande en attente n’accapare pas le calendrier du répétiteur. Limiter à une demande ouverte par enfant sur une période donnée. Expiration proposée de 5 min en immédiat et du minimum entre 12 h et le début en planifié.

| État de départ | Action autorisée | Effet et état obtenu |
|---|---|---|
| Brouillon | Parent valide devis de moins de 5 min | Créer EN_ATTENTE et envoyer l’alerte |
| EN_ATTENTE | Refus, retrait ou délai écoulé | REFUSÉE, ANNULÉE ou EXPIRÉE, proposer une nouvelle recherche |
| EN_ATTENTE | Répétiteur accepte exactement le créneau | Verrouiller agenda et enfant, contrôler droits et prix, CONFIRMÉE en direct ou OPTION pour paiement intégré |
| EN_ATTENTE | Autre horaire proposé | CONTRE_PROPOSITION, accord parent requis avant même contrôle transactionnel |
| OPTION | Paiement vérifié dans les 10 min et avant le début | CONFIRMÉE, convertir le blocage en réservation |
| OPTION | Échéance atteinte | EXPIRÉE, libérer blocage, traiter tout paiement tardif séparément |
| CONFIRMÉE | Départ puis arrivée signalés | EN_ROUTE puis SUR_PLACE, notification sans coordonnées |
| SUR_PLACE | Code valide du parent | EN_COURS, horodatage serveur |
| EN_COURS | Bilan déposé | À_VALIDER, rappeler au parent après 24 h |
| À_VALIDER | Parent confirme | TERMINÉE, ouvrir avis et clôture financière |
| À_VALIDER | Désaccord ou silence pendant 48 h | Revue assistance, aucune libération financière automatique |
| CONFIRMÉE ou EN_ROUTE ou SUR_PLACE | Annulation avant démarrage | ANNULÉE, couper accès et annuler rappels |
| SUR_PLACE ou CONFIRMÉE | Absence déclarée après 15 min | Examiner le dossier et suspendre tout versement jusqu’à décision |

Tout état non terminal peut porter un litige indépendant. Contre-proposition soumise à l’échéance initiale. La fin anticipée d’un cours passe par le bilan avec durée réelle et validation des deux parties. Le code de présence comporte 6 chiffres, expire en 10 min, est stocké sous forme de condensat protégé et bloqué après 5 échecs. Assistance pour récupération avec contrôle des deux adultes. Aucun démarrage fondé sur la seule localisation.

### 5.2 Tarification et rapprochement

Prix en entiers XOF. Arrondir le prix de la durée une fois au franc le plus proche, moitié supérieure. Total = cours + déplacement forfaitaire + frais parent annoncés − remise plafonnée au sous-total. Sauvegarder toutes les composantes et la version de la règle. Le pilote fixe frais plateforme et remise à zéro.

**Exemple** — 3 000 F/h × 90/60 = 4 500 F. Avec 500 F de déplacement, le parent voit 5 000 F avant l’envoi. Un plafond de 4 900 F exclut cette offre. Si le tarif devient 3 500 F/h après confirmation, le prix confirmé reste 5 000 F.

Au pilote, règlement direct en fin de séance. L’application conserve les déclarations contradictoires et ne présente aucune déclaration comme une preuve bancaire. Annulation gratuite avant démarrage proposée au pilote, sans pénalité automatique. Définir les conditions d’absence et d’indemnisation avec les parties avant généralisation.

En P1, ouvrir une tentative unique par intention. Vérifier signature du prestataire, référence, devise, montant et état par confirmation serveur. Enregistrer l’identifiant externe une seule fois. Un succès tardif ne réactive jamais une option expirée. Placer en rapprochement et initier le remboursement après contrôle. Distinguer paiement, remboursement, versement et conflit. Une écriture validée se corrige par écriture inverse liée. Rapprocher chaque jour. Ne lancer de collecte pour compte de tiers qu’après validation contractuelle et juridique du circuit choisi.

## 6. Design UI/UX et parcours d’écran

### Grammaire visuelle

Identité proposée « MINPROF » en bleu nuit #142D43, action principale vert profond #006758 sur blanc, fond #F3F7F5, sélection menthe #D8F3E8, accent abricot #FFD9A6 avec texte nuit. Réserver le rouge sombre #A12A34 aux erreurs accompagnées d’un libellé. Typographie système, titres 28/34, sous-titres 20/26, corps 16/24 et métadonnées 14/20. Grille de 8 unités, marges de 16 à 32, cartes de rayon 20, champs de hauteur minimale 52, cibles tactiles 48 × 48. Une action principale par étape.

- **Téléphone < 600 px logiques** — Navigation basse Explorer, Séances, Messages, Compte. Carte rétractable et liste verticale, bouton principal au-dessus de la zone système. Filtres en panneau bas avec compteur et réinitialisation. Conserver les saisies lorsque le clavier s’ouvre.
- **Tablette de 600 à 1 023** — Rail compact, filtres en tiroir, carte au-dessus de la liste en portrait. Deux panneaux en paysage si les fiches disposent de 360 unités.
- **Web dès 1 024** — Barre de navigation, colonne résultats de 400 à 480, carte flexible fixe pendant le défilement, détail en panneau latéral ou route dédiée. URL partageable avec matière et niveau uniquement. Retour navigateur fidèle. Tableaux administratifs transformés en fiches sur téléphone.
- **Réactivité** — Transitions de 180 à 240 ms, respecter la réduction de mouvement, éviter tout recentrage pendant un geste. Un nouveau rang se signale dans un bandeau si une fiche est en cours de lecture. Indicateur de chargement réservé à la zone modifiée.
- **Accessibilité** — Parcours clavier complet, focus visible, fermeture par Échap, retour au déclencheur, lecture vocale des prix et distances, texte agrandi à 200 %, contraste cible 4,5:1 pour texte courant. La liste assure toutes les fonctions de la carte. Aucun statut indiqué par la seule couleur.

### Inventaire des écrans

| Route logique | Contenu et action principale | Cas à traiter |
|---|---|---|
| A01 / | Promesse, choix du rôle, aide | Reprise de session |
| A02 /acces | Pays, téléphone, code et renvoi | Délai, erreur et récupération |
| A03 /confidentialite | Finalités, permissions, refus | Continuer avec quartier |
| P01 /foyer | Enfants, niveau et besoin | Premier enfant, archivage |
| P02 /lieux | Favoris, recherche et épingle | Repère incomplet, hors zone |
| P03 /explorer | Matière, niveau, durée, date | Formulaire incomplet |
| P04 /resultats | Carte, liste, rayon, budget, rang | Réseau faible, expiration |
| P05 /prof/:id | Badges expliqués, avis et agenda | Profil indisponible |
| P06 /devis | Enfant, lieu résumé, prix et politique | Devis expiré |
| P07 /demande/:id | Compte à rebours, retrait, réponse | Contre-proposition |
| P08 /seances | À venir, passées, contestées | Aucun cours |
| P09 /rendez-vous/:id | Heure, contact, code et arrivée | Retard, absence |
| P10 /bilan/:id | Synthèse, règlement, avis | Contester |
| P11 /paiement/:id | Opérateur, montant et suivi | Retour sans confirmation |
| T01 /candidature | Identité, diplômes, dépôt sécurisé | Reprise et rejet motivé |
| T02 /offres | Matières, niveaux, tarif et rayon | Aucune combinaison valide |
| T03 /agenda | Semaine, exceptions et trajets | Chevauchement |
| T04 /disponible | Interrupteur, précision et temps restant | GPS refusé ou imprécis |
| T05 /demandes | Quartier, besoin, durée, rémunération | Déjà attribuée |
| T06 /intervention/:id | Départ, accès adresse, arrivée et code | Accès trop tôt |
| T07 /compte-rendu | Acquis, difficultés et exercices | Brouillon local protégé |
| T08 /recettes | Période, reçus, écarts | Paiement contesté |
| C01 /messages | Fils et signalements | Blocage et renvoi |
| C02 /alertes | Rappels et préférences | Notifications désactivées |
| C03 /aide | Questions, dossier, suivi | Appel de décision |
| C04 /compte | Sessions, rôle, confidentialité | Fermeture en cours |
| B01 /admin | Volumes, couverture, incidents | Données trop rares |
| B02 /admin/dossiers | File, pièces, décision | Conflit d’attribution |
| B03 /admin/litiges | Chronologie et résolution | Justificatif manquant |
| B04 /admin/finance | Transactions et rapprochement | Écart ou doublon |
| B05 /admin/catalogue | Zones, matières, versions de règles | Prévisualiser avant activation |
| B06 /admin/audit | Agent, opération et période | Export restreint |

**Microtextes** — « Votre téléphone est peut-être loin du lieu du cours. Confirmez le quartier. » · « Le signal de ce répétiteur a expiré. Vous pouvez consulter ses prochains créneaux. » · « Votre paiement est en cours de vérification. Ne payez pas une deuxième fois. »

## 7. Architecture full-stack proposée

Flutter pour les trois clients avec Material 3, routage déclaratif et gestion d’état Riverpod. Serveur Django REST Framework, ASGI et Channels, PostgreSQL/PostGIS, Redis pour diffusion et files, travailleurs Celery pour tâches différées, stockage objet privé pour pièces. Cette combinaison vise la continuité avec l’orientation Django de MINPROF. Conserver les pages publiques existantes si elles répondent aux besoins de référencement. Valider l’hébergement ASGI, les extensions géographiques et les connexions persistantes avant engagement.

**Organisation** — applications/flutter/lib/features/{auth,household,discovery,tutors,booking,chat,billing,admin}. Dans chaque fonctionnalité, séparer interface, contrôleur, règles et dépôt de données. Le composant de carte ne décide ni du rang ni de l’éligibilité. Côté serveur, modules accounts, catalog, geo, scheduling, lessons, payments, safety et operations. Les modules communiquent via services et événements après validation en base.

**Réactivité** — Un état de recherche est identifié par origine opaque, filtres, mode et version. Annuler les requêtes précédentes lors d’un changement, ignorer toute réponse tardive, temporiser la saisie de 300 ms. Les états possibles sont initial, chargement, résultats, vide, périmé, accès refusé et indisponible. Seules les préférences non sensibles sont disponibles hors connexion. Aucune acceptation ou confirmation simulée hors ligne.

**Dépendances externes** — Interfaces remplaçables pour cartographie, géocodage, itinéraire, SMS, notifications et paiements. Vérifier couverture locale, conditions d’attribution, coûts, quotas et confidentialité avant choix. La carte peut tomber sans bloquer les favoris d’adresse ou une saisie de quartier. Ne transmettre aux prestataires que les données nécessaires.

### Modèle relationnel minimal

UUID par entité, horodatages UTC, version de concurrence sur les objets modifiables. Les noms suivants décrivent le schéma cible.

| Entités | Champs et contraintes structurantes |
|---|---|
| account, role_grant, session | téléphone normalisé unique, état, rôle, périmètre, révocation |
| consent | compte, finalité, version, accord, retrait, date |
| household, learner, address | propriétaire, surnom, niveau, alias, quartier, point privé et indications protégées |
| tutor, credential | compte unique, statut, type de pièce, clé privée, décision, contrôleur, échéance |
| subject, grade, offer | matière, niveau, répétiteur, durée, tarif XOF positif, déplacement, version |
| service_area | répétiteur, polygone ou quartier, rayon en mètres, index spatial |
| availability, exception | jour local ou date, plage, nature de l’exception, fuseau |
| live_presence | tutor_id unique, session, séquence, point geography(Point,4326), précision, mesure, expiration. GiST sur point et index sur expiration |
| search_session | parent, origine privée temporaire, filtres, version, échéance, suppression à fermeture ou après 10 min d’inactivité |
| quote | offre, propriétaire, lieu référencé, détail immuable, échéance |
| booking, allocation | parties, enfant, devis, état, bornes, marge, version. Exclusion des chevauchements actifs par professeur et par enfant |
| meeting_private | réservation unique, copie chiffrée du lieu, fenêtre d’accès et date de purge |
| lesson, report, review | réservation unique, présence, horaires réels, bilan, note bornée, modération |
| thread, message, block | réservation, auteur, identifiant client unique par auteur, corps, date de lecture, relation bloquée |
| payment, provider_event, refund, ledger | montants XOF, statut, événement externe unique par prestataire, lien de contrepassation |
| dispute, evidence, audit | motif, agent, statut, décision et références, pas de point GPS |
| outbox, notification | événement, version, destinataire, canal, clé de déduplication, nombre d’essais |

L’allocation s’écrit dans la même transaction que le changement d’état. Verrouiller les calendriers dans un ordre stable. Utiliser des contraintes d’exclusion par intervalle sur les allocations actives. Libérer explicitement les options expirées sous verrou. Deux validations concurrentes produisent une confirmation et un conflit HTTP 409. Envoyer les notifications après commit via une boîte d’envoi transactionnelle.

### Contrat API proposé

Préfixe /api/v1. Le serveur déduit l’auteur de la session. Exiger Idempotency-Key sur les commandes financières et de réservation. Même clé et même corps redonnent le résultat initial, même clé et corps différent donnent 409. Utiliser une version attendue pour chaque transition. Répondre avec code stable, message français, champs invalides et identifiant de requête.

| Méthode et chemin | Données entrantes → résultat |
|---|---|
| POST /auth/challenges puis /auth/verify | téléphone, code → session et rôles |
| GET et POST /household/learners | liste privée ou création d’enfant |
| POST /addresses | quartier, point confirmé, alias → référence privée |
| POST /tutors/applications | éléments du dossier → état de revue |
| PUT /me/offers et /me/calendar | données versionnées → nouvelles versions |
| POST /me/presence | consentement actif → session et échéance |
| PUT /me/presence/{id} | séquence, mesure, précision → validité |
| DELETE /me/presence/{id} | révocation → retrait immédiat |
| POST /searches | référence de lieu, besoin, limites → instantané et jeton court |
| GET /searches/{id} | curseur facultatif → page et version |
| WS /events | authentification à l’ouverture, abonnement autorisé → événements privés |
| GET /tutors/{id} | profil public filtré, badges, offres |
| POST /quotes | offre, lieu, durée, début → prix et échéance |
| POST /bookings | devis, enfant, mode → demande |
| POST /bookings/{id}/actions | action et version → état ou conflit |
| GET /bookings/{id}/meeting | contrôle de fenêtre → indications, cache interdit |
| POST /bookings/{id}/messages | identifiant client et texte → accusé |
| POST /bookings/{id}/reports et /reviews | bilan ou avis selon rôle → ressource |
| POST /payments et /callbacks/{provider} | intention ou événement authentifié → état serveur |
| POST /disputes | réservation, motif → numéro de dossier |
| POST /admin/applications/{id}/decision | décision, motif, version → changement audité |

Exemple d’événement à la famille, données fictives. Le délai restant est corrigé par l’âge de la réponse et ne se prolonge pas à la simple relecture.

~~~json
{"type":"search.snapshot","search_id":"s1","version":18,"items":[
 {"tutor_id":"t2","name":"Awa K.","area":"Cocody","distance_band":"< 1 km",
  "age_s":12,"valid_for_s":78,"total_xof":5000,"arrival":"to_confirm"}
]}
~~~

Erreurs attendues — 401 session expirée, 403 rôle interdit, 404 objet privé non visible, 409 créneau ou version en conflit, 410 devis expiré, 422 combinaison invalide, 429 quota avec délai, 503 dépendance indisponible. Conserver les données de formulaire non sensibles et afficher l’action de reprise adaptée.

## 8. Qualité, exploitation et protection

- **Mineurs** — Responsable adulte pour les échanges, présence d’un adulte référent convenue au rendez-vous. Aucun nom complet d’enfant, école ou adresse dans les résultats. Bouton de signalement depuis le cours, arrêt du contact et file prioritaire. Une vérification de diplôme ne garantit pas le comportement d’une personne.
- **Protection** — Contrôles d’accès objet par objet, sessions Web par cookies sécurisés avec protection CSRF, jetons mobiles courts et renouvellement protégé, second facteur du personnel. Isoler les pièces, chiffrer les communications et les champs sensibles, faire tourner les secrets. Interdire coordonnées dans URL, outils analytiques, journaux de requêtes et rapports de plantage. Isoler les données de présence des sauvegardes durables.
- **Conservation** — Proposer suppression des indications de rendez-vous 24 h après clôture hors justification de litige, des brouillons abandonnés après 30 jours et des messages 90 jours après clôture. Avant production, faire valider en Côte d’Ivoire les finalités, formalités applicables, sous-traitants, transferts, droits des personnes, durées des justificatifs, obligations financières et conditions des cours impliquant des mineurs.
- **Objectifs de pilote à mesurer** — Avec 1 000 enseignants actifs, 200 recherches simultanées et 35 mesures par seconde, viser un 95e percentile inférieur à 1,5 s pour la recherche hors rendu de carte et 5 s entre mesure acceptée et liste mise à jour. Afficher séparément l’âge de la mesure. Tester 30 min en charge et simuler une perte du réseau. Objectif mensuel de disponibilité 99,5 %.
- **Continuité** — Sauvegardes chiffrées et journal de transactions pour les données durables. Objectifs de perte maximale 15 min et remise en service 4 h, exercice de restauration avant lancement puis trimestriel. Après redémarrage, présence inactive jusqu’à nouvelle mesure autorisée. Réconcilier paiements et événements en attente.
- **Livraison** — Environnements isolés, migrations additives et réversibles, tests de contrat, analyse statique, compilation des trois cibles, revue d’accessibilité, alertes et retour arrière par fonctionnalité. Ne pas migrer la base réelle dans le cadre d’une maquette.

## 9. Scénarios de recette prioritaires

| Test | Mise en situation | Résultat obligatoire |
|---|---|---|
| R01 | Parent à Marcory, Maison à Cocody | Distance calculée depuis Maison |
| R02 | 400 m occupé, 850 m libre, 1 600 m libre | 850 m premier, aucun point précis livré |
| R03 | 5 000 m puis 5 001 m pour un rayon de 5 km | Premier inclus, deuxième exclu |
| R04 | Mesure âgée de 89 puis 90 s | Disparition à 90 s même sans tâche de purge |
| R05 | Séquence 8 reçue après 9, puis arrêt et paquet tardif | Aucune réapparition |
| R06 | GPS refusé des deux côtés | Quartier manuel pour le parent, planification pour le professeur |
| R07 | 2 offres à 5 000 et 5 500 F, plafond 5 000 | Une seule offre, total exact |
| R08 | Professeur en déplacement aujourd’hui, disponible samedi | Recherche planifiée indépendante de sa présence |
| R09 | Deux acceptations simultanées du même créneau | Une allocation, conflit explicite pour l’autre |
| R10 | Adresse lue à H−61 min, H−60 et après annulation | Refus, autorisation du seul affecté, refus |
| R11 | Rejouer le code correct puis tester un autre foyer | Aucun second démarrage, accès croisé impossible |
| R12 | Coupure après envoi et renvoi identique | Une demande, une notification |
| R13 | Deux événements de paiement identiques puis succès tardif d’une autre option | Un encaissement par transaction, aucun créneau réactivé |
| R14 | Perte de la carte puis du canal temps réel | Liste disponible puis retrait des états périmés |
| R15 | Navigation clavier, lecteur d’écran, largeur 360 et texte à 200 % | Toutes les actions atteignables sans dépendre de la carte |
| R16 | Suspension pendant un cours | Diffusion coupée, assistance alertée, dossier préservé |
| R17 | Restauration de sauvegarde | Aucune ancienne présence active ni double notification |
| R18 | Écart de distance inférieur à la précision | Ordre présenté comme estimatif et stable |
| R19 | Passage parent vers répétiteur sur appareil partagé | Aucun bilan ni flux du foyer visible |
| R20 | Rechercher coordonnées dans réponse, journaux et outils de suivi | Aucune coordonnée privée exposée |

## 10. Déploiement et arbitrages

1. **Étude terrain** — Tester la découverte et la compréhension des distances avec cinq parents et cinq enseignants volontaires. Mesurer les temps de trajet réels, le coût des SMS et la qualité du géocodage des repères locaux.
2. **Socle** — Authentification, rôles, foyer, contrôle des dossiers et catalogue. Sortie si accès entre foyers interdit et première offre vérifiée.
3. **Parcours vertical** — Disponibilité, recherche, demande et séance directe. Sortie si R01 à R12 et R14 à R20 réussissent sur les cibles concernées et si aucune fuite de position n’est constatée.
4. **Pilote limité** — Une commune, support identifié, surveillance des annulations et retours hebdomadaires. Désactiver la présence par configuration si des coordonnées filtrent. Garder l’agenda accessible.
5. **Extension** — Paiements intégrés uniquement après contrats, environnement de test, R13 et rapprochement vérifié. Puis répétitions, suivis et nouvelles villes selon demande.

**Décisions du porteur** — Confirmer la marque et la commune pilote, les pièces exigées et le responsable de vérification, les frais et la politique d’annulation, le fournisseur de cartes et de paiement, le budget mensuel et les horaires de l’assistance. Estimer le coût mensuel par volumes de codes SMS, recherches géocodées, itinéraires, affichages carte, stockage, supervision et heures de support. Aucun prix fournisseur n’est présumé.

**Références techniques à consulter lors de l’implémentation** — [Flutter, conception adaptative](https://docs.flutter.dev/ui/adaptive-responsive) · [PostGIS, ST_DWithin](https://postgis.net/docs/ST_DWithin.html) · [MDN, suivi de position Web](https://developer.mozilla.org/fr/docs/Web/API/Geolocation/watchPosition). Les seuils de ce dossier sont des choix de produit.
