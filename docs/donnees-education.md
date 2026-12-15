# Données sur l’éducation en Côte d’Ivoire

Les dernières valeurs disponibles dans les trois séries extraites concernent **2024**. L’année de récupération du fichier ne doit pas être affichée comme année d’observation.

| Indicateur national, tous sexes | Valeur arrondie | Extraction officielle |
|---|---:|---|
| [Taux d’achèvement du primaire](https://data.worldbank.org/indicator/SE.PRM.CMPT.ZS?locations=CI) | 80,24 % | [API CSV compressée SE.PRM.CMPT.ZS](https://api.worldbank.org/v2/en/indicator/SE.PRM.CMPT.ZS?downloadformat=csv) |
| [Taux d’achèvement du premier cycle secondaire](https://data.worldbank.org/indicator/SE.SEC.CMPT.LO.ZS?locations=CI) | 70,84 % | [API CSV compressée SE.SEC.CMPT.LO.ZS](https://api.worldbank.org/v2/en/indicator/SE.SEC.CMPT.LO.ZS?downloadformat=csv) |
| [Taux brut de scolarisation au secondaire](https://data.worldbank.org/indicator/SE.SEC.ENRR?locations=CI) | 65,31 % | [API CSV compressée SE.SEC.ENRR](https://api.worldbank.org/v2/en/indicator/SE.SEC.ENRR?downloadformat=csv) |

**Attribution.** Institut de statistique de l’UNESCO (ISU), [portail des données](https://databrowser.uis.unesco.org/resources), via la Banque mondiale, World Development Indicators. Les métadonnées des archives indiquent une publication ISU en février 2026 et une consultation par la Banque mondiale le 19 mars 2026. Mise à jour du jeu WDI le 11 novembre 2026. Extraction MINPROF le 14 décembre 2026. Les fiches d’indicateur mentionnent la [licence CC BY 4.0](https://creativecommons.org/licenses/by/4.0/). MINPROF a sélectionné les lignes CIV, traduit les libellés, retenu les dix dernières observations renseignées et converti le CSV en JSON. Les sources n’accordent aucune caution commerciale.

## Interprétation

Le taux brut de scolarisation au secondaire rapporte les inscriptions dans ce cycle, tous âges confondus, à l’effectif de la population ayant l’âge officiel de le fréquenter. Les redoublements et les décalages d’âge peuvent porter ce ratio au-delà de 100 %. Soustraire ce taux de 100 % ne donne donc pas la proportion d’adolescents déscolarisés.

Les deux taux d’achèvement expriment le nombre de nouveaux entrants dans la dernière classe du cycle, tous âges confondus, rapporté à la population ayant l’âge théorique d’entrée dans cette classe. Ils peuvent dépasser 100 %. Les abandons pendant cette dernière année échappent à la mesure. Ces données ne permettent de déduire ni le taux de réussite au CEPE ou au BEPC, ni la demande de cours à Cocody, ni l’efficacité d’un répétiteur.

En 2021, la valeur du premier cycle secondaire est absente. Le JSON conserve l’année de chaque observation et ne remplace aucune lacune par zéro. Une variation annuelle isolée appelle une vérification auprès de l’ISU avant d’en attribuer les causes.

## Actualisation et continuité

Depuis la racine de la pile locale reconstruite, exécuter explicitement la commande suivante avec accès sortant HTTPS et Redis disponible.

```sh
docker compose exec api python manage.py refresh_education
docker compose exec -e MINPROF_ENV=test api python manage.py test core.test_education_data
```

La commande contacte les trois URL d’API fixes, valide la taille des archives, la structure WDI, le pays, les codes, les dates et les taux. Une série absente ou plus ancienne que celle disponible empêche le remplacement de l’ensemble. Les trois séries sont écrites ensemble en cache pour 30 jours. L’activer mensuellement sous contrôle opérateur et vérifier les dates avant de mettre à jour le fichier de secours versionné.

Le module [education_data.py](../apps/services/api/core/education_data.py) lit le cache ou, en son absence, à son expiration ou en cas d’indisponibilité de Redis, le [fichier de secours](../apps/services/api/core/education_civ.json). La consultation ne déclenche aucun téléchargement. Le champ `cached` indique une lecture du cache lorsqu’il vaut vrai. Le champ `retrieved_at` date la collecte et `updated_at` la mise à jour WDI. Le champ `year` date l’observation. La commande ne modifie jamais le fichier de secours. Aucune donnée d’élève ou d’utilisateur n’est transmise au fournisseur.
