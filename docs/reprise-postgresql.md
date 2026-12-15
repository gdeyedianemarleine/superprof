# Sauvegarde et restauration de contrôle

## Base gérée par Neon

Utiliser les mécanismes de [restauration de Neon](https://neon.com/docs/introduction/branch-restore) et vérifier la fenêtre réellement disponible pour le projet. Les scripts Docker locaux refusent une variable `DATABASE_URL` afin d’éviter de confondre une copie locale et une sauvegarde de la base distante.

1. Vérifier le nom du projet, la branche source et le point de reprise en UTC. Créer une branche de contrôle distincte au point de restauration retenu. Restreindre les accès à cette branche. Les données qu’elle contient ont le même niveau de confidentialité que les données d’origine.
2. Garder les workers, Beat, les passerelles de paiement, les envois et les clients déconnectés de cette copie. Préparer un Redis vierge et isolé. Ne jamais reproduire les défis SMS, les jetons de vérification ou les files du serveur actif.
3. Contrôler le schéma, les migrations, les extensions, les contraintes et les comptes actifs. Rapprocher les écritures de paiement et les opérations Jèko en attente avec le prestataire avant toute réactivation des tâches. Réexaminer les changements de droits et les retraits de consentement intervenus depuis le point de reprise. Révoquer les sessions et anciens liens, invalider les codes de séance et les invitations ouvertes.
4. Consigner la durée, le dernier point récupérable et les écarts dans le registre d’exploitation. Les objectifs de perte maximale de 24 heures et de reprise en 4 heures nécessitent des mesures sur la base prévue pour la production.

La reprise d’une branche de production nécessite une décision explicite de l’exploitant après contrôle. Une branche de restauration ne remplace pas une copie chiffrée indépendante, conservée dans un emplacement autorisé. Sauvegarder séparément le secret Django d’origine, nécessaire au déchiffrement des données applicatives.

## Export local PostgreSQL Docker

Prérequis pour l’opérateur habilité à accéder aux bases locales, Docker, PostgreSQL avec PostGIS et l’outil [age](https://age-encryption.org/). Le destinataire public de chiffrement et la clé privée de récupération doivent être distinctement protégés. Choisir un répertoire privé hors du dépôt et un emplacement de conservation séparé.

Définir `AGE_RECIPIENT`, `MINPROF_BACKUP_DIR` et `MINPROF_DATABASE` dans le contexte de l’opérateur. Le schéma est `public` par défaut, ou `minprof` avec `MINPROF_DB_SCHEMA=minprof`. La commande cible le service Compose `db` ou le conteneur local nommé par `MINPROF_DB_CONTAINER`.

```bash
archive=$(bash infra/backup.sh)
sha256sum "$archive"
```

L’archive contient uniquement le schéma choisi. Les sessions, présences, recherches et la file de rafraîchissement des notifications sont exclues. Les événements, les références d’idempotence, les dossiers scolaires et les écritures financières restent confidentiels. L’archive est publiée à la fin du chiffrement. Conserver son empreinte et sa provenance dans un registre protégé. Le chiffrement du destinataire ne garantit pas à lui seul l’identité de l’expéditeur.

Sur un hôte de restauration isolé, vérifier l’empreinte depuis ce registre avant de poursuivre. Ne restaurer que des archives de confiance. Fournir `AGE_KEY_FILE` via le contexte privé de récupération puis lancer la commande suivante sur le fichier vérifié.

```bash
bash infra/restore.sh "$archive"
```

Le script refuse de réutiliser une base existante. Il vérifie le flux chiffré, crée une base `controle_` avec un suffixe aléatoire, retire le droit de connexion public et restaure en transaction. Il vérifie l’absence des données de session, révoque les invitations ouvertes, neutralise les codes de séance et les liens de profil public dans cette copie. En cas d’échec, il tente de supprimer uniquement la base de contrôle qu’il vient de créer. En cas de succès il affiche son nom. La copie de contrôle reste à protéger puis à retirer après recette.

## Vérification reproductible

Depuis la racine, sur une machine de développement, démarrer un conteneur PostgreSQL 17 avec PostGIS nommé `minprof-db`, joignable en local. Utiliser le même interpréteur Python que Django via `PYTHON` et indiquer le mot de passe du serveur de test via `MINPROF_TEST_DB_PASSWORD` si la valeur locale a été modifiée. Exécuter `bash tests/recovery_local.sh` puis `MINPROF_TEST_SCHEMA=minprof bash tests/recovery_local.sh`. La commande crée ses propres bases, applique les 44 migrations et importe le catalogue de matières sans charger de comptes, génère une paire de clés temporaire et vérifie la restauration et le refus d’une archive altérée. Ce contrôle ne déclenche aucune opération sur Neon, ne planifie pas de sauvegarde distante et ne mesure pas le délai de reprise de la production.
