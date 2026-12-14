# Codes MINPROF par SMS

Le pilote démarre en simulation. Les réponses de démonstration contiennent les codes pour permettre des essais locaux. Utiliser uniquement des identités fictives dans ce mode. La production reste verrouillée. Ne jamais exposer une instance de simulation sur Internet ni la connecter à une base d’utilisateurs réels.

## Passerelle privée

L’adaptateur Django cible [SMS Gateway for Android](https://github.com/capcom6/android-sms-gateway) et son [serveur privé auto-hébergé](https://docs.sms-gate.app/getting-started/private-server/). Il utilise le contrat officiel des [messages texte](https://docs.sms-gate.app/features/sending-messages/) et l’[authentification HTTP Basic](https://docs.sms-gate.app/integration/api/) sur HTTPS. Le logiciel libre ne dispense pas des frais de carte SIM, de SMS et d’exploitation.

1. Sur une infrastructure isolée du pilote, installer le serveur privé et y rattacher un appareil Android dédié avec sa SIM. Limiter l’accès au serveur et aux messages stockés. Définir la purge des journaux et des SMS sur le serveur et le téléphone. Faire valider les conditions opérateur et la protection des données avant tout essai réel.
2. Exposer le point d’envoi du serveur privé au seul service Django, avec certificat TLS valide. Restreindre les destinations réseau sortantes et l’accès du compte technique à l’envoi. Ne jamais journaliser le contenu des requêtes, les identifiants ou les numéros.
3. Injecter les variables ci-dessous dans le processus API via un gestionnaire de secrets. Ne pas déposer de secrets dans Git ni dans Flutter. Définir une clé Django privée et isoler les comptes, sessions et caches des données de démonstration.
4. Relancer les processus concernés. Après un changement de mode, renouveler les sessions. Les preuves de simulation sont incompatibles avec celles du mode passerelle. Prévoir des plafonds d’envoi et des alertes de consommation au niveau opérateur ou passerelle.

| Variable | Valeur |
| --- | --- |
| `SMS_MODE` | `simulation` par défaut, `gateway` pour la passerelle |
| `SMS_GATEWAY_URL` | URL HTTPS privée complète, par exemple `https://sms.example.invalid/3rdparty/v1/messages` |
| `SMS_GATEWAY_USER` | Identifiant technique Basic |
| `SMS_GATEWAY_PASSWORD` | Secret Basic |

Le service envoie un POST JSON par destinataire ivoirien, avec `textMessage.text`, `phoneNumbers` et `ttl=300`. La connexion HTTPS directe valide le certificat et ignore les redirections. Le délai d’attente réseau est de quatre secondes par opération. Une réponse 200, 201 ou 202 avec identifiant signifie que la passerelle a accepté la demande. La réception sur le téléphone reste à vérifier. Aucun envoi aux comptes marqués `fixture`.

## Parcours et incidents

- Connexion et confidentialité. En mode passerelle, les routes `auth/challenges` et `me/privacy/challenge` renvoient uniquement `{"delivery":"sms"}`. Les codes sont à usage unique, valables cinq minutes. La connexion limite l’émission à trois demandes par numéro sur dix minutes, espacées d’au moins trente secondes. Les demandes de confidentialité sont liées à la session, au type de demande et au numéro.
- Changement de numéro. `me/phone/challenge` envoie deux codes, à l’ancien puis au nouveau numéro. La réponse contient uniquement `id`, `expires` et `delivery`. La preuve est enregistrée après acceptation des deux SMS. En cas d’échec du second envoi, ignorer le premier SMS et recommencer plus tard.
- Après validation, les autres sessions sont révoquées. La session courante perd le statut de connexion vérifiée par SMS. Un avis sans code est tenté à l’ancien numéro après validation de la transaction. Un échec de cet avis est journalisé sans donnée personnelle et ne révoque pas le changement. Le champ `simulatedNotice=false` indique le mode utilisé et ne garantit pas la réception.
- En cas de défaut de configuration, de refus ou de panne lors d’un envoi de code, l’API retourne 503 sans exposer de code. Il n’y a ni renvoi automatique ni bascule automatique vers la simulation. Vérifier le certificat, le compte technique, le réseau et la disponibilité de la SIM.

## Vérification sans envoi

Depuis `services/api`, avec PostgreSQL/PostGIS et Redis de test disponibles, lancer la commande suivante dans l’environnement Python du projet.

```sh
MINPROF_ENV=test SMS_MODE=simulation DB_NAME=minprof_sms8 python manage.py test core.test_sms core.test_recovery --noinput
```

Les tests de passerelle remplacent le client HTTPS par un double local. Ils ne valident ni la couverture mobile, ni le délai de livraison, ni la compatibilité d’une installation physique particulière.
