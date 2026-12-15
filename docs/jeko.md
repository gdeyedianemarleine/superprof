# Paiement hébergé Jèko

**L’intégration est désactivée par défaut.** Jèko utilise un environnement unique de production. Un magasin réservé aux essais sépare les opérations comptables, mais un règlement sur ce magasin engage de l’argent réel. Le guide ne documente aucune clé de simulation. Les tests de `core.test_jeko` remplacent la connexion HTTPS par un double local. Aucun appel marchand n’a été effectué pour cette livraison.

## Configuration serveur

Conserver les valeurs dans le gestionnaire de secrets du serveur et des processus de traitement. Éviter les journaux de requêtes, les traces contenant des variables locales et toute transmission des clés au client Flutter. Faire tourner les deux identifiants en cas d’exposition.

| Variable | Valeur attendue |
| --- | --- |
| `JEKO_ENABLED` | Seule la valeur `1` active l’adaptateur. Laisser absente dans les environnements de développement et de test. |
| `JEKO_PAYMENT_METHODS` | Liste facultative des moyens autorisés pour de nouvelles demandes de paiement de cours et d’abonnements. |
| `JEKO_API_KEY` | Clé privée de l’entreprise, transmise par l’en-tête `X-API-KEY`. |
| `JEKO_API_KEY_ID` | Identifiant de la clé, transmis par `X-API-KEY-ID`. |
| `JEKO_STORE_ID` | UUID canonique du magasin qui doit recevoir les paiements. |
| `JEKO_SUCCESS_URL` | Page HTTPS de retour après succès, contrôlée par MINPROF. |
| `JEKO_ERROR_URL` | Page HTTPS de retour après échec, contrôlée par MINPROF. |

Les pages de retour sont fixées côté serveur et ne doivent contenir aucune donnée personnelle. Elles doivent inviter à vérifier le statut dans MINPROF. Leur ouverture ne prouve jamais que la transaction a abouti. La fonction `configured()` vérifie la configuration locale sans tester la validité des clés auprès de Jèko.

### Sélection des moyens de paiement

1. Vérifier auprès de Jèko les moyens actifs sur le magasin concerné. MINPROF ne consulte pas ce catalogue à distance. Les identifiants pris en charge sont `wave`, `orange`, `mtn`, `moov`, `djamo` et `jeko`.
2. Définir la même liste sur le serveur Django et les workers. Par exemple, `JEKO_PAYMENT_METHODS=wave,orange` autorise uniquement ces deux moyens. Utiliser les identifiants en minuscules, séparés par des virgules. Les espaces autour de chaque valeur sont ignorés. L’API conserve l’ordre renseigné.
3. Exécuter `python manage.py check_integrations` avec la configuration cible. Le diagnostic local affiche la sélection quand les passerelles Jèko et SMS sont configurées. Redéployer le serveur et les workers. Depuis une session parent vérifiée par SMS, comparer `GET /api/v1/me` (champ `jeko_methods`) et `GET /api/v1/me/plans` (champ `methods`). Ces lectures ne créent aucune demande marchande.

**Si la variable est absente**, les six moyens restent disponibles sous réserve des contrôles habituels. Une valeur explicitement vide suspend les nouvelles demandes. Un identifiant inconnu, un doublon ou un élément vide tel qu’une virgule finale bloque aussi toute nouvelle demande. Le diagnostic signale les listes invalides sans en afficher le contenu.

Le serveur refuse un moyen exclu à la création, même si une ancienne page le propose encore. Le worker annule avant envoi une demande de séance encore en file si son moyen a été retiré. Le retrait ne révoque aucun lien déjà émis par Jèko. Laisser l’adaptateur et ses identifiants actifs pour poursuivre le rapprochement des transactions existantes. Les reçus et l’historique restent accessibles selon les droits habituels.

## Création et vérification

