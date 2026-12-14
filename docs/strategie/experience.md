# MINPROF sur téléphone · du besoin au bilan

**Décision proposée.** En haut de l’écran, faire apparaître le lieu du cours, le travail à réaliser et ce que la famille paiera. Une fois la séance terminée, répondre à la question « Que peut faire l’élève seul maintenant ? ». Le parent qui organise le cours à distance doit pouvoir suivre ce fil sans géolocaliser l’enfant.

Cette revue porte sur le code et les captures du commit `17f5c56`. Les écrans ci-dessous sont des propositions, leurs seuils sont à valider sur le terrain. Aucun entretien utilisateur ni essai sur téléphone physique n’a été réalisé ici.

## Ce que montrent les écrans actuels

| Constat vérifiable | Conséquence possible | Décision à tester |
|---|---|---|
| Sur [la capture mobile](../mobile.png) de 360 × 800 px, la première fiche commence vers 595 px. Son prix et son bouton sont sous la barre de navigation. | Le parent doit défiler avant de savoir si une offre rentre dans son budget. | Replier les quatre sélecteurs une fois le besoin confirmé et afficher le prix sur la première ligne de la fiche. |
| Sur [le grand écran](../explorer.png), les portraits sur la carte semblent indiquer des positions. Dans `map.dart`, les emplacements correspondent à des rangs fixes. | Un changement de rang peut être pris pour un déplacement. | Retirer les portraits du schéma. Garder la liste complète, proposer une zone de desserte agrégée seulement si elle est fiable. |
| `account.dart` demande latitude et longitude pour un lieu précis. Le centre de quartier permet de chercher, mais la demande exige un point confirmé. | Une famille loin de la maison peut se retrouver bloquée au moment du devis. | Afficher « Point à confirmer » dès le choix du lieu. Proposer une épingle, une saisie de repère et une aide de l’assistance. |
| `account.dart` conserve un objectif dans le foyer. Dans `explorer.dart`, la demande contient le devis et l’enfant. | L’enseignant ignore quel travail préparer. | Créer un objectif propre à la séance, présenté pour accord avant transmission. Garder le dossier familial privé. |
| La formule de `breakdown` affiche un taux horaire multiplié par des minutes. Le total de la démo est juste. | La famille peut difficilement refaire le calcul. | Écrire « 1 h 30 à 3 000 F CFA par heure » puis afficher les montants calculés par le serveur. |

Les chemins Flutter cités sont relatifs à [apps/flutter/lib](../../apps/flutter/lib/). Les vues résident dans `features/account`, `features/discovery` et `features/booking`.

## Maquette A · parent à distance

Exemple fictif à Cocody, avec besoin et lieu déjà confirmés. Les textes du bouton et les montants figurent ensemble à taille normale. En texte agrandi, autoriser le retour à la ligne et un défilement unique.

```text
MINPROF                    Parent · Menu
Où aura lieu le cours ?
Maison · Cocody                Modifier
3e · Physique-chimie · 1 h 30
Calculer une puissance         Modifier

[ Maintenant ] [ Planifier ]
Budget total · 5 000 F CFA     Filtres

1 offre dans votre budget
┌──────────────────────────────────────┐
│ Awa K.                  5 000 F CFA  │
│ 1 h 30 · déplacement compris         │
│ Identité et diplôme vérifiés         │
│ Moins de 1 km · estimation           │
│ Signal reçu il y a 13 s              │
│ Heure d’arrivée à confirmer          │
│ [ Voir le profil et le prix ]        │
└──────────────────────────────────────┘
Explorer   Séances   Messages   Compte
```

**Premier usage.** Demander le quartier manuellement et proposer « Je suis sur le lieu du cours » pour une position ponctuelle volontaire. Afficher le quartier retenu avant enregistrement. Si seul le centre est connu, afficher « Distance depuis le centre de Cocody » puis « Préciser le lieu » au lieu d’ouvrir un devis impossible. Une assistance à la saisie ne doit jamais exposer le point à un agent généraliste. Si le fond de carte échoue, conserver le favori confirmé ou permettre de reprendre plus tard la confirmation du point.

**Objectif.** Proposer un petit choix adapté au couple matière et classe, avec « Je souhaite que le répétiteur m’aide à préciser le besoin ». Ne pas présenter cet objectif comme une capacité certifiée du professeur. Seuls les enseignants qui reçoivent une demande ont accès au libellé approuvé. Exclure les notes, diagnostics médicaux et noms d’école de ce libellé.

