# Assistant pédagogique et administratif

L’assistant prépare un brouillon à partir des choix du menu. Il reste désactivé tant que le serveur n’est pas configuré et qu’un administrateur n’a pas activé le rôle concerné. Les propositions doivent être relues et adaptées par une personne. L’assistant ne peut pas publier, contacter quelqu’un, choisir un répétiteur, modifier une note, débiter ou verser des fonds.

## Périmètre

- Le parent peut préparer une recherche, clarifier un besoin, comparer des critères, répartir un budget indicatif et préparer des révisions, exercices ou examens.
- Le répétiteur peut obtenir une trame de cours ou de rapport, des exercices avec corrigés et des idées de remédiation. Il reste responsable de la justesse et de l’adaptation du contenu.
- L’administrateur peut demander une trame de rapport ou de réponse et explorer des hypothèses à partir d’une tendance qu’il sélectionne. L’assistant n’analyse pas directement les données opérationnelles, les avis ou les profils. Les scénarios de demande ne constituent pas des prévisions statistiques.

Le système n’accepte aucun fichier, texte libre, enregistrement vocal, bulletin ou identifiant de personne dans la demande. Il ne lit aucun dossier scolaire. Une proposition peut contenir des erreurs. Vérifier en particulier les calculs, l’adéquation au programme scolaire et les recommandations pédagogiques avant toute utilisation.

## Préparation de l’infrastructure

1. Installer [Ollama](https://ollama.com/download) sur un serveur sous le contrôle de l’exploitant. Choisir un modèle local adapté au français après revue de sa licence, de ses besoins matériels et de sa qualité. Désactiver les services cloud côté Ollama. Précharger le modèle pour respecter les délais. Le logiciel peut être utilisé localement, mais l’hébergement et le calcul peuvent avoir un coût.
2. Placer devant Ollama un point d’accès HTTPS dédié, sur le port 443, avec certificat valide et authentification Bearer côté serveur. Autoriser uniquement les appels Django vers [POST /api/generate](https://docs.ollama.com/api/generate). Interdire l’accès public aux fonctions d’administration d’Ollama et la journalisation des contenus ou des en-têtes sensibles. Limiter la taille et la durée des réponses dans le proxy.
3. Appliquer les migrations Django puis renseigner les variables suivantes dans les secrets du serveur Django. Ne jamais intégrer le jeton dans Flutter ou dans Git.

| Variable | Valeur |
| --- | --- |
| `MINPROF_OLLAMA_URL` | Origine HTTPS du proxy, sans chemin, port explicite, identifiants ni paramètres |
| `MINPROF_OLLAMA_TOKEN` | Jeton Bearer privé de 24 à 512 caractères ASCII sans espaces |
| `MINPROF_OLLAMA_MODEL` | Nom du modèle local installé, sans suffixe cloud |
| `MINPROF_OLLAMA_ENABLED` | `true` pour autoriser la connexion côté serveur |

4. Redémarrer Django. Avec un compte administrateur Web vérifié par SMS, vérifier l’état de configuration puis activer un rôle pilote. Une configuration reconnue indique que les quatre paramètres sont valides en forme. Seule une génération réussie vérifie la connexion réelle, le certificat, le jeton, le modèle et sa disponibilité.
5. En recette, utiliser des choix de menu non personnels. Contrôler les résultats, les refus d’accès, les interruptions du prestataire et les compteurs. Activer ensuite les autres rôles validés. Désactiver chaque rôle dans l’administration avant de retirer ou changer les paramètres du serveur. Pour couper globalement l’accès, désactiver le paramètre `MINPROF_OLLAMA_ENABLED` puis redéployer le serveur.

## Limites et confidentialité

Les requêtes contiennent une consigne prédéfinie et des choix énumérés. Aucun nom, numéro de téléphone, adresse ou identifiant de compte n’est envoyé par Django. Le brouillon n’est pas enregistré par MINPROF. Les changements de réglages sont journalisés. Les statistiques quotidiennes ne contiennent que le rôle, la date, le nombre d’appels, les erreurs et le nombre de jetons mesuré pour les réponses valides. L’administration affiche les totaux des 30 derniers jours, sans estimation monétaire.

Les limites de génération sont de 4 demandes par minute et de 25 par période de 24 heures pour un compte, avec un plafond global de 1 000 demandes par période de 24 heures dans le cache configuré. À ces limites s’ajoutent un délai réseau de 7 secondes par opération, un contrôle de durée à réception, 32 Kio de réponse, 384 jetons demandés et 2 400 caractères de brouillon maximum. Une réponse incomplète, malformée ou contenant des motifs de coordonnées est écartée. Ces contrôles partiels ne dispensent pas de la relecture humaine.

## Vérification hors ligne

Dans `apps/services/api`, exécuter `python manage.py test core.test_advisor` avec les services de recette isolés. Les tests remplacent le fournisseur par une réponse contrôlée et n’utilisent aucun serveur Ollama réel. La configuration d’un fournisseur de production et sa qualification restent à faire par l’exploitant.
