# Préparer les versions signées de MINPROF

Le [workflow manuel de distribution](../.github/workflows/mobile-release.yml) prépare un fichier **AAB** pour Google Play et un fichier **IPA** pour App Store Connect. Il ne publie rien. Préparez uniquement les plateformes que vous souhaitez compiler.

## 1. Confirmer les identifiants

Le propriétaire de MINPROF doit valider **`ci.minprof.minprof`** avant la première distribution. Cet identifiant figure dans le [projet Android](../apps/flutter/android/app/build.gradle.kts) et la [cible Runner iOS](../apps/flutter/ios/Runner.xcodeproj/project.pbxproj). Vérifiez sa disponibilité ou sa correspondance avec l’application existante dans [Google Play Console](https://play.google.com/console/) et [Apple Developer](https://developer.apple.com/account/resources/identifiers/list). En cas de différence, faites aligner le projet et les identifiants des boutiques avant de continuer.

## 2. Préparer les signatures sur votre ordinateur

**Android** — Dans Android Studio, suivez le [guide de signature Google Play](https://developer.android.com/studio/publish/app-signing?hl=fr). Pour une application existante, utilisez la clé d’importation enregistrée. Conservez une sauvegarde chiffrée du trousseau. Relevez l’empreinte SHA-256 du certificat de cette clé avec le JDK, en remplaçant le chemin et l’alias dans la commande.

```sh
keytool -list -v -keystore "chemin/vers/import.jks" -alias "alias-de-la-cle"
```

**iOS** — Avec un compte Apple Developer habilité, enregistrez l’App ID explicite et relevez le [Team ID](https://developer.apple.com/account/). Sur Mac, exportez depuis Trousseaux d’accès le certificat **Apple Distribution** avec sa clé privée en `.p12` protégé par mot de passe. Téléchargez le [profil de distribution App Store Connect](https://developer.apple.com/help/account/provisioning-profiles/create-an-app-store-provisioning-profile/) associé au même certificat, à la même équipe et au même App ID.

## 3. Renseigner GitHub

Dans [Settings → Environments](https://github.com/gdeyedianemarleine/superprof/settings/environments), créez ou ouvrez **`mobile-release`**. Limitez les branches de déploiement à `main` et activez la validation par un responsable si votre offre GitHub le permet.

Dans [Settings → Secrets and variables → Actions → Variables](https://github.com/gdeyedianemarleine/superprof/settings/variables/actions), ajoutez les variables suivantes.

| Variable | Valeur |
| --- | --- |
| `MINPROF_API_URL` | Origine HTTPS publique de Django, sans chemin, barre finale ni jeton. Vérifiez `https://superprof-apps.vercel.app` avant utilisation. |
| `ANDROID_CERT_SHA256` | Empreinte SHA-256 du certificat DER de la clé d’importation, 64 caractères hexadécimaux sans les deux-points. |
| `IOS_BUNDLE_ID` | `ci.minprof.minprof` après validation du propriétaire. |
| `IOS_TEAM_ID` | Identifiant Apple de l’équipe de distribution, 10 caractères. |

Le workflow contrôle la syntaxe de l’URL via [android-debug.sh](../infra/android-debug.sh) avec `--check`. Contrôlez aussi que le domaine vous appartient et que l’API répond.

Dans **Environments → mobile-release → Environment secrets**, ajoutez chaque secret séparément avec **Add environment secret**.

| Secret | Contenu |
| --- | --- |
| `ANDROID_KEYSTORE_BASE64` | Trousseau Android encodé en Base64 |
| `ANDROID_STORE_PASSWORD` | Mot de passe du trousseau |
| `ANDROID_KEY_ALIAS` | Alias de la clé d’importation |
| `ANDROID_KEY_PASSWORD` | Mot de passe de cette clé |
| `IOS_CERT_BASE64` | Fichier `.p12` encodé en Base64 |
| `IOS_CERT_PASSWORD` | Mot de passe de l’export `.p12` |
| `IOS_PROFILE_BASE64` | Fichier `.mobileprovision` encodé en Base64 |

Pour chaque fichier, remplacez le chemin dans l’une des commandes ci-dessous. Collez directement le résultat du presse-papiers dans le secret correspondant, puis effacez le presse-papiers. Base64 ne chiffre rien. Gardez les fichiers, mots de passe et valeurs encodées hors du dépôt, des captures et des conversations.

**Windows PowerShell**

```powershell
[Convert]::ToBase64String([IO.File]::ReadAllBytes("C:\chemin\vers\import.jks")) | Set-Clipboard
```

**macOS**

```sh
openssl base64 -A -in "/chemin/vers/distribution.p12" | pbcopy
```

## 4. Compiler et récupérer les fichiers

1. Une fois le workflow présent sur la branche par défaut, ouvrez [Actions → mobile-release.yml](https://github.com/gdeyedianemarleine/superprof/actions/workflows/mobile-release.yml). Choisissez **Run workflow**, puis `main`.
2. Sélectionnez `android`, `ios` ou `both`. Pour `build_number`, saisissez un entier positif inédit sans zéro initial, au maximum 2 100 000 000, supérieur au dernier numéro utilisé sur chaque plateforme sélectionnée.
3. Lancez la compilation. Après revue du commit, validez l’accès à l’environnement `mobile-release` si GitHub le demande.
4. Ouvrez le résumé de l’exécution, puis **Artifacts**. Téléchargez et décompressez les archives des tâches réussies sous trois jours. Le bundle Android de production est signé séparément, avec le certificat de transfert. Le job iOS sélectionne un Xcode 26 sur macOS 15.

Sans signature valide, la cible concernée ne peut pas produire de version distribuable. Le [workflow Flutter de test](ci.md) reste disponible. Avant toute mise en ligne, contrôlez les versions sur appareils via les tests internes de [Google Play](https://support.google.com/googleplay/android-developer/answer/9845334?hl=fr) et [TestFlight](https://developer.apple.com/testflight/), renseignez les déclarations de confidentialité et attendez la validation des boutiques. Le transfert vers [App Store Connect](https://developer.apple.com/help/app-store-connect/manage-builds/upload-builds/) reste manuel.
