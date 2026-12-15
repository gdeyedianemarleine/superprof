# Rembourser un abonnement

## Demande et décision

Depuis sa formule payée, le parent choisit le montant entier en F CFA et indique un motif de 10 à 300 caractères sans coordonnées personnelles. Une formule sans quota horaire permet un remboursement partiel ou intégral dans la limite du solde. Une formule horaire ouvre droit uniquement à une demande intégrale avant toute consommation. Cette politique doit être validée par le responsable commercial.

Une demande en cours bloque une deuxième demande et l’imputation de cours. Le gestionnaire Web contrôle le dossier et motive son refus ou son accord. Un refus libère le solde. L’accord laisse le dossier en attente du versement. Aucun appel de paiement ou de transfert n’est déclenché. Ne déduire aucun avoir de l’accord seul.

## Preuve financière

1. Dans le dossier approuvé, choisir « Références de versement ». La consultation des références internes et de la demande Jèko est journalisée. Faire exécuter le remboursement séparément par le service financier habilité. Contrôler la référence de la demande Jèko d’origine, le bénéficiaire, le montant, la devise et le statut final auprès du prestataire. En cas de doute, suspendre le traitement et vérifier l’opération existante avant tout nouvel ordre.
2. Faire produire l’attestation par un service de rapprochement indépendant qui a accès au relevé vérifié et aux références internes. La clé privée de ce service reste hors de MINPROF. Cette intégration externe reste à configurer. Il ne s’agit pas d’une signature native de Jèko.
3. Configurer la variable `MINPROF_REFUND_PUBLIC_KEY` pour la commande de rapprochement avec la clé publique Ed25519 brute de 32 octets encodée en base64 standard. Vérifier son empreinte avec le responsable financier par un canal indépendant. Séparer les clés de recette et de production. Restreindre l’accès à cette configuration et à la commande aux opérateurs habilités.
4. Transmettre le fichier par un canal privé. Depuis `apps/services/api`, exécuter `python manage.py confirm_plan_refund --dry-run /chemin/prive/attestation.json`. Cette simulation vérifie la signature, la date, le dossier, le solde et l’unicité de la preuve sur les deux registres. Elle n’écrit aucune donnée et n’envoie aucune notification. Si la preuve est déjà enregistrée, le traitement est terminé.
5. Pour une preuve valide encore en attente, exécuter `python manage.py confirm_plan_refund /chemin/prive/attestation.json`. La commande vérifie de nouveau la preuve et la situation du dossier, qui peut avoir changé entre les deux opérations. Vérifier l’état confirmé, l’avoir et le solde. Un règlement intégral clôt l’adhésion. Conserver la preuve originale dans les archives sécurisées du service financier selon les règles de conservation applicables.

L’enveloppe JSON UTF-8 de 65 536 octets maximum contient uniquement `payload` et `signature`, tous deux en base64 standard. Signer avec Ed25519 les octets bruts du contenu UTF-8 avant encodage. Le contenu est un objet JSON aux champs obligatoires suivants.

| Champ | Définition |
|---|---|
| `type` | `minprof.plan-refund.v1` |
| `status` | `success` |
| `currency` | `XOF` |
| `amount` | Entier en F CFA égal au montant approuvé |
| `request_id` | UUID de la demande Jèko initiale, champ `PlanPayment.request_id` |
| `refund_id` | UUID de la demande interne `PlanRefund.id` |
| `beneficiary` | UUID interne du compte parent bénéficiaire, champ `Enrollment.owner_id` |
| `external_id` | Référence unique du versement externe, de 1 à 128 lettres ASCII, chiffres, tirets ou traits de soulignement |
| `issued_at` | Date ISO 8601 avec fuseau horaire, après approbation et dans les 24 dernières heures |

Un dossier confirmé accepte à nouveau exactement la même preuve sans nouveau mouvement. Les preuves contradictoires sont refusées. Les registres des cours et des abonnements se partagent les contrôles d’unicité. Le système conserve les empreintes SHA-256 du contenu signé et de la référence de versement. La date comptable retenue correspond à la confirmation par le serveur.
