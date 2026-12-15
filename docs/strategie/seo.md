# Référencement et acquisition locale

## Diagnostic du dépôt

Au commit `17f5c56`, [index.html](../../apps/flutter/web/index.html) déclare le français, un titre et une description pour Abidjan. Son corps contient le script de démarrage Flutter. Avant exécution de JavaScript, une famille ne peut y lire ni tarif, ni zone, ni explication de la démarche. [Le manifeste](../../apps/flutter/web/manifest.json) décrit encore « A new Flutter project. » et conserve le bleu Flutter. [WhiteNoise](../../apps/services/api/core/settings.py) sert la compilation à la racine. Les [routes Django](../../apps/services/api/core/urls.py) concernent l’API et son inventaire. Aucun plan de site, lien canonique ou fichier robots dédié n’apparaît dans ces sources.

Cela décrit les fichiers, sans établir l’état d’indexation de Google. Aucune donnée Search Console, estimation de volume ou position par mot clé n’a été fournie. La démo ouvre automatiquement un foyer fictif dans [boot()](../../apps/flutter/lib/main.dart). **Garder cette démo privée.** Le référencement ne doit commencer qu’après séparation de la vitrine et du service authentifié.

## Architecture proposée

- Servir les pages publiques en HTML léger depuis des gabarits Django ou des fichiers statiques. Titre, description, titre principal, liens HTML et réponse utile doivent être présents dès le premier chargement. Ne pas charger le moteur Flutter, le GPS ni les profils sur ces pages.
- Conserver Flutter et son API sur une origine distincte dédiée à l’application, avec le même hôte pour les deux. Utiliser des cookies limités à cet hôte. Ne lancer aucune recherche à partir d’un simple clic provenant de la vitrine. L’adulte confirme le lieu et le besoin après identification.
- Réserver le plan XML aux URL publiques canoniques, accessibles et utiles. Faire pointer les variantes vers l’URL retenue. Renvoyer une véritable réponse 404 pour un chemin inconnu. Utiliser un fichier robots propre à chaque hôte. La démo, les justificatifs, les résultats en direct et les bilans exigent des contrôles d’accès. Ajouter `noindex` aux écrans de connexion accessibles et `X-Robots-Tag: noindex` aux réponses à exclure si pertinent. Un robot doit pouvoir lire cette directive. Une interdiction dans robots.txt ne protège aucun dossier.
- Ne publier ni fiches d’enfants, ni classements nominatifs, ni parcours GPS. Aucune donnée personnelle dans les URL, les paramètres de campagne, les aperçus des messageries ou les outils de mesure. Pour le partage, fournir un titre, un résumé et une image générique représentant la matière.

## Priorités éditoriales à tester

Les expressions suivantes sont des hypothèses de vocabulaire. Faire relire les titres par des parents et des répétiteurs avant publication. Interroger d’abord les personnes sur les mots qu’elles utilisent spontanément.

| Intention et requête possible | URL publique proposée | Réponse attendue et étape utile |
|---|---|---|
| « répétiteur à domicile Cocody » | `/abidjan/cocody/` | Quartiers réellement desservis, comment choisir le domicile à distance, disponibilité à confirmer. Accès à la préparation d’une demande. |
| « prix cours à domicile Abidjan » | `/tarifs/` | Calcul en F CFA, déplacement, durée, paiement et annulation. Exemple vérifiable puis accès à la recherche. |
| « préparer le BEPC en physique chimie » | `/ressources/bepc/physique-chimie/` | Exercice original, correction expliquée, prérequis et prochaine activité. Faire relire le contenu par un enseignant ivoirien. |
| « comment choisir un répétiteur pour mon enfant » | `/confiance/` | Portée exacte des contrôles, présence adulte, code de démarrage, aide en cas de problème. |
| « donner des cours particuliers à Abidjan » | `/devenir-repetiteur/` | Critères, documents, secteur, modalités de rémunération et retrait de la disponibilité. Candidature sur l’espace privé. |

Ne pas générer systématiquement une page par combinaison ville, classe et matière. Ajouter une commune seulement lorsque l’offre, les conditions locales et l’assistance y ont été vérifiées. Pour une autre région, refaire la recherche de vocabulaire et valider le programme, les examens, la monnaie et les calendriers avant publication. Réserver les variantes linguistiques aux traductions réellement disponibles.

