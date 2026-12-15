# Tableaux de bord et accès aux coordonnées

La recette utilise des comptes et des séances fictifs sur une base de test dédiée. Les tableaux de bord chargent les données de l’API. Les montants des captures ne correspondent à aucun encaissement réel.

## Famille et répétiteur

Le parent recherche des répétiteurs proches du domicile choisi. Une distance approximative et un profil abrégé suffisent pour comparer les offres. Le bilan regroupe les séances, le suivi pédagogique, les actions prioritaires et les montants par état de paiement. Le mois est celui du début de la séance à Abidjan. La famille peut aussi filtrer par enfant. La rémunération brute inclut les trajets.

[Écran famille sur mobile](v9-parent.png) · [Écran enseignant sur ordinateur](v9-teacher.png)

| Moment | Parent ayant réservé | Répétiteur de la séance |
|---|---|---|
| Recherche, demande ou contre-proposition | Profil abrégé, aucun numéro | Zone et niveau pour la demande, aucun téléphone du parent |
| Horaire accepté par les deux parties | Lecture volontaire du nom déclaré et du téléphone du répétiteur | Prénom ou pseudonyme de l’élève et objectif pédagogique |
| À partir de 60 minutes avant le cours | Même droit sur une séance active | Point de rendez-vous et consignes sur une séance active |
| Annulation, blocage, clôture ou fin prévue | Plus de nouvelle lecture des coordonnées | Plus de nouvelle lecture de l’adresse |

L’API contrôle la session, le rôle, les participants, l’état des comptes et la validation du répétiteur. La consultation est journalisée. La réponse de contact porte la directive HTTP `no-store`. Le dialogue se ferme au passage en arrière-plan, après une minute au maximum ou à l’heure de fin prévue si elle est plus proche. La révocation bloque les lectures suivantes. Elle ne peut pas effacer une information déjà vue ou copiée.

Les filtres rejettent les coordonnées reconnaissables dans les textes publics et les messages, et masquent les anciens champs concernés. Des coordonnées déguisées, réparties entre plusieurs messages ou des adresses en texte libre peuvent échapper aux filtres. Conserver le signalement et la modération humaine.

Le cours reste à domicile. Avant le début d’une séance confirmée, le parent peut faire une demande exceptionnelle en ligne. Le répétiteur peut donner un accord de principe ou refuser. Le parent peut retirer sa demande en attente ou après accord de principe. Aucune visioconférence, modification du prix ou conversion automatique de la séance.

## Administration

[Vue globale](v9-admin.png) · [Règlements](v9-finance.png) · [Gestion des accès](v9-accounts.png)

- **Synthèse** couvre les demandes, annulations, expirations et séances terminées sur la période. Les comptes actifs et dossiers en cours indiquent la situation actuelle.
- **Finances** compte chaque séance terminée une seule fois à la date de fin retenue par le serveur. La période initiale couvre 30 jours, avec un maximum de 366 jours. Le détail utilise des références pseudonymes. Les filtres de statut conservent les totaux de la période. Les paiements directs déclarés, les réceptions confirmées, les paiements Jèko vérifiés ou en cours, les litiges, les soldes à régler et les cas à rapprocher sont séparés. Aucun calcul de commission, reversement, remboursement ou virement.
- **Utilisateurs** recherche une référence et filtre par rôle ou état. Les changements exigent une confirmation, une version à jour et un motif de 10 à 300 caractères. Le motif est chiffré et exclu du journal visible. Suspendre, réactiver ou changer un rôle révoque les sessions. La réactivation ne recrée pas les réservations annulées.
- Seuls les comptes internes dédiés peuvent recevoir ou perdre les rôles assistance et vérification. Le dernier rôle est protégé. Les administrateurs sont exclus de la gestion courante. Voir [la création des comptes internes](reprise.md). Le personnel d’assistance et de vérification traite ses propres dossiers. La tâche périodique reprend les dossiers sans agent éligible dès qu’une affectation est possible.
- **Catalogue**, **Journal** et **Éducation** restent accessibles séparément. Le catalogue est commun à la base. Les comptes, dossiers et finances de démonstration sont séparés des comptes personnels. Garder la démonstration sur une infrastructure distincte de la production.

## Validation

Les 186 tests Django et 89 tests Flutter ont réussi. L’analyse Flutter et la compilation Web ont réussi. Les suites ciblées couvrent le refus avant accord, le changement d’horaire, les tiers, le blocage, la suspension, l’expiration, les droits internes, les totaux financiers et le traitement des textes. Voir aussi [la recette générale](recette.md) et [la compilation GitHub Actions](https://github.com/gdeyedianemarleine/superprof/actions/runs/49399139510).

Pour répéter le scénario Chromium, préparer une base PostgreSQL/PostGIS vide nommée uniquement `minprof_ui9` et un cache de test, avec Flutter Web déjà compilé et l’environnement Python actif. Depuis la racine du dépôt, exécuter dans un terminal dédié au test les commandes suivantes.

```sh
cd apps/services/api
export DB_NAME=minprof_ui9 MINPROF_ENV=test
python manage.py migrate
python manage.py shell < ../../tests/dashboard_data.py
uvicorn core.asgi:application --host 127.0.0.1 --port 3199 --no-access-log
```

Dans un autre terminal à la racine, lancer `python tests/dashboards_web.py`. Le script ouvre trois sessions distinctes à 390, 1 350 et 1 360 px. Il contrôle aussi la lecture explicite des coordonnées et la fermeture du dialogue. Sur cinq demandes, les trois séances terminées représentent 15 750 F CFA, dont 5 000 F à régler, 5 750 F déclarés par la famille et 5 000 F confirmés par le répétiteur. Pour le catalogue, le journal et les sources éducatives, `python tests/admin_web.py` utilise le pilote local sur le port 3000.

Ces contrôles ne constituent ni une homologation de production ni une validation juridique. Aucun SMS, e-mail externe, paiement réel ou essai sur téléphone physique pendant cette recette.
