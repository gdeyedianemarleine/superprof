# Confirmer une adresse e-mail privée

Les parents et enseignants connectés peuvent associer une adresse à leur compte personnel. Les comptes de démonstration et les rôles internes sont exclus. La confirmation établit l’accès à une boîte au moment de la saisie. Elle ne permet aucune connexion ou récupération de compte et ne vaut pas consentement marketing. Une famille peut partager une boîte.

## Essai local avec Mailpit

Appliquer les migrations Django et rendre le serveur SMTP de Mailpit accessible depuis l’API. Pour un service Docker nommé `mailpit` sur le même réseau, configurer l’API avec les variables suivantes puis la redémarrer.

```dotenv
MINPROF_ENV=local
MINPROF_SMTP_HOST=mailpit
MINPROF_SMTP_PORT=1025
MINPROF_SMTP_SECURITY=local
```

Si l’API fonctionne directement sur la machine qui héberge Mailpit, remplacer `mailpit` par `127.0.0.1`. Le mode sans TLS accepte uniquement ces hôtes, `localhost` et `::1`, dans les environnements local et test, sans identifiants. Conserver Mailpit sans relais et son interface privée. Utiliser un compte personnel de test et une adresse fictive comme `famille@example.test`. Lire le code dans Mailpit (interface HTTP sur le port 8025 par défaut), puis le saisir dans Compte. Vider ensuite la boîte. Toute personne disposant de l’accès à Mailpit peut lire les codes locaux.

## Relais SMTP externe

Les envois sont désactivés sans `MINPROF_SMTP_HOST`. Pour un hôte distant, renseigner aussi une adresse d’expédition valide dans `MINPROF_EMAIL_FROM` et activer explicitement `MINPROF_SMTP_EXTERNAL=true`. Utiliser `MINPROF_SMTP_SECURITY=starttls` (port 587 par défaut) ou `tls` (TLS implicite sur 465). Le port se règle avec `MINPROF_SMTP_PORT`. Le client Django vérifie le certificat. Fournir ensemble `MINPROF_SMTP_USER` et `MINPROF_SMTP_PASSWORD` via le gestionnaire de secrets si le relais exige une authentification.

Les envois distants exigent également une passerelle SMS configurée en mode `gateway` et une session validée par SMS réel. Une session simulée reste exclue après changement de configuration. Ne jamais relayer vers Internet depuis le service de capture local. Le relais reçoit l’adresse et le code, sans information scolaire. L’acceptation SMTP ne garantit pas la livraison en boîte de réception.

## Parcours API authentifié

- `GET me/email` fournit `email` et `verified_at` (nuls sans confirmation), `available` (configuration utilisable pour la session) et `local` (transport local disponible). Ces indicateurs ne testent pas le réseau.
- `POST me/email/challenge` reçoit `{"email":"famille@example.test"}`. La réponse contient uniquement `id` et `expires`. Le nouveau code remplace le précédent après envoi.
- `POST me/email/verify` reçoit l’identifiant `id` et `code`, une chaîne de six chiffres. L’adresse précédente reste en place jusqu’à confirmation. La réponse reprend le statut du compte.
- `DELETE me/email` annule toute demande en cours, supprime l’adresse confirmée et retourne le statut, même si le transport est indisponible.

Le code expire après cinq minutes et reste lié au compte, à la session et au numéro. Cinq essais maximum sont permis. Un compte peut demander un code par minute, avec un plafond de quatre par heure par compte et par destinataire. Les limites s’appliquent même si le transport échoue. Les erreurs incluent 422 pour saisie invalide ou code périmé, 429 pour limite atteinte, 403 pour compte exclu et 503 si l’envoi est indisponible.

L’adresse est chiffrée en base. Redis conserve temporairement la demande chiffrée avec une empreinte HMAC du code. Les événements d’audit ne contiennent ni adresse ni code. Protéger la clé Django et les sauvegardes. Éviter la journalisation des corps HTTP et des échanges SMTP.

## Test SMTP local reproductible

Le service Compose `mailpit` reçoit les courriels de développement, sans relais. Son interface reste sur `127.0.0.1:8025`. L’essai automatisé séparé ci-dessous utilise des ports différents avec Django sur l’hôte, PostgreSQL et Redis du pilote déjà démarrés. Il annule la transaction de test et détruit le conteneur éphémère à l’arrêt. Son code temporaire ne figure pas dans les sorties.

```bash
docker run -d --rm --name minprof-mailpit-test -p 127.0.0.1:11025:1025 -p 127.0.0.1:18025:8025 axllent/mailpit:v1.27.8
cd apps/services/api
python manage.py shell < ../../tests/mailpit_smoke.py
docker stop minprof-mailpit-test
```
