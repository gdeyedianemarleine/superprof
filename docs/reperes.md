# Repères publics de Cocody

Le fichier `apps/services/api/core/landmarks.json` contient trois lieux connus de la commune de Cocody à Abidjan. Ils servent d’origines approximatives pour explorer une zone sans GPS. Les coordonnées sont celles de sites publiquement référencés. Elles ne désignent aucun domicile et ne prouvent ni la fréquentation d’une école, ni un lien avec un établissement de santé.

## Sources et contrôle

Le 14 décembre 2026, consultation des articles de Wikipédia en français, vérification du rattachement à Cocody et extraction des attributs `data-lat` et `data-lon` des liens cartographiques. Les liens de la colonne Source fixent les versions consultées. Les URL du fichier JSON renvoient aux articles actualisés.

| Repère | Source, contributeurs de Wikipédia | Latitude | Longitude | Distance indicative |
|---|---|---:|---:|---:|
| CHU de Cocody | [Centre hospitalier universitaire de Cocody, révision 241410522](https://fr.wikipedia.org/w/index.php?oldid=241410522) | 5,344536 | −3,993994 | 751 m |
| Lycée classique d’Abidjan | [Lycée classique d’Abidjan, révision 238448552](https://fr.wikipedia.org/w/index.php?oldid=238448552) | 5,332306 | −4,005933 | 2 642 m |
| Hôtel Ivoire | [Hôtel Ivoire, révision 240563874](https://fr.wikipedia.org/w/index.php?oldid=240563874) | 5,326901 | −4,005468 | 3 087 m |

Distances à vol d’oiseau depuis le point de démonstration de latitude 5,35 et de longitude −3,99. Calcul de contrôle par la formule de Haversine avec un rayon terrestre de 6 371 km, arrondi au mètre. Pour PostGIS, fournir la longitude puis la latitude en degrés décimaux avec SRID 4326. Un calcul sur ellipsoïde peut donner des valeurs légèrement différentes.

## Licence et réutilisation

Crédit aux contributeurs de Wikipédia en français. Les trois articles indiquent la licence [Creative Commons Attribution – Partage dans les mêmes conditions 4.0](https://creativecommons.org/licenses/by-sa/4.0/deed.fr). Le fichier reprend des noms et coordonnées factuelles, sans reproduire le corps des articles ni leurs cartes. Les identifiants sont locaux, le nom du CHU est abrégé et la présentation a été adaptée. Conserver les liens, les crédits et la mention des modifications en cas de reprise.

## Limites

Aucun relevé sur place. Un point sur une parcelle ne désigne pas son entrée et ne vaut pas autorisation d’accès. Les trois repères ne couvrent pas tous les quartiers. Afficher « Depuis les environs de ce repère », laisser le parent confirmer le véritable lieu de cours séparément et éviter de communiquer le repère choisi aux répétiteurs non affectés. Ne pas utiliser ces distances pour déduire les temps de trajet. Vérifier à nouveau les sources avant chaque extension du catalogue.
