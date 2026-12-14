# Recette MINPROF

Périmètre local, décembre 2026. « Testé » désigne le comportement couvert, sans homologation de production. « Partiel » précise les écarts. Voir aussi [la supervision par module](supervision.md). Les noms de tests désignent les méthodes des fichiers tests.py et test_*.py de services/api/core sans le préfixe test_. Les routes sont relatives à /api/v1. Les modules serveur se trouvent dans services/api/core et les vues dans apps/flutter/lib/features.

## Exécutions

- 242 tests Django, dont les contrôles de la [douzième itération](supervision12.md), sur PostgreSQL/PostGIS et Redis, tous réussis. Vérification de la concurrence par deux connexions et du flux par deux sessions sur le consommateur ASGI.
- 123 tests Flutter réussis. Les tests responsive_test.dart utilisent une API injectée et une police de test. Largeurs 360 avec texte doublé, 390, 768, 1024, 1152, 1320, 1440 et 844 en paysage. widget_test.dart contrôle l’ordre des paquets et le format XOF.
- flutter analyze sans anomalie. dart format et Black exécutés. flutter build web réussi. Intégration app_test.dart avec Chromium et serveur de développement réussie sur une base isolée jusqu’à la [demande en attente](demande.png), objectif saisi au clavier, total de 5 000 F CFA et relecture après enregistrement. Captures tests/web.py en six dimensions.
- Les compilations mobiles sont confiées à [GitHub Actions](ci.md). L’environnement Linux local ne dispose ni du SDK Android ni de Xcode. Voir les [contrôles mobiles](android.md). Lecteur d’écran, vérification clavier complète, tests physiques GPS, charge simultanée pendant 30 minutes et revue juridique non exécutés.

Voir [la supervision de la troisième itération](supervision3.md) et [les mesures de charge](charge.md). Le scénario de réservation Web a été vérifié à la deuxième itération.

La [quatrième supervision](supervision4.md) vérifie les droits, la modération et les indicateurs. Le parcours parent dans Chromium a permis de sélectionner le [CHU de Cocody à 390 px](reperes-mobile.png). La commande refresh_education a obtenu les deux séries depuis les API de la Banque mondiale. Le test Chromium tests/admin_web.py a affiché les données CIV à 360 puis 1 440 px. Les tests test_public_places.py couvrent la géométrie, le refus de devis et les combinaisons de champs invalides. Les repères ne sont pas vérifiés sur le terrain.

La [cinquième supervision](supervision5.md) couvre les choix de confidentialité, les plages datées et les suggestions privées. Deux mises à jour simultanées d’un même agenda produisent une écriture et un conflit 409. Les 44 tests Flutter de cette cinquième itération comprenaient quatre contrôles des suggestions et avis, trois contrôles de l’agenda et trois des consentements. Après correction d’une alerte de contexte Flutter, les trois tests de l’agenda ont été rejoués avec succès et l’analyse est sans anomalie.

La [sixième supervision](supervision6.md) ajoute huit contrôles indépendants. Les scénarios Chromium de tests/profile_web.py ont réussi à 390 px pour le parent et 1 280 px pour le répétiteur. Le fichier JavaScript servi et celui de la compilation Web ont la même empreinte SHA-256. L’analyse Flutter et la vérification des migrations sont sans anomalie.

La [septième supervision](supervision7.md) ajoute dix contrôles indépendants. Le refus des combinaisons absentes, le maintien des filtres et la confidentialité des dossiers ont été testés sur des comptes distincts. Les tests de réaffectation couvrent l’absence d’agent, les conflits d’intérêts et la conservation des dossiers clôturés.

Voir la [huitième supervision](supervision8.md) pour les essais SMTP, SMS, Jèko et les indicateurs éducatifs.

## Fonctions du pilote

