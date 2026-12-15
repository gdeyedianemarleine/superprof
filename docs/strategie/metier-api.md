# Du besoin du parent à un exercice vérifiable

**Décision proposée** — Tester une question à la réservation, « Que souhaitez-vous que l’élève sache faire après ce cours ? », puis rendre au parent un exemple de ce qui a été réalisé, le niveau d’aide apporté et un exercice de reprise. Mesurer ce que la famille a pu vérifier. Une séance isolée ne permet pas d’attribuer une progression scolaire durable.

## Parcours pilote

À Cocody, le parent choisit « Physique-chimie · 3e · 90 min », puis « Calculer une résistance à partir de la tension et de l’intensité ». Exemple pédagogique à valider avec les enseignants locaux. Une option « À préciser avec le répétiteur » évite de demander au parent de connaître le programme. Le répétiteur voit le thème, l’horaire, le quartier et la rémunération avant de répondre. L’objectif reste privé entre les adultes concernés.

Le devis indique **4 500 F de cours + 500 F de déplacement = 5 000 F CFA**. Pour un plafond de 4 900 F, proposer au parent de rechercher **60 min à 3 500 F**, si cette même offre l’autorise encore. Faire valider une nouvelle durée, relancer la recherche et présenter un nouveau devis. Ne réserver automatiquement aucune solution de repli.

Le bilan indique par exemple « Avec un rappel de la formule, l’élève a trouvé 20 Ω pour 6 V et 0,3 A. Demain, refaire seul avec 9 V et 0,3 A. Réponse pour l’adulte accompagnant, 30 Ω. » La famille peut confirmer la tenue du cours même si l’exercice reste difficile. Aucun niveau scolaire ne conditionne le règlement.

## Revue du code et décisions de mise en service

Référence locale `17f5c56`. Les fichiers ci-dessous sont relatifs à [apps/services/api/core](../../apps/services/api/core/). Les deux contrôles Python décrits plus bas ont été exécutés. Les autres constats sont issus de la lecture du code. Les critères de recette proposés restent à automatiser.

| Priorité et constat | Changement attendu | Critère d’acceptation |
|---|---|---|
| Avant pilote · Les heures sont interprétées dans le décalage reçu par `common.py:25–28` et `geo.py:42–60`. | Normaliser les instants en UTC puis évaluer le calendrier dans le fuseau du lieu de cours, initialement Africa/Abidjan. | Deux représentations du même instant renvoient les mêmes offres au devis, à l’envoi et à l’acceptation, y compris au changement de jour. |
| Avant pilote · L’acceptation vérifie le délai avant de prendre les verrous. L’offre peut évoluer entre la relecture et la confirmation. Voir `lessons.py:109–130`, `geo.py:170–176`. | Après verrouillage dans un ordre commun à toutes les écritures, relire le délai, l’état de l’offre, son prix et les disponibilités. Exiger un booléen strict pour l’accord sur l’arrivée. | Une acceptation bloquée jusqu’après l’échéance renvoie 410. Une révision tarifaire déjà validée impose un nouveau devis, sans modifier les séances confirmées. |
| Avant pilote · Les demandes expirées libèrent l’agenda enfant au passage de Celery. Voir `lessons.py:15–46`, `tasks.py:cleanup`, `models.py:148–161`. | Libérer sous verrou les demandes échues du même enfant avant insertion. Réutiliser la même opération d’expiration que Celery. | Worker arrêté, une demande valide peut être créée immédiatement après l’échéance de la précédente. Après reprise, une seule notification d’expiration. |
| Avant pilote · Le départ, l’arrivée et le démarrage contrôlent surtout l’état et le code, sans fenêtre liée à la date du cours. Voir `lessons.py:165–192`. | Faire valider une fenêtre de démarrage. Traiter l’anticipation ou le dépassement par accord explicite et nouvelle vérification de l’agenda. | Une réservation pour samedi ne peut pas être démarrée le lundi précédent. La perte du GPS après confirmation n’invalide pas la séance. |
| Avant pilote · Une contestation crée un Ticket, mais ne modifie pas la clôture, les rappels ou les déclarations de paiement. Voir `lessons.py:193–237`, `tasks.py:cleanup`. | Conserver les déclarations contradictoires comme faits. Afficher « Contesté », empêcher une clôture sans décision, rattacher le rappel à 48 h au dossier déjà ouvert. | Bilan contesté à H+2, tâche à H+48 exécutée deux fois, un dossier actif, aucune quittance, aucun débit. |
| Avant pilote · Le surnom et l’identifiant permanent de l’enfant figurent dans chaque résumé, y compris avant acceptation. Voir `lessons.py:50–82`. | Adapter les réponses au rôle et à l’état. Avant acceptation, utiliser uniquement classe, thème, durée, quartier, prix et identifiant de demande côté répétiteur. | Contrôler les réponses parent, enseignant, assistance et autre foyer. Une ancienne demande refusée ne permet pas de rapprocher deux dossiers d’enfant. |
| Avant extension · L’objectif du foyer existe dans `models.py:57–61`, mais la recherche filtre par matière et classe et le bilan contient cinq textes libres. Voir `urls.py:335–384`, `lessons.py:193–199`. | Figer un objectif propre à chaque séance. Ajouter une observation contextualisée et distinguer une compétence non observée d’une difficulté. | Deux enfants de même classe peuvent travailler des thèmes différents. Changer l’objectif du foyer n’altère aucun bilan existant. |
| Avant extension · Le contrat actuel documente essentiellement les chemins et les statuts. Voir `urls.py:499–528`. | Décrire entrées, sorties par rôle, clés d’idempotence, codes d’erreur et exemples dans OpenAPI. Tester les mêmes exemples en Dart et Python. | Le contrôle d’intégration échoue si le montant devient une chaîne, si une propriété privée apparaît ou si une action perd son champ de version. |

