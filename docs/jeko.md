# Paiement hébergé Jèko

**L’intégration est désactivée par défaut.** Jèko utilise un environnement unique de production. Un magasin réservé aux essais sépare les opérations comptables, mais un règlement sur ce magasin engage de l’argent réel. Le guide ne documente aucune clé de simulation. Les six tests de `core.test_jeko` remplacent la connexion HTTPS par un double local. Aucun appel marchand n’a été effectué pour cette livraison.

## Configuration serveur

Conserver les valeurs dans le gestionnaire de secrets du serveur et des processus de traitement. Éviter les journaux de requêtes, les traces contenant des variables locales et toute transmission des clés au client Flutter. Faire tourner les deux identifiants en cas d’exposition.

| Variable | Valeur attendue |
| --- | --- |
| `JEKO_ENABLED` | Seule la valeur `1` active l’adaptateur. Laisser absente dans les environnements de développement et de test. |
| `JEKO_API_KEY` | Clé privée de l’entreprise, transmise par l’en-tête `X-API-KEY`. |
| `JEKO_API_KEY_ID` | Identifiant de la clé, transmis par `X-API-KEY-ID`. |
| `JEKO_STORE_ID` | UUID canonique du magasin qui doit recevoir les paiements. |
| `JEKO_SUCCESS_URL` | Page HTTPS de retour après succès, contrôlée par MINPROF. |
| `JEKO_ERROR_URL` | Page HTTPS de retour après échec, contrôlée par MINPROF. |

Les pages de retour sont fixées côté serveur et ne doivent contenir aucune donnée personnelle. Elles doivent inviter à vérifier le statut dans MINPROF. Leur ouverture ne prouve jamais que la transaction a abouti. La fonction `configured()` vérifie la configuration locale sans tester la validité des clés auprès de Jèko.

## Création et vérification

1. Le serveur fournit à `create(reference, amount_xof, method)` une référence unique et opaque de 5 à 100 caractères ASCII alphanumériques, tirets ou tirets bas. Le montant provient du devis validé et doit être un entier strictement positif en francs CFA. Pour 5 000 F CFA, le POST vers `https://api.jeko.africa/partner_api/payment_requests` transmet `amountCents=500000` et `currency=XOF`. Les moyens retenus sont `wave`, `orange`, `mtn`, `moov`, `djamo` et `jeko`.
2. Le type `redirect` conserve le parcours hébergé. L’adaptateur accepte uniquement une création en attente et un lien au format documenté `https://pay.jeko.africa/pay_request/pr/{id}`. Tout changement de domaine ou de format nécessite une vérification avant adaptation. Aucune redirection HTTP du serveur d’API n’est suivie.
3. Conserver durablement l’UUID retourné. En cas de réponse indéterminée à la création, vérifier la référence dans le tableau de bord marchand avant toute nouvelle tentative. L’adaptateur ne rejoue pas automatiquement le POST.
4. La fonction `retrieve(request_id, reference, amount_xof, method)` interroge le même chemin en GET avec le suffixe `/{id}`. Les deux fonctions renvoient un dictionnaire contenant `id`, `status`, `redirectUrl` et `retry_after` en secondes. Le GET peut omettre le lien, auquel cas le champ est vide. Conserver le lien initial. Pour `pending`, tenir compte de `Retry-After`, ramené entre 1 et 3 600 secondes, avec 60 secondes par défaut. Espacer davantage les requêtes après une indisponibilité.
5. Vérifier le magasin, la référence, le type, la méthode et l’identifiant. Un statut `success` exige également `transaction.status=success` et `transaction.amount` contenant le montant exact en centimes et la devise XOF. Le statut `error` indique un échec. Une erreur réseau, HTTP ou de rapprochement lève `JekoError` sans exposer le contenu de la réponse. Garder alors le paiement à vérifier.

L’adaptateur couvre la demande de paiement et la lecture de son statut. Les remboursements, reversements et webhooks sont hors de son périmètre. Une validation marchande supervisée reste nécessaire avant ouverture au public.

## Recette hors ligne

Depuis `services/api`, exécuter `python -m unittest core.test_jeko`. Les tests couvrent la configuration, les montants, les en-têtes, les URL, la correspondance des réponses et les échecs réseau.

## Documentation officielle consultée

- [Environnement de production](https://developer.jeko.africa/docs/getting-started/operation-api) et [magasin de test](https://developer.jeko.africa/docs/getting-started/developer-setup)
- [Authentification](https://developer.jeko.africa/docs/getting-started/authentication) et [sécurité](https://developer.jeko.africa/docs/getting-started/security)
- [Parcours hébergé](https://developer.jeko.africa/docs/payments/checkout)
- [Création d’une demande](https://developer.jeko.africa/api-reference/payment-requests/PaymentRequests_createPaymentRequest)
- [Consultation d’une demande](https://developer.jeko.africa/api-reference/payment-requests/PaymentRequests_getPaymentRequest)