| ID | État | Implémentation, contrôle ou reste à faire |
|---|---|---|
| F01 | Partiel | main.dart, account.dart, auth/demo et auth/role. Démo parent automatique, choix du rôle après déconnexion. R19 |
| F02 | Testé local | urls.py, auth/challenges et verify, otp. SMS simulé par défaut, contrat de passerelle testé avec transport simulé |
| F03 | Partiel | recovery.py et recovery.dart. Deux codes locaux ou SMS, révocation des autres sessions et avis simulé. Perte de ligne à traiter |
| F04 | Partiel | consent.dart. Choix distincts, refus, retrait et historique. [Libellés actuels](consentements-v1.md) archivés. Revue juridique et versionnement historique à compléter |
| F05 | Partiel | household/learners, explorer.dart, private. Historique filtrable dans Séances |
| F06 | Partiel | addresses, lessons.py, R06_R08_R10. Favori archivé et copie distincte, commune unique |
| F07 | Partiel | addresses, account.dart. Quartier sans GPS, trois repères publics de recherche et repères fictifs contrôlés, GPS ou saisie manuelle, épingle mobile à ajouter |
| F08 | Partiel | applications.py, application.dart. Brouillon chiffré, reprise après sauvegarde, conflits et soumission contrôlés. Pas de persistance locale hors connexion |
| F09 | Partiel | documents, private et application. PDF chiffré, analyse et conservation à définir |
| F10 | Testé | profiles.py, explorer.dart. Fiche limitée à la recherche, tarifs par durée, blocage et nom réduit. Présentation libre à contrôler humainement |
| F11 | Testé local | me/offers, models.py, application et Cocody_R01_R02_R05_R07_R20 |
| F12 | Testé | me/offers/preview, me/offers. Calcul commun, contrôle du rayon et du secteur, aperçu sans écriture puis confirmation |
| F13 | Testé local | schedule.dart et schedule.py. Semaine, pauses, fermeture, exception datée, suppression et conflits entre appareils |
| F14 | Partiel | me/presence, account.dart, gps. Capteur physique non testé |
| F15 | Testé local | searches, explorer.dart, Cocody_R01_R02_R05_R07_R20. Domicile choisi, aucun GPS enfant |
| F16 | Testé | urls.py, test_supervision7.py. Une date passée ou une combinaison non enseignée échoue avant la création de la recherche. Une indisponibilité locale donne une liste vide |
| F17 | Testé | test_zones.py et test_supervision7.py. Les limites de distance et de budget total et le choix de langue restent actifs après actualisation |
| F18 | Testé local | geo.py, map.dart et discovery_test.dart. Sélection sur schéma indicatif ou liste, fiches en évidence sans changement de classement. Aucun fond géographique réel |
| F19 | Testé local | geo.py, explorer.dart, Cocody_R01_R02_R05_R07_R20, R18 |
| F20 | Partiel | asgi.py, feed.dart, stream et widget_test.dart. Reconnexion et repli HTTP testés dans feed_test.dart. Annonce vocale non testée |
| F21 | Testé local | explorer.dart, discovery_test.dart. Le parent peut élargir le rayon, changer de matière ou choisir une date |
| F22 | Partiel | explorer.dart et slots.py. Choix sur sept jours, planning sans GPS, nouvelle recherche et avis actualisés. Retour navigateur et zoom à vérifier |
| F23 | Testé local | quotes, geo.py, lessons.py, R11_R12. Prix immuable, enfant lié au devis, objectif privé avant confirmation, expiration |
| F24 | Testé local | bookings, Receipt, network.dart, R11_R12. Pas de file hors ligne durable |
| F25 | Testé | bookings/{id}/actions, tasks.py, test_application_drafts.py. Acceptation, échéance, refus motivé, notification unique et nouvelle réservation |
| F26 | Partiel | actions counter et delay, counter_chat. Heure convenue, aucun calcul d’itinéraire |
| F27 | Testé local | bookings/{id}/meeting, R06_R08_R10 et R11_R12 |
| F28 | Partiel | message_cases.py, booking.dart. Signalement ciblé, masquage et blocage distincts. Les copies déjà consultées peuvent subsister |
| F29 | Testé local | Reminder, tasks.py, reminders. Alertes internes, aucune notification système |
| F30 | Testé local | actions pin et start, R11_R12. Assistance de récupération à compléter |
| F31 | Testé local | report, finish, dispute, R11_R12, counter_chat |
| F32 | Testé local | Booking.report, booking.dart, R11_R12 et test_pedagogy.py. Exercice corrigé et suivi facultatif à sept jours |
| F33 | Testé local | paid et received, R11_R12. Contestation manuelle |
| F34 | Partiel | GET bookings, booking.dart. Filtres et état vide dans booking_test.dart. Vérifier les longues listes sur appareil |
| F35 | Testé local | lessons.py, booking.dart, booking_absence_test.dart et test_supervision7.py. Affichage préalable de 0 F CFA, rôle de l’auteur, motif privé, libération du créneau |
| F36 | Testé local | test_absence.py et test_supervision7.py. Déclaration après 15 minutes, réponse adverse unique, version contrôlée, règlement suspendu et décision de l’assistance |
| F37 | Testé local | review, R11_R12 et test_supervision4.py. Note entière unique, compteur limité aux avis publiés et file de modération |
| F38 | Partiel | admin/tickets, counter_chat. Clôture par agent attribué et libération des créneaux sans reprise de contact dans test_resolution.py |
| F39 | Testé local | verification.py et verification.dart. Attribution, consultation des deux pièces à jour, contrôle de la présentation et décision motivée. Authenticité à vérifier humainement |
| F40 | Testé local | operations.py et operations.dart. Désactivation versionnée, nouvelles offres bloquées, engagements conservés |
| F41 | Partiel | Avis et messages signalés, décision motivée, recours unique, quarantaine et réattribution. Délais de conservation à fixer |
| F42 | Testé local | Journal pseudonymisé par jour, agent et opération. 100 entrées par réponse, conservation à définir |
| F43 | Partiel | privacy.py et privacy.dart. Sessions révocables, demande par code simulé et réponse de l’assistance. Export JSON vérifié après traitement et nouveau code. Effacement effectif non automatisé |
| F44 | Partiel | infra/check.sh, feed.dart, tasks.py. Alertes internes, contrôle des retards et incidents de flux. Supervision externe à raccorder |

## Extensions

