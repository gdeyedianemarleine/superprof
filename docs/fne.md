# Facture normalisée électronique en Côte d’Ivoire

## Portée

MINPROF permet de rattacher à un mouvement vérifié une facture ou un avoir **déjà certifié** par le service fiscal. Le contrôle de la certification est effectué par un administrateur habilité sur le portail de la DGI. L’application vérifie l’origine du lien, le montant et le rattachement au registre interne. Elle ne vérifie pas directement la signature ou la validité fiscale du document.

Les tentatives de consultation des pages publiques de la DGI depuis l’environnement de développement ont renvoyé HTTP 503. Les URL de vérification et le processus officiel doivent être validés avec la DGI et l’émetteur avant ouverture. Aucun contrat d’API d’émission ou de certification n’est supposé par ce module. Il ne génère ni numéro fiscal, ni QR code, ni facture normalisée. Les PDF de MINPROF restent des justificatifs de paiement non fiscaux.

## Procédure de rattachement

1. Confirmer avec l’entreprise et son conseil fiscal l’émetteur légal, le vendeur, la base taxable et les obligations applicables. Un encaissement pour compte de tiers peut différer de la prestation que la plateforme doit facturer.
2. Utiliser le [portail FNE de la DGI](https://www.fne.dgi.gouv.ci/) depuis un accès habilité. Contrôler le document certifié et ouvrir le QR de vérification sur le domaine officiel. Vérifier la référence, l’identité des parties, la devise XOF, le montant exact et la prestation. Pour un avoir, comparer la facture d’origine et la référence du remboursement.
3. Dans le registre de facturation de l’administration Web, sélectionner le mois et le mouvement. Rattacher d’abord la facture correspondant au reçu initial, puis chaque avoir séparément. Seules les pièces correspondant à un seul mouvement complet du même montant sont prises en charge. En cas d’écart ou de doute, interrompre le rattachement.
4. Copier la référence officielle et le lien HTTPS exact de vérification. Utiliser uniquement un lien de consultation prévu pour le client. Un lien de session, d’accès au compte fiscal ou d’administration ne doit jamais être transmis. Seuls les hôtes exacts `www.fne.dgi.gouv.ci` et `fne.dgi.gouv.ci` sont admis. Si le portail utilise un format différent, ne pas réécrire le lien. Faire valider le format avant de modifier les contrôles.
5. Confirmer le rapprochement manuel. La même demande répétée restitue le même rattachement. Une référence ou un lien déjà utilisé ne peut pas être associé à un autre mouvement. Aucun remplacement en libre-service. En cas d’erreur, suspendre la diffusion concernée et demander la procédure de correction à l’émetteur.
6. Le parent connecté retrouve le lien dans ses justificatifs. Chaque consultation d’une pièce liée est journalisée. La référence et l’URL sont chiffrées en base. Le registre contrôle à nouveau les preuves de paiement et le propriétaire lors de chaque lecture.

## Validation avant production

- Lancer `python manage.py test core.test_fne --noinput` dans une base isolée. Les liens construits par les tests ne sont jamais ouverts.
- Vérifier la correspondance de liens et de références avec un document autorisé par la DGI, les destinataires de la pièce, la rotation des clés et les obligations d’archivage. Le rattachement ne constitue pas un archivage fiscal du document original.
- Pour l’émission automatique, obtenir le contrat d’intégration officiel, les autorisations de l’émetteur et l’environnement de qualification. Tester ensuite la certification, les erreurs, les reprises sans doublon et les avoirs avant tout envoi réel.
