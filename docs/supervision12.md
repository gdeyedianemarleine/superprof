# V12 · Disponibilités, fiches et rapprochement

## Familles et répétiteurs

[Créer ou retirer une alerte](v12-alerte.png) · [Lire une fiche](v12-fiche.png)

Depuis **Explorer**, si une recherche ne retourne aucune offre, le parent choisit **Créer une alerte**, vérifie les critères et confirme. La cloche de disponibilité permet de désactiver les alertes. Le serveur reprend la recherche privée du compte. Une correspondance produit une seule notification dans MINPROF, sans nom ni position. Le parent relance la recherche pour consulter la disponibilité à cet instant. Aucun créneau n’est bloqué.

Le pilote limite chaque parent à cinq alertes. Une recherche immédiate expire après une heure. Une recherche planifiée s’arrête au début du cours ou après sept jours au plus tard. Le planificateur demande une vérification toutes les 30 secondes, par lots de 100 alertes au maximum. La fréquence réelle dépend de la charge et de la disponibilité du worker. Le retrait d’un domicile supprime les alertes associées.

Dans **Séances → Fiches pédagogiques**, le répétiteur peut rédiger ou importer un fichier texte UTF-8, le relire, le partager puis le retirer. Le pilote accepte cinq fiches de 32 Kio par séance, à partir de la confirmation, y compris après la fin du cours. Les titres et contenus sont chiffrés en base. Le serveur filtre les caractères de contrôle, certains formats déguisés, le balisage et les coordonnées reconnaissables. Les formats binaires restent exclus. Le filtre n’est pas un antivirus et ne détecte pas toutes les coordonnées déguisées.

Chaque consultation ou téléchargement demande une nouvelle autorisation valable 60 secondes et utilisable une seule fois par la même session. Le serveur vérifie à nouveau le rôle, la séance et le blocage. Le retrait ne supprime pas les copies déjà enregistrées sur un appareil.

## Finances

Dans **Bilan**, les montants en litige sont séparés des paiements directs, des confirmations Jèko et des montants en attente ou à rapprocher. La classification vient de la même règle que celle de l’administration. Le brut inclut le trajet. Aucune commission contractuelle ni preuve de reversement n’étant disponible, les commissions et le net versé restent explicitement indéterminés.

[Administration → Finances → Rapprocher un relevé](v12-releve.png)

Choisir une période de 31 jours au maximum. Préparer un CSV UTF-8 contenant uniquement les encaissements réussis de cette période, selon la date de confirmation serveur à Abidjan. Le fichier normalisé accepte 2 000 lignes hors en-tête et 256 000 octets au maximum. Utiliser une référence MINPROF au format UUID de la demande ou la référence MP- du justificatif, un montant entier en francs CFA et XOF. Aucune colonne d’identité ou de téléphone. Voici un fichier fictif pour contrôler les anomalies dans la démo.

```csv
reference,amount,currency
,5000,XOF
MP-11111111111111111111111111111111,4500,XOF
```

**Analyser le relevé** identifie les références manquantes, les doublons, les absences dans le relevé ou dans MINPROF et les écarts de montant. Les doublons ne contribuent pas aux correspondances. **Exporter les écarts** enregistre les anomalies sur l’appareil. Le serveur ne conserve pas le CSV et ne modifie aucun paiement. Le format est celui de l’import MINPROF. La compatibilité directe avec l’export brut d’un magasin Jèko reste à vérifier. Aucun remboursement ou transfert automatique.

## Installation et recette

Sauvegarder la base du pilote puis lancer `python manage.py migrate` dans `apps/services/api`. Les migrations `0018_materials` et `0019_waitlist` créent des tables vides. Relancer ASGI et Celery avec un seul planificateur, puis servir la nouvelle compilation Flutter. Vérifier le passage de `core.tasks.check_availability` dans les journaux et la commande `python manage.py check_services` après le premier nettoyage.

Pour reproduire le test Chromium, utiliser un environnement Python actif, une compilation Web à jour et une base PostgreSQL/PostGIS vide nommée `minprof_ui12`. Utiliser un cache de test et laisser le simulateur de présence arrêté pour obtenir une recherche vide.

```sh
cd apps/services/api
export DB_NAME=minprof_ui12 MINPROF_ENV=test
python manage.py migrate
python manage.py shell < ../../tests/dashboard_data.py
uvicorn core.asgi:application --host 127.0.0.1 --port 3212 --no-access-log
```

Dans un autre terminal depuis la racine, lancer `python tests/pilot12_web.py`. Le script partage une fiche fictive par API, crée puis désactive une alerte sur mobile à 390 px, lit et télécharge la fiche, importe le CSV dans l’administration à 1 360 px et contrôle l’export des deux écarts. Les tests Django vérifient séparément le traitement simultané d’une alerte par deux workers et l’absence de réservation.

242 tests Django et 123 tests Flutter réussis. Analyse Flutter, compilation Web et scénario Chromium réussis. Le schéma OpenAPI comprend 77 chemins. Aucun SMS, appel marchand, paiement réel ou déploiement public dans cette recette. Les essais physiques mobiles restent à effectuer.
