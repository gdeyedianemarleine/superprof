# Vérifier et compiler le client Flutter

Le workflow [Flutter](../.github/workflows/flutter.yml) démarre sur les demandes d’intégration et les envois vers `main` qui modifient le client, le fichier de données éducatives testé, le workflow ou l’un des scripts associés. Une exécution manuelle est possible depuis **Actions → Flutter → Run workflow** lorsque le fichier est présent sur la branche par défaut. Une nouvelle exécution sur la même référence annule celle en cours.

Le job `check` examine les permissions natives, résout les dépendances avec `pubspec.lock`, puis lance l’analyse Dart et les tests unitaires et de widgets. Après leur réussite, la compilation Web démarre. Les compilations Android et iOS sont demandées en parallèle, sous réserve de disponibilité des machines. Un échec sur une cible laisse les autres continuer. Chaque sortie validée est téléchargeable pendant sept jours depuis la page de l’exécution, sous le nom `minprof-<cible>-<commit>-<tentative>`.

| Cible | Configuration | Contenu et vérifications |
| --- | --- | --- |
| Web | Ubuntu 24.04, release | Répertoire statique, présence de `index.html` et `main.dart.js`, ressources Flutter locales. Le site doit partager son origine avec l’API et le WebSocket. |
| Android | Ubuntu 24.04, JDK 17, API 36, Build Tools 35.0.0, NDK 27.0.12077973 | `app-debug.apk` signé par la clé de développement temporaire. Le script vérifie la signature et les permissions fusionnées et affiche le SHA-256. |
| iOS | macOS 15, Xcode 16.4, CocoaPods | `Runner-unsigned.zip` contient `Runner.app` pour appareil iOS. Le job vérifie le binaire et l’intégrité de l’archive. Une signature et un profil de provisionnement sont requis avant installation. |

Configurer [MINPROF_API_URL dans les variables du dépôt](https://github.com/gdeyedianemarleine/superprof/settings/variables/actions). Choisir une origine HTTPS publique sans chemin ni barre finale. Ne pas y placer de jeton. Si la variable est absente, les builds de test utilisent https://superprof-apps.vercel.app. La distribution signée exige une origine explicite. Les domaines réservés et les adresses numériques sont refusés. La validation de syntaxe ne vérifie pas que le domaine appartient à l’opérateur ni que son API fonctionne.

## Distribution signée

Le [workflow de distribution](../.github/workflows/mobile-release.yml) s’exécute à la demande et prépare les fichiers AAB et IPA. Suivre le [guide des certificats et de l’environnement](distribution-mobile.md). Les builds de test continuent de fonctionner sans ces secrets.

## Reproduire les contrôles

Depuis la racine du dépôt, utiliser Flutter 3.35.7, révision `adc901062556672b4138e18a4dc62a4be8f4b3c2`, et Dart 3.9.2. Le [script CI](../infra/flutter-sdk.sh) vérifie cette révision avant de démarrer Flutter. Les références des actions GitHub sont figées par empreinte de commit.

```bash
bash infra/android-debug.sh --check
cd apps/flutter
flutter --version
flutter pub get --enforce-lockfile
flutter analyze --no-pub
flutter test --no-pub --reporter expanded
flutter build web --release --no-pub --no-web-resources-cdn --no-wasm-dry-run --pwa-strategy=none
```

Pour Android, suivre les [prérequis du SDK](android.md) puis exécuter depuis la racine `bash infra/android-debug.sh "$MINPROF_API_URL"`. Le job utilise les licences existantes de l’image GitHub. La commande sdkmanager ne répond à aucune invite. Un composant manquant à l’issue de cette étape bloque la compilation.

Pour iOS, sur Mac avec Xcode et CocoaPods, exécuter depuis `apps/flutter` après la résolution des dépendances.

```bash
flutter build ios --release --no-codesign --no-pub --dart-define=API="$MINPROF_API_URL"
ditto -c -k --keepParent build/ios/iphoneos/Runner.app build/ios/Runner-unsigned.zip
unzip -tq build/ios/Runner-unsigned.zip
```

## Portée de la recette

Le workflow demande uniquement la lecture du dépôt, sans secret applicatif ni clé de distribution. Les sorties restent dans GitHub Actions, sans déploiement ni publication en boutique. Les images hébergées évoluent et les dépendances CocoaPods ne sont pas encore verrouillées dans le dépôt. Deux exécutions ne garantissent donc pas des binaires identiques. Si une image retire une version de Xcode ou du SDK Android, vérifier les [images disponibles](https://github.com/actions/runner-images) avant de modifier les versions.

Le workflow couvre uniquement le client Flutter. Les parcours avec serveur Django, les contrôles sur appareils physiques et les tests de bout en bout restent séparés. Voir le [guide de recette](../README.md).