**Devis.** Le bouton envoie une demande. L’acceptation par le répétiteur reste nécessaire. Les heures ci-dessous illustrent une demande créée à 13 h 15 à Abidjan.

```text
Awa K. · Maison à Cocody
Aujourd’hui à 14 h · heure d’Abidjan
Travail demandé
Calculer une puissance à partir de U et I
[✓] Partager cet objectif avec Awa K.

1 h 30 à 3 000 F CFA par heure
Cours                        4 500 F CFA
Déplacement                    500 F CFA
Total à payer après le cours 5 000 F CFA

Devis valable jusqu’à 13 h 20.
Annulation gratuite avant démarrage.
Un adulte doit être présent sur place.
Adresse accessible après confirmation,
au plus tôt une heure avant le début.
Une adresse déjà lue peut être mémorisée.

[ Envoyer la demande à Awa K. ]
```

La case illustre le choix **après** action du parent. Elle doit être vide initialement. Si elle reste vide, omettre le texte de la demande transmise. Un changement de lieu, enfant, offre, durée ou prix impose un nouveau devis et une nouvelle confirmation. Conserver le budget lorsque l’offre disparaît. Pour un plafond de 4 900 F CFA dans l’exemple, proposer « Modifier mon budget » ou « Changer la durée » sans élargissement automatique.

## Maquette B · répétiteur au premier plan

```text
Disponible encore 38 min      Me retirer
Signal reçu il y a 20 s
Le quartier et la tranche de distance
sont visibles pendant votre disponibilité.

Demande · Réponse avant 13 h 20
Cocody · 3e · Physique-chimie
14 h à 15 h 30 · heure d’Abidjan
Objectif transmis par le parent
Calculer une puissance à partir de U et I

Cours 4 500 F CFA · Trajet 500 F CFA
À recevoir en direct       5 000 F CFA

[ Je peux arriver à 14 h ]
[ Proposer une autre heure ]  Refuser
```

Avant acceptation, masquer le surnom, l’adresse et les indications précises. En cas de refus d’accès GPS, rendre accessible « Gérer mes cours planifiés ». Séparer visuellement le temps restant de la session volontaire et la fraîcheur de la mesure. Sans mesure valide, afficher « Signal expiré · vous ne figurez plus dans les résultats immédiats ». Après confirmation, la perte du GPS ne doit pas annuler la séance. Sur place, demander le code à l’adulte convenu.

**Bilan en moins de deux minutes, hypothèse à mesurer.** Après un premier exercice accompagné, proposer un second avec d’autres valeurs. Le répétiteur consigne une observation et un prochain essai. Le parent peut confirmer que la séance a eu lieu ou signaler un désaccord. Le paiement reste une déclaration distincte.

| Champ proposé | Exemple simple à relire en famille |
|---|---|
| Objectif | Calculer la puissance d’une lampe à partir de sa tension et de son intensité. |
| Premier essai | A choisi la formule avec une aide. |
| Essai de fin | Avec 6 V et 2 A, a trouvé 12 W sans aide. |
| Point à revoir | Distinguer watts et ampères. |
| À refaire | Avec 9 V et 2 A, quelle puissance obtient-on ? Vérifier ensemble après l’essai. |

Prévoir « Non observé » pour ne pas imposer une réussite artificielle. Une observation pendant un cours ne suffit pas à conclure à une maîtrise durable. Faire valider les exemples et le vocabulaire par des enseignants du programme concerné avant diffusion.

## Maquette C · téléphone partagé

```text
MINPROF                         Verrouillé
[ Reprendre ma session ]
[ Utiliser un autre compte ]

Une notification vous attend.
```

- À la mise en arrière-plan sur appareil partagé, masquer immédiatement les vues sensibles, fermer les abonnements privés et arrêter le capteur. Vérifier la session avant de repeupler les vues. Le bouton de reprise exige une authentification adaptée à l’appareil. Masquer les détails des notifications sur écran verrouillé.
- Dans `main.dart`, `reset()` attend actuellement `stopGps()` avant de vider les données. Effacer l’affichage et les routes privées avant toute attente réseau. Invalider les requêtes en cours par génération et vérifier cette génération après chaque lecture asynchrone, y compris dans les feuilles modales. À la déconnexion, vider aussi les intentions en mémoire dans `network.dart`.
- Sur le Web, le cookie HttpOnly dépend du serveur. Si la révocation échoue, afficher « Verrouillé sur cet appareil · déconnexion à terminer à la reconnexion ». Ne pas restaurer automatiquement le foyer après rechargement. Répercuter le verrouillage aux autres onglets du même navigateur. L’accès démo automatique de `boot()` doit rester isolé.
- Refuser le retour à l’ancien bilan via le bouton système, l’historique Web, le sélecteur d’applications ou une réponse tardive d’un autre compte. Tester les aperçus système séparément sur Android et iOS.

