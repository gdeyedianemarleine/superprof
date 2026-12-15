# Résultats scolaires

Les parents ouvrent `/parent/resultats` et choisissent un enfant. Les répétiteurs ouvrent `/repetiteur/eleves` après leur première séance terminée. Les périodes sont la semaine en cours à partir du lundi, le mois en cours et les années civiles depuis 2000. La liste de chaque matière affiche les dix notes les plus récentes puis permet d’afficher la suite par groupes de dix. Les moyennes portent sur toute la période.

Le parent peut saisir une note ou une absence et importer un fichier CSV scolaire. Ces données restent privées pour le parent. Les évaluations de séance sont saisies dans le parcours de séance existant. Une évaluation du répétiteur a un coefficient de 1. L’écran distingue les trois sources et ne certifie pas l’origine du fichier scolaire.

## Format du fichier

Enregistrer un CSV UTF-8 de 16 000 octets au maximum avec une ligne d’en-tête suivie de 1 à 50 lignes de résultats.

```csv
date;matiere;type;note;bareme;coefficient;appreciation
```

- `date` suit le format AAAA-MM-JJ et ne peut pas être future.
- `matiere` reprend exactement le libellé actif du catalogue de l’application.
- `type` accepte Devoir, Interrogation ou Examen.
- `note` va de zéro au barème inclus. Indiquer ABS si l’enfant était absent.
- `bareme` est un entier de 1 à 1 000.
- `coefficient` va de 0,01 à 100. La note et le coefficient acceptent deux décimales, avec point ou virgule.
- `appreciation` est facultative et limitée à 400 caractères. Garder la dernière colonne même vide.

Une ligne invalide annule l’import. Les lignes identiques déjà importées pour cet enfant sont ignorées. Après import, l’écran sélectionne l’année la plus récente du fichier.

## Calcul et confidentialité

Chaque note est ramenée sur 20 avant pondération. Une absence est exclue du numérateur et du dénominateur. La moyenne est arrondie au centième après division. La progression mesure la différence entre dernière et première notes de la période. Un avertissement visuel signale une baisse entre les deux dernières notes. Les comparaisons de matières s’effectuent uniquement au sein d’une même source.

Le répétiteur peut compléter un rapport validé de ses propres séances. L’original et chaque complément daté restent visibles et ordonnés. Un blocage coupe les accès croisés. Les déclarations, imports et compléments sont chiffrés en base. Les accès sont journalisés.

Les routes API `GET` et `POST` sont `/api/v1/school/learners/{id_enfant}` et `/api/v1/school/lessons/{id_seance}`. Les filtres GET sont `?period=week`, `?period=month` ou `?year=AAAA`. Appliquer la migration Django `0023_school` avant d’utiliser le module.

## Bilan PDF familial

Depuis Résultats scolaires, sélectionner l’enfant et la période puis choisir **Bilan PDF**. Confirmer le téléchargement uniquement sur un appareil privé. La copie locale reste accessible après la fermeture de session.

Le serveur vérifie la famille et consigne chaque export. Le fichier regroupe les notes et les moyennes par matière et par source. Il exclut les noms, identifiants, coordonnées et commentaires libres. Les absences sont indiquées séparément. Ce relevé familial ne vaut pas bulletin officiel. L’export accepte jusqu’à 2 000 résultats par période. Une période vide ne permet aucun téléchargement.
