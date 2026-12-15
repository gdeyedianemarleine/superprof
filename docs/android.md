# MINPROF sur Android · compilation de développement

**Un APK de test a été compilé sur [GitHub Actions](https://github.com/gdeyedianemarleine/superprof/actions/runs/49662889738).** Pour préparer le bundle de distribution, suivre le [guide de signature](distribution-mobile.md).

## Historique du diagnostic local

Aucun APK n’a été produit sur cette machine Linux. La tentative a été effectuée sur une copie temporaire du client, avec Flutter 3.35.7 et Dart 3.9.2. Le projet d’origine et le fichier de verrouillage ont été préservés.

| Contrôle exécuté | Résultat observé |
|---|---|
| `flutter doctor -v` | `Unable to locate Android SDK.` |
| `flutter pub get --offline --enforce-lockfile` | Dépendances résolues depuis le cache local |
| `flutter build apk --debug --no-pub --dart-define=API=https://minprof.example` | Code 1, `[!] No Android SDK found. Try setting the ANDROID_HOME environment variable.` |
| `bash -n infra/android-debug.sh` et `bash infra/android-debug.sh --check` | Syntaxe et contrôles statiques réussis |
| Essais du script avec une origine HTTP, puis HTTPS | HTTP refusé. HTTPS accepté en entrée, puis arrêt explicite faute de SDK. |

Les variables ANDROID_HOME et ANDROID_SDK_ROOT étaient absentes. Aucun sdkmanager, adb, android.jar ou fichier de licence Android installé n’a été trouvé dans les répertoires inspectés. Le système dispose d’une JVM OpenJDK 21, sans compilateur javac détecté. Installer les composants Android implique que le titulaire ait pris connaissance et accepté les licences correspondantes. Aucun accord n’a été donné automatiquement.

## Reproduire sur Linux ou macOS

1. Installer Bash, Python 3, Git, Flutter stable 3.35.7 et un JDK 17 complet. Ouvrir le [gestionnaire de SDK Android](https://developer.android.com/studio/intro/update#sdk-manager). Pour cette procédure, prévoir la plateforme Android 36, les outils de compilation 35.0.0, Platform Tools, Command-line Tools et le NDK 27.0.12077973. Ces versions correspondent aux paramètres de Flutter 3.35.7 et aux outils retenus pour la vérification de l’APK. La validation de leur combinaison sur MINPROF reste à faire.
2. Vérifier les licences manuellement selon la [documentation Flutter](https://docs.flutter.dev/platform-integration/android/setup). Le script n’accepte aucune licence et ne lance aucune publication.
3. Préparer un serveur de test HTTPS privé, accessible depuis le téléphone avec un certificat reconnu. Adapter la liste des hôtes Django et les origines du canal WebSocket à la destination de test. Le paramètre API contient uniquement une origine, sans chemin, sans barre finale, sans identifiants ni secret. Le client ajoute lui-même les chemins de l’API et du WebSocket. Ne pas exposer les comptes de démonstration sur Internet.

Depuis la racine du dépôt, adapter les chemins et remplacer le domaine réservé à l’exemple.

```bash
export ANDROID_HOME="$HOME/Android/Sdk"
export JAVA_HOME="/chemin/vers/jdk-17"
export PATH="$JAVA_HOME/bin:$ANDROID_HOME/platform-tools:$PATH"
flutter doctor -v
bash infra/android-debug.sh --check
bash infra/android-debug.sh https://minprof.example
```

Sur macOS, le SDK se trouve souvent sous `$HOME/Library/Android/sdk`. Sur Windows, utiliser les contrôles de l’outil Android Studio et les commandes Flutter natives PowerShell avec le SDK local. Le script Bash emploie les noms d’exécutables Unix.

L’APK attendu est `apps/flutter/build/app/outputs/flutter-apk/app-debug.apk`. En cas de compilation réussie, le [script](../infra/android-debug.sh) vérifie la signature avec apksigner, affiche les permissions extraites par aapt et calcule une empreinte SHA-256. Ces trois opérations sont exécutées dans le workflow de test GitHub Actions. Un APK de débogage contient une configuration de test et ne doit pas être distribué aux familles.

## Contrôles des sources natives

- **Android.** Le [manifeste principal](../apps/flutter/android/app/src/main/AndroidManifest.xml) déclare INTERNET, ACCESS_FINE_LOCATION et ACCESS_COARSE_LOCATION. L’activité MainActivity est exportée pour le lancement. Les variantes debug et profile ne rajoutent que la déclaration INTERNET. Aucune autorisation de localisation en arrière-plan ni activation globale du trafic en clair dans ces trois fichiers. Les greffons peuvent ajouter des permissions lors de la fusion. Examiner la sortie du script une fois l’APK disponible.
- **Versions.** L’identifiant actuel est `ci.minprof.minprof`. Flutter fournit les niveaux Android minimum 24, compilation 36 et cible 36. Le projet déclare Gradle 8.12, Android Gradle Plugin 8.9.1 et Kotlin 2.1.0. La configuration release utilise encore une signature de débogage dans [build.gradle.kts](../apps/flutter/android/app/build.gradle.kts). Toute diffusion publique nécessite une configuration de signature distincte et un contrôle de l’identifiant.
- **iOS.** [Info.plist](../apps/flutter/ios/Runner/Info.plist) décrit l’utilisation de la localisation pendant l’usage. Aucune demande de localisation permanente, mode de localisation en arrière-plan ou dérogation globale à App Transport Security dans le fichier. Vérifier les greffons et la configuration Xcode sur macOS. Aucune compilation iOS effectuée ici.
- **Transport.** Le défaut `http://10.0.2.2:3000` de network.dart est propre à un émulateur Android et peut être refusé par les règles réseau. Le script exige une origine HTTPS pour éviter de relâcher les protections natives.

## Recette physique restant à exécuter

Avec des comptes et lieux fictifs, vérifier le refus de localisation, l’autorisation approximative, l’accès précis au premier plan et l’arrêt volontaire. Vérifier aussi la suspension de l’application, la disparition du profil sur un second appareil, la reconnexion après 120 secondes sans réseau, le maintien des séances déjà confirmées et les performances sur un téléphone Android d’entrée de gamme. Contrôler qu’aucune localisation n’est demandée au nom de l’enfant.