## Exemple de page de pilote à faire valider

**Titre de page** — Répétiteur à domicile à Cocody · Prix et réservation | MINPROF

**Description** — Préparez un cours à Cocody depuis votre lieu de travail. Découvrez comment vérifier le prix avec le déplacement et convenir de l’heure avec le répétiteur.

### Comment organiser un cours à Cocody quand on est ailleurs ?

Choisissez la maison où le cours aura lieu. Vous pouvez commencer avec le quartier et préciser le rendez-vous avant la demande. Votre enfant n’a pas besoin de téléphone. Un adulte doit être présent sur place.

**Combien coûte une séance de 90 minutes ?** Dans notre exemple fictif, un cours à 3 000 F CFA de l’heure revient à 4 500 F CFA. Avec 500 F CFA de déplacement, le total est de 5 000 F CFA. Le tarif dépend de l’offre et le devis précise le montant avant l’envoi.

**Que pourra refaire l’élève ?** Pour une séance sur la puissance électrique, demandez au répétiteur un exercice guidé puis un exercice que l’élève essaiera seul. Demandez dans le bilan ce qui reste à travailler.

**Action proposée** — Préparer ma demande. Prévoir à proximité deux liens HTML vers le détail des tarifs et les règles de sécurité. Si le service reste fermé, remplacer l’action par « Lire le déroulement d’une séance » et indiquer clairement que les réservations sont indisponibles.

## Expérimentation et mesure

1. **Avant ouverture**, vérifier sur téléphone que les réponses restent lisibles sans JavaScript. Tester clavier, zoom et connexion limitée. Contrôler les URL publiques dans Search Console une fois le domaine vérifié. Surveiller les seuils recommandés au 75e percentile, séparément sur mobile et ordinateur, avec LCP ≤ 2,5 s, INP ≤ 200 ms et CLS ≤ 0,1. Distinguer mesures de laboratoire et données de terrain. Si le trafic est insuffisant, le signaler.
2. **Acquisition locale**, comparer le référencement naturel avec des liens vers les mêmes guides transmis par des associations volontaires et des groupes d’adultes ayant accepté le partage. Utiliser un code de canal générique, jamais un identifiant de famille. Ne pas annoncer de partenariat scolaire sans accord. Aucun envoi n’a été effectué.
3. **Chaque semaine**, relever impressions, clics et taux de clics par intention dans Search Console. Compter séparément les visites publiques, les clics sur « Préparer ma demande », les recherches éligibles, les demandes acceptées et les séances terminées. Suivre le coût par première séance terminée par canal uniquement si les dépenses et l’attribution sont connues. Ne pas assimiler un clic à une réservation. Ne pas tenter de relier une requête Google à une famille.
4. **Décider sur les causes.** Beaucoup d’impressions et peu de clics justifient une révision du titre. Des clics suivis de recherches vides demandent de renforcer l’offre avant d’acheter de la visibilité. Des demandes abandonnées au devis conduisent à tester la compréhension du coût et du trajet. Conserver la définition de conversion à sept jours du cahier et distinguer les cohortes encore incomplètes. Exclure les tests et regrouper les faibles effectifs.
5. **Veille mensuelle**, confier au responsable éditorial la mise à jour des tarifs, zones et calendriers avec une date de revue. Le responsable technique vérifie indexation, erreurs d’accès, métriques mobiles et évolutions des recommandations Google. Documenter la décision prise à chaque changement. Aucune position n’est garantie.

## Références techniques

- [Google Search Central · Guide de démarrage du référencement naturel](https://developers.google.com/search/docs/fundamentals/seo-starter-guide?hl=fr)
- [Google Search Central · JavaScript et référencement](https://developers.google.com/search/docs/crawling-indexing/javascript/javascript-seo-basics?hl=fr)
- [Google Search Central · Bloquer l’indexation avec noindex](https://developers.google.com/search/docs/crawling-indexing/block-indexing?hl=fr)
- [web.dev · Core Web Vitals](https://web.dev/articles/vitals?hl=fr)