Validation de production en attente. F45 à F48, F53 à F57 sont accessibles dans le pilote. Les premières fonctions de F49 sont développées derrière une option désactivée.

| Module | Fonction | État ou objectif restant |
|---|---|---|
| F45 P1 | Favoris | [Testé localement](supervision10.md).  Retrouver les profils enregistrés sans recevoir de notification de leurs déplacements. |
| F46 P1 | Comparaison | [Testé localement](supervision10.md).  Comparer au plus trois offres sur une durée identique et un même lieu. |
| F47 P1 | Répétition | [Testé localement](supervision11.md). Générer les occurrences hebdomadaires, signaler chaque conflit et confirmer uniquement les dates choisies. |
| F48 P1 | Report négocié | [Testé localement](supervision11.md). Conserver l’ancien créneau jusqu’à l’acceptation atomique du nouveau. |
| F49 P1 | Mobile Money | Intégration partielle Jèko, tests sans appel marchand. Activation et validation contractuelle restantes. Un retour navigateur ne valide jamais seul un règlement. |
| F50 P1 | Reçus | [Testé avec prestataire simulé](supervision11.md). Après encaissement vérifié, produire une référence unique et un justificatif téléchargeable. |
| F51 P1 | Remboursement | Empêcher le cumul au-delà du montant encaissé. Montrer en attente jusqu’à confirmation externe. |
| F52 P1 | Revenus | [V12](supervision12.md) · Partiel. Litiges séparés, commissions et net non vérifiés. Distinguer brut, commissions, montants contestés et net effectivement versé. |
| F53 P1 | Rapprochement | [V12](supervision12.md) · Testé avec un CSV normalisé fictif. Importer un relevé, isoler références absentes, écarts de montant et doublons, exporter les écarts. |
| F54 P1 | Progression | [Testé localement](supervision11.md). Comparer des évaluations de même barème par matière, avec dates et commentaires. |
| F55 P1 | Documents pédagogiques | [V12](supervision12.md) · Testé en texte UTF-8 uniquement, sans antivirus externe. Limiter formats et taille, analyser les fichiers et délivrer un lien temporaire aux participants autorisés. |
| F56 P1 | Pilotage | [Testé localement](supervision10.md).  Suivre recherches sans résultat et couverture par commune, période et discipline, sans points individuels. |
| F57 P2 | Liste d’attente | [V12](supervision12.md) · Testé avec notification interne unique. Alerter une famille sur une offre compatible sans lui réserver automatiquement le créneau. |
| F58 P2 | Forfaits | Décompter une unité par cours validé et restaurer le solde après décision de remboursement applicable. |
| F59 P2 | Multi-ville | Activer une nouvelle ville avec catalogue, tarifs, zones et support locaux indépendants. |
| F60 P2 | Langues | Changer la langue sans perdre la réservation en cours. Prévoir libellés longs et formats locaux. |

## Scénarios

| ID | Verdict local | Preuve et limite |
|---|---|---|
| R01 | Réussi côté serveur | Cocody_R01_R02_R05_R07_R20. Aucune position du téléphone nécessaire |
| R02 | Réussi | Même test et stream, points projetés par PostGIS. Occupation à 400 m représentée par une exception d’agenda |
| R03 | Réussi | R03_R04, projection à 5 000 puis 5 001 m |
| R04 | Réussi | R03_R04, horloge simulée à 89 et 90 s |
| R05 | Réussi | gps, séquence 9 puis 8, consentement retiré, arrêt testé dans Cocody |
| R06 | Partiel | R06_R08_R10, sans aucune présence. Refus appareil non exécuté |
| R07 | Partiel | Cocody, plafonds 5 000 et 4 900, seconde offre à 5 750 au lieu de 5 500 |
| R08 | Réussi côté serveur | R06_R08_R10, agenda à J+2 indépendant du GPS |
| R09 | Réussi | R09, deux clients concurrents, un 200, un 409, une allocation réservée |
| R10 | Réussi | R06_R08_R10, H−61 et H−60 puis annulation |
| R11 | Réussi | R11_R12, code faux, succès, rejet du rejeu, isolement |
| R12 | Réussi côté serveur | reserve dans R11_R12, même clé, même résultat, un événement et conflit si corps différent |
| R13 | Non exécuté | Paiement intégré inactif |
| R14 | Partiel | feed_test.dart, reprise et filtrage des réponses obsolètes. Coupure longue complète non exécutée |
| R15 | Partiel | responsive_test.dart, 360 à 200 %. Lecteur d’écran et clavier non exécutés |
| R16 | Réussi côté serveur | R16 et commande suspend, séance préservée, agent attribué |
| R17 | Partiel | pg_dump et pg_restore, 0 présence après restauration. Rejeu de notification après restauration non testé |
| R18 | Réussi côté serveur | R18, points identiques, ordre estimatif puis prix |
| R19 | Partiel | R19, ancienne session et recherche invalidées. Révocation testée dans test_privacy.py. Cache matériel non contrôlé |
| R20 | Partiel | Cocody et counter_chat. Réponses inspectées, aucun audit exhaustif de l’infrastructure |
