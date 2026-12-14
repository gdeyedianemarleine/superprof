# Supervision des indicateurs éducatifs de Côte d’Ivoire

## Source et observations

Le 14 décembre 2026, les trois archives CSV de l’API publique de la Banque mondiale ont été téléchargées et relues avec le même parseur que la commande de production. Leur en-tête indique une mise à jour des Indicateurs du développement dans le monde le 11 novembre 2026. Les dernières observations ivoiriennes disponibles dans ces fichiers datent de **2024**.

| Indicateur | Valeur 2024 | Extraction officielle |
|---|---:|---|
| Achèvement du primaire | 80,24 % | [SE.PRM.CMPT.ZS](https://api.worldbank.org/v2/en/indicator/SE.PRM.CMPT.ZS?downloadformat=csv) |
| Achèvement du premier cycle secondaire | 70,84 % | [SE.SEC.CMPT.LO.ZS](https://api.worldbank.org/v2/en/indicator/SE.SEC.CMPT.LO.ZS?downloadformat=csv) |
| Taux brut de scolarisation au secondaire | 65,31 % | [SE.SEC.ENRR](https://api.worldbank.org/v2/en/indicator/SE.SEC.ENRR?downloadformat=csv) |

L’Institut de statistique de l’UNESCO fournit les séries diffusées par la Banque mondiale. Les deux historiques d’achèvement déjà embarqués coïncident avec les nouveaux téléchargements. L’extrait ajoute dix observations de scolarisation secondaire, de 2015 à 2024. Les calculs conservent la précision de l’archive. L’interface arrondit à une décimale. Les [conditions et définitions](donnees-education.md) expliquent les dénominateurs et les lacunes.

## Contrôles effectués

- Les huit tests Django ciblés couvrent les droits de consultation, l’absence de données de famille dans les agrégats, le rejet d’un mauvais pays ou d’un taux non fini, les années manquantes, la continuité hors ligne et l’échec du dernier téléchargement. Une actualisation incomplète ne remplace pas les données existantes.
- Le cache utilise une nouvelle clé afin qu’une copie des deux anciennes séries ne masque pas le nouvel indicateur. Une consultation de la rubrique Administration → Éducation ne déclenche aucun appel externe.
- Les cinq tests Flutter incluent deux affichages du véritable extrait local à 360 et 1 200 pixels. Ils sélectionnent la troisième série et vérifient la valeur de 65,3 %, la définition et l’adresse de la source.

Depuis `services/api` avec PostgreSQL et Redis de test disponibles, puis depuis `apps/flutter` avec le SDK du projet, exécuter les commandes suivantes.

```sh
DB_NAME=minprof_sup8 MINPROF_ENV=test python manage.py test core.test_education_data core.test_supervision4.Supervision4.test_education_aggregates_only core.test_supervision4.Supervision4.test_education_is_admin_only
cd ../../apps/flutter
flutter test --no-pub test/education_test.dart
```

## Limites d’interprétation

L’indicateur de scolarisation compte les inscriptions de tous âges dans le secondaire. Les taux d’achèvement portent sur l’entrée en dernière classe de chaque cycle. Leur différence ne mesure pas les abandons. La statistique nationale peut contextualiser le besoin d’accompagnement au secondaire. Pour dimensionner une offre dans une commune, il faut des observations locales distinctes. Aucune série n’intervient dans le classement des enseignants ou la tarification des familles.
