# MONPROF IVOIRE · Revue fonctionnelle

Cette branche prolonge MINPROF à partir de `6563e8f`. Elle conserve Flutter, Django REST Framework, PostGIS et Neon. Le passage envisagé à Expo et Supabase exige une décision d’architecture et un plan de reprise des comptes, documents et données. Aucune migration de fournisseur, modification du domaine ou activation de paiement ne fait partie de cette branche.

## Lire les tableaux de suivi

- [715 exigences](exigences.csv) dont 137 rattachées aux travaux de cette branche. Les colonnes de tests indiquent les suites du module. Une référence à une suite ne garantit pas la couverture de chaque scénario du cahier.
- [165 écrans proposés](parcours.csv) dont 54 chemins ouvrent un parcours Flutter. Plusieurs chemins aboutissent au même tableau, à un menu ou à un sélecteur. Les détails se choisissent après authentification. Les autres chemins restent à rapprocher des écrans existants.
- [Contrat API](openapi.json) avec 32 opérations ajoutées. Certaines réponses sont encore décrites comme des objets génériques.

La mention « À examiner » indique qu’il faut comparer le comportement actuel aux critères du cahier. Aucune ligne ne vaut validation de production. Pour la recette, vérifier par ID le cas nominal, la saisie invalide, le refus d’accès, l’interruption réseau et les conflits éventuels.

## Parcours à vérifier

| Espace | Accès | Vérification |
|---|---|---|
| Parent | Accès rapides → Dossiers des enfants | Sélectionner un enfant. Enregistrer ses objectifs et vérifier que l’historique ne contient que les noms des champs modifiés. Tenter une lecture depuis un autre foyer doit échouer. |
| Parent | Recherche → Tri | Vérifier le niveau, les matières et la distance. Le tri initial privilégie les matières puis la proximité. Le classement pondéré reste optionnel. La fraîcheur GPS ne garantit aucun créneau. |
| Parent | Recherches récentes | Choisir à nouveau enfant et domicile, puis effacer l’historique. Le cache de session conserve 20 recherches au plus pendant 8 heures maximum. |
| Parent | Budget et dépenses | Vérifier le montant net, l’échéancier et le seuil d’alerte. Un remboursement réduit les dépenses du mois initial. L’alerte interne est facultative et limitée à une par mois. |
| Parent et répétiteur | Résultats scolaires | Vérifier les sources séparées, le calcul des moyennes, les absences et les compléments aux rapports. Voir le [format d’import](resultats-scolaires.md). |
| Répétiteur | Bibliothèque pédagogique | Créer un QCM privé, le rouvrir sans corrigé, demander les réponses, vérifier le refus d’une modification concurrente. |
| Répétiteur | Emploi et formation | Examiner une annonce publiée, ajouter un favori et soumettre une candidature. Le CV est textuel. L’attestation numérique est sans signature. L’inscription à un webinaire ne diffuse aucune vidéo. |
| Administration Web | Autres outils → Indicateurs | Comparer des périodes et vérifier les exports PDF et XLSX. Le chiffre d’affaires affiché correspond aux commissions vérifiées par Jèko. |
| Administration Web | Autres outils → Réservations | Filtrer le calendrier et les incidents. Consulter l’historique sans exposer l’adresse du domicile. Supervision en lecture seule. |
| Administration Web | Autres outils → Recrutement | Vérifier une annonce avant publication, consulter une candidature et contrôler la trace de lecture du CV dans le journal. |
| Administration Web | Autres outils → Contenus | Prévisualiser puis publier une version. Vérifier que les brouillons restent privés et que le retrait prend effet. Une rubrique vide nécessite du contenu éditorial validé. |
| Public | FAQ, Blog, Conditions, Confidentialité, Contact | Vérifier les publications, le consentement de contact, les limites d’envoi et le traitement administratif. La réponse est manuelle. La clôture efface le message et l’adresse de réponse. |

## Environnement de recette

1. Utiliser une base PostGIS isolée et Redis. Vérifier la cible avant toute migration. Les migrations additives `0023_school` à `0029_library` ne chargent aucun contenu de démonstration.
2. Depuis `apps/services/api`, lancer `python manage.py makemigrations --check --dry-run`, puis `python manage.py test core --noinput --parallel 2`. Les tests créent des données temporaires isolées. Sur une base de recette dédiée, vérifier le plan avec `python manage.py migrate --plan` avant application.
3. Depuis `apps/flutter`, lancer `flutter analyze` et `flutter test`. À la racine, lancer `node --test infra/vercel-test.mjs`. Vérifier les liens directs avec une session du bon rôle et du mauvais rôle. Les tests navigateur locaux simulent uniquement la réponse anonyme du serveur.
4. Valider manuellement sur de vrais appareils, mesurer la latence et vérifier la restauration. Faire examiner les durées de conservation, les transferts de données de mineurs et le traitement des demandes de droits. Valider les conditions financières, les intégrations externes et les textes légaux avant toute mise en service.

## Travaux encore ouverts

Le catalogue inclut notamment la délégation à un second responsable, les cours collectifs et remplacements, la facturation et les abonnements, les campagnes avec consentement, les fonctions IA, les médias et le SEO, le registre des écoles, les permissions administratives fines et la reprise hors connexion. Les liens directs ne constituent pas une navigation Web complète avec historique et pages individuelles. Les essais locaux ne valident ni les engagements de disponibilité, ni la conformité juridique, ni les paiements réels, ni les publications sur les boutiques mobiles.
