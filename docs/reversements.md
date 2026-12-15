# Reversements des séances individuelles

L’administration Web liste les paiements Jèko vérifiés de séances terminées ayant un solde à rapprocher. La consultation des références est journalisée. Les répétiteurs retrouvent les montants confirmés dans leurs revenus. Les séances couvertes par un abonnement ou un forfait sans paiement Jèko individuel ne sont pas ventilées.

## Taux et montant

Configurer `MINPROF_COMMISSION_BPS` sur les serveurs de devis après accord commercial. Valeur entière de 0 à 9999 points de base, sans zéro initial. Par exemple, 1500 représente 15 %. Un taux absent ou invalide laisse les nouvelles séances sans taux et interdit leur rapprochement automatique. Les anciens devis ne sont pas recalculés. Une nouvelle réservation exige le tarif courant, un report conserve le taux figé.

La commission en francs CFA est arrondie au franc le plus proche, demi-franc vers le haut, sur le cours seul. Le transport revient intégralement au répétiteur. Le net est le montant encaissé moins la commission. Tout litige ouvert, demande de remboursement en attente, règlement partiel, bénéficiaire inéligible, frais supplémentaires, remise ou écart de tarif bloque la procédure. Réexaminer alors le dossier manuellement avec le prestataire.

## Attestation indépendante

1. Vérifier l’identité du bénéficiaire et le dossier chez le prestataire agréé avant toute opération. Le tableau ne réserve pas le solde et ne déclenche aucun ordre. Organiser la prévention des doubles virements et le contrôle des litiges auprès du prestataire, avec un identifiant unique par paiement.
2. Définir `MINPROF_PAYOUT_PUBLIC_KEY` avec les 32 octets de la clé publique Ed25519 en Base64 standard. La clé privée reste exclusivement chez le signataire indépendant. Ne pas réutiliser la clé des remboursements.
3. Après confirmation externe, le signataire fournit un objet JSON contenant uniquement `payload` et `signature`, tous deux en Base64 standard. La signature porte sur les octets UTF-8 exacts du JSON décodé. Celui-ci contient uniquement `type` égal à `minprof.teacher-payout.v1`, `currency` égal à `XOF`, `status` égal à `success`, `request_id` et `beneficiary` reprenant les UUID de paiement et du répétiteur, `amount` (net) et `commission` en entiers XOF, `external_id` unique de 1 à 128 lettres ASCII, chiffres, tirets ou traits de soulignement, et `issued_at` en date ISO avec fuseau horaire après confirmation Jèko.
4. Depuis le service Django, lancer `python manage.py confirm_teacher_payout /chemin/attestation.json --dry-run`, puis après contrôle `python manage.py confirm_teacher_payout /chemin/attestation.json`. La simulation ne crée ni écriture ni notification. La commande définitive recontrôle le dossier sous verrou. Réimporter la même attestation est sans effet. Si un conflit survient après virement, rapprocher le dossier manuellement et ne pas renvoyer l’argent.
5. Conserver l’attestation originale hors du registre dans un stockage réglementaire protégé. MINPROF conserve les empreintes. Ce format est propre à MINPROF et doit être convenu avec le signataire avant activation. Aucun connecteur de virement réel n’est présumé.
