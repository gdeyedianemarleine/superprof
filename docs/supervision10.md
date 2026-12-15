# V10 · Familles, confidentialité et pilotage

## Recherche à domicile

[Comparer à 390 px](v10-compare.png) · [Consulter ses favoris](v10-favorites.png)

La comparaison porte sur deux ou trois répétiteurs distincts dans une seule recherche. Le domicile et la durée sont communs. Les cartes séparent cours et déplacement. Une offre retirée par le flux disparaît de la sélection. La comparaison ne bloque aucun créneau. Le contrôle de disponibilité et le devis restent nécessaires.

Le serveur vérifie la session du parent, la recherche, sa validité et la visibilité de l’offre avant l’ajout. Les favoris sont privés et limités à 50 pour le pilote. Un profil favori ne comporte aucune position, information de présence ou coordonnée de contact. En cas de blocage ou de retrait, la référence reste supprimable sans communiquer le motif. Les conditions de consultation du téléphone restent celles de la [V9](supervision9.md).

## Copie personnelle

Après traitement d’une demande d’export par l’assistance, un second code à usage unique ouvre la copie. Il est lié à la session, au numéro et au dossier traité. Le serveur génère la réponse à la demande, sans lien public ni fichier persistant, avec interdiction de mise en cache.

Le fichier JSON contient les informations du titulaire, consentements, enfants, libellés de lieux, offres, calendrier, résumé des séances, liste des justificatifs et historique des demandes. Sont exclus les coordonnées des autres adultes, positions précises, documents binaires, messages, bilans et secrets d’authentification. La copie ne remplace pas un traitement complémentaire par l’assistance. La fermeture de compte reste une demande examinée manuellement.

Le code du pilote est simulé. Le canal SMS réel doit être configuré avant tout usage avec des données personnelles. Le fichier téléchargé et le presse-papiers mobile restent sous la responsabilité du titulaire.

## Pilotage

[Couverture des recherches sur données fictives](v10-coverage.png)

Seul le premier résultat d’une recherche est compté. Une recherche avec résultat a trouvé au moins une offre. Cet indicateur ne mesure ni les réservations ni les cours réalisés. La période initiale couvre 30 jours à Abidjan, avec 366 jours au maximum. Angré est regroupé avec Cocody, seule commune couverte à ce stade.

Le seuil retenu pour le pilote est de cinq comptes parents distincts par date, commune et matière. Les compteurs concernent les recherches, y compris les recherches répétées. Les groupes trop petits sont exclus de la liste et des totaux. Les empreintes temporaires propres au groupe sont effacées dès le seuil atteint. Les petits groupes sont supprimés au prochain nettoyage après changement de jour. Le tableau ne présente aucun point GPS, élève, compte ou adresse. Les mesures commencent à la migration. Les deux familles de la démonstration ne suffisent pas à produire une série publiable.

### Alertes et limites

La synthèse administrative affiche les incidents au chargement ou à l’actualisation. La commande `python manage.py check_services` renvoie un code de sortie non nul en cas d’alerte. Exécuter cette sonde depuis un superviseur indépendant pour prévenir un opérateur. Aucun destinataire externe n’est configuré.

| Signal | Vérification |
|---|---|
| worker | Aucune confirmation de nettoyage depuis deux minutes, y compris au démarrage avant le premier passage. Vérifier Redis, Celery et le planificateur. |
| bookings, reminders, expiry | Demandes, rappels, recherches ou présences en retard de plus de deux minutes. |
| stream | Erreur serveur inattendue dans le flux de recherche au cours des cinq dernières minutes. Les déconnexions normales ne déclenchent pas cette alerte. |
| cache | Lecture des signaux impossible. Contrôler le cache et sa connectivité. |

Une panne réseau côté client peut ne produire aucune erreur serveur. Une panne totale de l’API empêche l’affichage des alertes dans le tableau de bord.

## Recette

205 tests Django et 97 tests Flutter réussis. Analyse Flutter et compilation Web réussies. Les quatre tests transversaux de `test_supervision10.py` vérifient le cloisonnement et le refus de signaler comme réussie une transaction annulée. Le contrat OpenAPI comporte 66 chemins. [Compilation GitHub Actions](https://github.com/gdeyedianemarleine/superprof/actions/runs/49401573687).

La recette Chromium a validé comparaison, ajout et retrait d’un favori, téléchargement et lecture d’un vrai fichier JSON de démonstration à 390 px, puis affichage de la couverture à 1 360 px. Les données des captures sont fictives. Le script initialise des compteurs de test et une demande déjà traitée. Les tests Django couvrent séparément le seuil, les autorisations et la vérification du code.

Pour reproduire sur une base PostgreSQL/PostGIS vide dédiée et un cache de test, compiler le Web et activer l’environnement Python. Depuis la racine du dépôt, lancer le serveur dans un premier terminal.

```sh
cd apps/services/api
export DB_NAME=minprof_ui10 MINPROF_ENV=test
python manage.py migrate
python manage.py shell < ../../tests/pilot10_data.py
uvicorn core.asgi:application --host 127.0.0.1 --port 3210 --no-access-log
```

Depuis la racine dans un second terminal, simuler les disponibilités juste avant la recette. Elles expirent après 90 secondes.

```sh
DB_NAME=minprof_ui10 MINPROF_ENV=test python apps/services/api/manage.py shell -c 'from core.management.commands.simulate import tick; tick(True)'
python tests/pilot10_web.py
```

Aucun envoi externe, mouvement financier, test sur téléphone physique ou déploiement de production dans cette recette. Les réservations hebdomadaires, reports négociés et autres extensions non validées figurent dans le [registre de recette](recette.md).
