# Répertoires géographiques de Côte d’Ivoire

Ces deux bases de points ouvertes sont distribuées séparément dans `apps/services/api/core`. Elles contiennent des points publics de référence et aucune position d’utilisateur. Les coordonnées sont en degrés WGS84. Dans `items`, chaque ligne donne le nom, la catégorie indicative, la zone connue, la latitude, la longitude et l’identifiant.

## Attribution et droits de réutilisation

- [GeoNames](https://www.geonames.org/) fournit le [fichier CI.zip](https://download.geonames.org/export/dump/CI.zip). L’extrait adapté `civ_places.json` est distribué sous [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/). Il conserve les lieux habités, en excluant les lieux abandonnés PPLQ. Les codes PPLA et PPLC donnent « ville », PPL et PPLL donnent « localité », PPLX donne « quartier ». La région provient du couple de codes administratifs ADM1 et ADM2, avec repli sur le district ou le pays. Les homonymes conservent leurs identifiants GeoNames positifs.
- © [les contributeurs d’OpenStreetMap](https://www.openstreetmap.org/copyright), via [Geofabrik](https://download.geofabrik.de/africa/ivory-coast.html). La base dérivée `civ_osm.json` est distribuée sous [ODbL 1.0](https://opendatacommons.org/licenses/odbl/1-0/). Le script extrait les nœuds nommés sans marqueur de correction. Les valeurs suburb et quarter donnent « quartier », neighbourhood et city_block donnent « sous-quartier ». La zone reprend is_in quand il existe. L’opposé de l’identifiant est le numéro du nœud OpenStreetMap. Conserver cette attribution et partager toute adaptation de cette base dans les conditions prévues par l’ODbL.

Ces catégories servent à la recherche. Elles n’attestent aucune délimitation administrative. La balise is_in peut être absente ou obsolète. Le catalogue de points ignore les limites polygonales et ne garantit ni l’exhaustivité nationale ni la correspondance entre un point GPS et la commune administrative. Un lieu proche est à confirmer par la famille. La fiche de Grand-Lahou identifie la ville et la région des Grands-Ponts. Elle ne suffit pas à déduire le quartier.

## Actualisation

Exécuter depuis la racine du dépôt sous Python 3.11 ou supérieur dans un environnement de préparation avec les dépendances de l’API, GEOS et GDAL. Osmium est une dépendance de préparation uniquement.

```sh
python infra/build_civ_places.py
python -m pip install osmium==4.4.0
curl -fL https://download.geofabrik.de/africa/ivory-coast-latest.osm.pbf -o /tmp/ci.osm.pbf
python infra/build_civ_osm.py /tmp/ci.osm.pbf
python infra/build_civ_boundaries.py /tmp/ci.osm.pbf
python -m unittest discover -s apps/services/api/core -p test_civ_catalogs.py
```

Pour rejouer avec des archives figées, passer le chemin du ZIP GeoNames en argument du premier script et conserver le fichier PBF initial. Les champs sha256 identifient respectivement CI.txt décompressé et le PBF. Les URL de téléchargement pointent vers des sources évolutives. Examiner les variations et les cas ambigus avant de publier, puis redémarrer les processus de l’API pour renouveler l’index.

## Limites administratives indicatives

La base dérivée `civ_boundaries.json` provient du même extrait © [les contributeurs d’OpenStreetMap](https://www.openstreetmap.org/copyright) via Geofabrik. Elle est distribuée sous [ODbL 1.0](https://opendatacommons.org/licenses/odbl/1-0/). Chaque ligne fournit le nom, l’identifiant positif de relation OSM, une géométrie GeoJSON en ordre longitude puis latitude, et un booléen de prudence. Ce booléen vaut vrai en présence d’un marqueur fixme, d’un rôle omis ou d’un type de relation absent ou inattendu. La valeur faux ne certifie aucune limite officielle.

Sur 1 314 relations administratives nommées de niveau 8, 1 219 géométries ont été conservées et 1 205 portent ce signal de prudence. Ce total ne compte pas les communes reconnues juridiquement. Le script assemble les chemins extérieurs par identifiant de nœud, écarte les jonctions ambiguës, les tracés ouverts, les relations imbriquées et les anneaux intérieurs non pris en charge. GEOS vérifie les polygones avant et après simplification à 0,00027 degré, soit environ 30 mètres. Des écarts ou chevauchements entre tracés voisins restent possibles.

Le point de référence [GeoNames de Grand-Lahou](https://www.geonames.org/2288105/) tombe dans le tracé provisoire [OSM de Lahou-Kpanda](https://www.openstreetmap.org/relation/19619176), à environ 800 mètres du tracé [OSM de Grand-Lahou](https://www.openstreetmap.org/relation/19619172). Les deux tracés appellent une vérification. Laisser l’utilisateur confirmer sa zone et ne pas utiliser ces données comme justificatif de domicile.