## Fluidité et panne réseau

| Événement | Comportement proposé | Vérification |
|---|---|---|
| Signal plus ancien que le dernier reçu | Conserver le rang et la sélection. Lier chaque fiche à son identifiant stable avec `ValueKey`. | Injecter les versions 8, 7, puis 9. La 7 n’apparaît jamais. |
| Flux coupé après une mesure âgée de 80 s | Montrer « Mise à jour interrompue ». Actualiser l’âge localement. Retirer l’offre au plus tard après les 10 s restantes. | Décaler l’horloge du téléphone de 5 min et vérifier que le délai ne s’allonge pas. Utiliser l’heure serveur et un chronomètre monotone. |
| Canal ouvert mais silencieux | Déclencher une nouvelle lecture après absence prolongée d’instantané, puis appliquer le repli HTTP toutes les 30 s. | Simuler un canal qui ne se ferme jamais. Le client ne doit pas afficher « En direct » indéfiniment. |
| Coupure juste après l’envoi | Afficher « Réponse en attente · vérifier mes séances ». Rapprocher la demande existante avant tout nouvel envoi. | Couper après validation serveur, relancer l’application et vérifier une demande et une alerte uniques. |
| Liste stable pendant 60 s | Séparer l’âge du signal, les fiches et la carte. Remplacer le chargement périodique de toutes les séances par une actualisation ciblée. | Dans Flutter DevTools, compter les reconstructions de la carte et mesurer les octets par minute. Aucun nouveau rendu du fond pour un changement d’âge seul. |

Le client actuel `feed.dart` filtre les versions et tente déjà un repli HTTP. Les points à contrôler sont la dépendance à l’horloge locale, l’âge affiché issu du dernier paquet, l’absence de détection du silence et les mises à jour déclenchées pendant la lecture. Dans `main.dart`, vérifier aussi les lectures de séances toutes les cinq secondes. Ne pas journaliser le contenu des messages ni les coordonnées pour mesurer les performances.

## Recette à organiser avant ouverture

1. Sur 360 × 800 px à 100 %, vérifier sur une recherche déjà renseignée que le prix complet et le bouton de la première offre sont atteignables sans défilement. À 200 %, privilégier le retour à la ligne, sans troncature ni perte de commande. Le test [responsive_test.dart](../../apps/flutter/test/responsive_test.dart) fait défiler l’écran et ne prouve donc pas la visibilité initiale.
2. Avec TalkBack, VoiceOver et clavier, faire lire « 5 000 francs CFA, trajet compris, 90 minutes » une seule fois. Donner un nom explicite au badge. Annoncer une disparition par `Semantics(liveRegion: true)` sans annoncer chaque seconde. Vérifier retour du focus, cibles de 48 px logiques, contraste de 4,5 pour 1 pour le texte courant et réduction des animations.
3. Sur un Android d’entrée de gamme en mode profil, comparer trois parcours de 60 s avant et après modification, avec puis sans carte. Mesurer le p95 des temps de construction et de rendu séparément, viser 16,7 ms par phase à 60 Hz. Refaire avec une liaison limitée à 400 kbit/s, 400 ms de latence et une coupure de 95 s. Mesurer délai de la première offre, trafic reçu et commandes dupliquées. Aucune mesure réalisée ici.
4. Faire essayer les deux variantes à cinq adultes responsables et cinq répétiteurs volontaires, avec des données fictives et sans enfant présent. Alterner l’ordre des variantes. Demander « Où aura lieu le cours ? Combien paierez-vous au total ? Quand l’adresse sera-t-elle visible ? Que pourra-t-on refaire demain ? ». Compter les erreurs et relire les formulations incomprises. Une confusion sur le lieu, le montant ou la confidentialité déclenche une correction et un nouvel essai. Cet échantillon permet de repérer des obstacles, sans estimer leur fréquence nationale.

Pour une autre ville ou un autre pays, reprendre les tâches avec des enseignants et des familles locales. Vérifier les noms des classes, les repères de quartier, la notation des montants et les langues souhaitées avant de traduire les écrans. Ne pas déduire ces préférences de la nationalité.