1. Le serveur fournit à `create(reference, amount_xof, method)` une référence unique et opaque de 5 à 100 caractères ASCII alphanumériques, tirets ou tirets bas. Le montant provient du devis validé et doit être un entier strictement positif en francs CFA. Pour 5 000 F CFA, le POST vers `https://api.jeko.africa/partner_api/payment_requests` transmet `amountCents=500000` et `currency=XOF`. Les moyens retenus sont `wave`, `orange`, `mtn`, `moov`, `djamo` et `jeko`.
2. Le type `redirect` conserve le parcours hébergé. L’adaptateur accepte uniquement une création en attente et un lien au format documenté `https://pay.jeko.africa/pay_request/pr/{id}`. Tout changement de domaine ou de format nécessite une vérification avant adaptation. Aucune redirection HTTP du serveur d’API n’est suivie.
3. Conserver durablement l’UUID retourné. En cas de réponse indéterminée à la création, vérifier la référence dans le tableau de bord marchand avant toute nouvelle tentative. L’adaptateur ne rejoue pas automatiquement le POST.
4. La fonction `retrieve(request_id, reference, amount_xof, method)` interroge le même chemin en GET avec le suffixe `/{id}`. Les deux fonctions renvoient un dictionnaire contenant `id`, `status`, `redirectUrl` et `retry_after` en secondes. Le GET peut omettre le lien, auquel cas le champ est vide. Conserver le lien initial. Pour `pending`, tenir compte de `Retry-After`, ramené entre 1 et 3 600 secondes, avec 60 secondes par défaut. Espacer davantage les requêtes après une indisponibilité.
5. Vérifier le magasin, la référence, le type, la méthode et l’identifiant. Un statut `success` exige également `transaction.status=success` et `transaction.amount` contenant le montant exact en centimes et la devise XOF. Le statut `error` indique un échec. Une erreur réseau, HTTP ou de rapprochement lève `JekoError` sans exposer le contenu de la réponse. Garder alors le paiement à vérifier.

L’adaptateur couvre la demande de paiement et la lecture de son statut. Les remboursements, reversements et webhooks sont hors de son périmètre. Une validation marchande supervisée reste nécessaire avant ouverture au public.

## Recette hors ligne

Depuis `apps/services/api`, exécuter `python -m unittest core.test_jeko`. Les tests couvrent la configuration, les montants, les en-têtes, les URL, la correspondance des réponses et les échecs réseau. Avec les services de test isolés, `python manage.py test core.test_integrations core.test_checkout core.test_paid_plans` vérifie aussi les catalogues, les restrictions à la création et le rapprochement après suspension.

## Documentation officielle consultée

- [Environnement de production](https://developer.jeko.africa/docs/getting-started/operation-api) et [magasin de test](https://developer.jeko.africa/docs/getting-started/developer-setup)
- [Authentification](https://developer.jeko.africa/docs/getting-started/authentication) et [sécurité](https://developer.jeko.africa/docs/getting-started/security)
- [Parcours hébergé](https://developer.jeko.africa/docs/payments/checkout)
- [Création d’une demande](https://developer.jeko.africa/api-reference/payment-requests/PaymentRequests_createPaymentRequest)
- [Consultation d’une demande](https://developer.jeko.africa/api-reference/payment-requests/PaymentRequests_getPaymentRequest)

## Règlement d’une séance

L’API et le worker doivent partager les mêmes paramètres Jèko et la même base. La disponibilité de l’option dans Flutter suppose un compte parent personnel connecté par SMS, une passerelle SMS configurée côté API et un cours terminé avec un répétiteur non fictif. En l’absence de ces conditions, le règlement direct du pilote reste disponible selon les règles de la séance.

Après confirmation, `POST payments/{id}/jeko` reçoit l’identifiant de séance dans le chemin et les champs `method`, `version`, `confirm` dans le corps. Le serveur refuse un montant fourni par le client. Une contrainte unique limite la séance à une demande, même si plusieurs appareils tentent la commande. `GET payments/{id}/jeko` fournit son état au parent. Le lien n’est disponible que pour une opération en attente encore autorisée.

Le worker traite jusqu’à dix demandes par passage, avec un déclenchement toutes les quinze secondes. Une création trop ancienne est annulée avant envoi. Une création dont la réponse a été perdue passe à `uncertain` sans réémission. Une confirmation reçue après un litige passe à `review` sans valider le paiement de la séance. Ces situations exigent un rapprochement manuel avec le compte marchand, qui doit rester accessible à l’exploitant. Aucune procédure de résolution automatique, relance après refus ou répartition des fonds entre professeurs n’est livrée. Ne pas activer la collecte réelle tant que les contrats, les scénarios de reprise, les remboursements et la recette marchande ne sont pas validés.