**Contrôles isolés exécutés** — Appel direct de `geo.cost` avec 3 000 F/h, 90 min, déplacement 500 F et version 1. Résultat obtenu de 5 000 F. Avec une plage quotidienne [09 h, 11 h[ et 90 min, `geo.available` accepte `2027-01-11T09:00:00Z` et refuse `2027-01-11T10:00:00+01:00`, qui désigne pourtant le même instant. Ces deux contrôles sans base ne valent pas un test HTTP de bout en bout.

## Contrat proposé pour le premier essai

Extension additive de `/api/v1`, à développer sous option locale. Les exemples utilisent des identifiants illustratifs. Le code de compétence est un identifiant interne expérimental. Les anciennes réservations gardent leur format et aucun score ne leur est attribué.

1. **Catalogue.** Un référentiel versionné par pays, programme, matière et classe fournit les objectifs courts. Chaque libellé exige une validation pédagogique locale. Permettre « À préciser » et signaler quand l’adéquation du professeur au thème reste à confirmer. Ne pas annoncer de qualification supplémentaire sur la seule base de la matière.
2. **Recherche.** Conserver `POST /searches` pour le lieu et les filtres actuels. Aucun texte scolaire personnel dans les résultats, le canal de recherche ou les URL. L’objectif ne change pas le rang par proximité.
3. **Devis.** Ajouter les champs facultatifs suivants à `POST /quotes`. Pour un client participant à l’essai, l’enfant et son objectif sont liés au devis privé. Le serveur vérifie propriétaire, classe, matière et version du catalogue. Sans choix de thème, transmettre explicitement `skill_id: null`.

```json
{
  "search": "uuid-recherche",
  "offer": "uuid-offre",
  "child": "uuid-enfant",
  "goal": {"catalog_version": 1, "skill_id": "CI-3E-PC-R01"}
}
```

**Réponse illustrée** — Le serveur calcule le prix entier selon la règle actuelle de `geo.py:27–39`, arrondi du cours au franc le plus proche avant ajout des frais. L’expiration proposée est le minimum entre création + 5 min et début. L’interface confirme aussi les conditions d’annulation et l’heure d’arrivée.

```json
{
  "id": "uuid-devis",
  "start": "2027-01-11T09:00:00Z",
  "expires": "2027-01-11T08:20:00Z",
  "goal": {"catalog_version": 1, "skill_id": "CI-3E-PC-R01", "label": "Calculer une résistance"},
  "price": {
    "currency": "XOF", "duration": 90, "hourly": 3000,
    "course": 4500, "travel": 500, "fee": 0, "discount": 0,
    "total": 5000, "rule": 1, "offer_version": 1
  }
}
```

4. **Réservation.** Garder `POST /bookings` avec les références du devis et de l’enfant. Le serveur refuse un enfant différent de celui du devis, même à classe identique. Écrire objectif et libellé figés avec la réservation. Préserver les exclusions d’agenda et le mécanisme Receipt. Même clé et même corps doivent restituer le résultat initial après coupure. Un changement de prix ou de créneau renvoie 409 avec motif distinct. Un devis expiré renvoie 410.
5. **Bilan.** Étendre l’action existante `POST /bookings/{id}/actions` pour l’enseignant affecté en cours de séance. Conserver les cinq champs actuels pour les anciens clients. Pour les nouveaux, convertir la durée entière en minutes côté serveur et dériver le champ historique. Accepter `non_observe`, `avec_aide`, `autonome` ou `a_retravailler` pour l’exercice proposé. Si le thème est précisé en séance, garder l’objectif initial et indiquer le thème effectivement travaillé séparément.

```json
{
  "action": "report",
  "version": 5,
  "acquis": "Le résultat de 20 Ω a été obtenu avec un rappel de la formule.",
  "difficultés": "Choix de la formule.",
  "devoirs": "Refaire avec 9 V et 0,3 A.",
  "suite": "Vérifier la réponse de 30 Ω avec un adulte.",
  "duration_minutes": 90,
  "observation": {"skill_id": "CI-3E-PC-R01", "level": "avec_aide"}
}
```

Le bilan reste accessible uniquement aux adultes de la séance. Aucun contenu pédagogique dans les avis publics, les notifications ou les événements techniques. Vérifier les droits et les durées de conservation avant tout traitement de données réelles de mineurs.

## Suivi du test et passage à une autre zone

- **Indicateur principal du cahier** — Parmi les recherches uniques ayant retourné au moins une proposition, mesurer la proportion ayant conduit à une séance terminée sous sept jours. Relier par `Quote.origin`. Le nettoyage des recherches après inactivité efface actuellement le dénominateur. Prévoir un événement dédupliqué de première proposition dans la même transaction, sans point GPS ni identifiant d’enfant, avec durée de conservation limitée. Exclure les comptes de test et les cohortes trop récentes.
- **Utilité pédagogique** — Sur toutes les séances terminées de l’essai, compter les adultes qui déclarent sous sept jours avoir pu refaire l’exercice avec l’enfant. Présenter séparément absence de réponse, tentative et nombre total. Ne pas assimiler déclaration et acquisition de la compétence.
- **Garde-fous** — Suivre annulations, absence de réponse, contestations, prix annoncé comparé au prix final et temps de rédaction du bilan. Suspendre le test en cas de fuite ou d’écart de montant non expliqué. Chaque nouveau programme scolaire exige un catalogue local, des règles de confidentialité validées et un essai avec les utilisateurs de la zone.
