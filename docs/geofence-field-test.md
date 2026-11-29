# Essai physique de zone — M3.10b

Application **ChantiPoint · Test de zone**, package distinct
`com.example.chantipoint.geofencingdev`. Aucun compte, activation, Supabase,
pointage ou upload. L’application employé normale reste intacte et sans suivi
en arrière-plan. Ce test ne qualifie pas le suivi d’employés en production.

## Installer sur le Samsung Galaxy A16

APK : `build/m310b/ChantiPoint-geofence-field-test-debug.apk`.
Copier cet APK sur le Samsung et l’ouvrir depuis Fichiers. Si Android le demande,
autoriser temporairement cette source à installer l’application. Vérifier le
libellé **Test de zone**; ne pas désinstaller ChantiPoint. Aucun transfert de
journal, identité ou autorisation de l’application normale n’est nécessaire.

Option ADB, seulement après avoir repéré explicitement le Samsung :

```powershell
adb devices -l
adb -s '<identifiant actuel du Samsung>' install -r 'C:\Projects\chantipoint\build\m310b\ChantiPoint-geofence-field-test-debug.apk'
```

Ne pas reprendre une ancienne adresse Wi-Fi. Ne pas cibler le Redmi par défaut.
Si une version de **ce package de test** avec une autre signature est déjà
installée, arrêter et demander conseil; ne pas désinstaller pour contourner.

## Parcours de terrain (100 m, puis 150 m)

1. Ouvrir **Test de zone**. Aucun suivi ne démarre à l’ouverture.
2. **Autoriser la position** : sélectionner la position **précise**, pendant
   l’utilisation. Puis **Réglages de cette application → Autorisations →
   Position → Toujours autoriser**, avec position précise activée. Les libellés
   Samsung dépendent de la langue/version Android. Activer la localisation du
   téléphone. Autoriser les notifications dans les mêmes réglages si souhaité.
3. À l’extérieur, choisir **100 m**. **Mesurer la précision GPS** prend une seule
   mesure, sans enregistrer de zone. Une précision positive ≤ 50 m est requise
   (≤ 75 m pour 150 m); si la mesure est absente ou incertaine, réessayer dehors.
4. **Démarrer le test ici (30 min)** prend sa propre position fraîche et fixe le
   centre. Rester dans l’application jusqu’à confirmation de l’enregistrement.
   Un refus ou un échec n’est jamais une sortie de zone. Le centre ne se déplace
   plus et aucun polling GPS n’est ajouté.
5. Appuyer sur Accueil et éteindre l’écran. S’éloigner nettement au-delà du rayon
   (par exemple 200–300 m à pied), attendre quelques minutes, puis revenir au
   point de départ et attendre. Noter séparément les heures approximatives du
   trajet et l’état de l’écran. Ne pas manipuler le téléphone en conduisant.
6. Rouvrir et **Actualiser les résultats**. Vérifier EXIT puis ENTER, leur source,
   précision et qualité. La notification de sortie est facultative. **Copier le
   résumé sans coordonnées**, puis coller le texte dans un fichier ou le partager
   avec le développeur. Le résumé contient modèle/API Android, rayon, précision,
   heures et diagnostics; aucun centre, coordonnée, identifiant de session,
   identité employé ou secret. Le presse-papiers ne reçoit le texte qu’au clic.
7. **Arrêter et retirer la zone**; vérifier le retrait Android confirmé. Si le
   retrait n’est pas confirmé, la génération est invalidée localement; réessayer
   Arrêter avec les services disponibles. Recommencer explicitement avec 150 m.

## Interpréter les résultats

- **Callback Android** vient du receiver Android. **Position simulée** indique le
  fournisseur mock; ce n’est pas un déplacement physique. **Injection de test**
  est un appel direct d’instrumentation, jamais présenté comme un callback OS.
- L’heure de l’échantillon déclencheur, sa réception et son traitement sont
  séparés. L’heure exacte du franchissement reste inconnue. Les échantillons
  anciens/manquants et les marges de précision insuffisantes sont inconclusifs.
  L’absence d’EXIT ou d’ENTER n’est pas une preuve de présence/départ. Le buffer
  chiffré conserve au maximum 256 événements; l’écran/export montre le dernier test.
- Android peut retarder les callbacks de plusieurs minutes en arrière-plan.
  Pour le premier essai, conserver les réglages batterie Samsung habituels et
  noter tout mode économie/sommeil. Un échec est un résultat utile; ne pas activer
  de service permanent ni changer automatiquement les réglages système.
- La zone expire côté Google Play services après **30 minutes**, sans renouvellement.
  L’état local est invalidé et le retrait demandé à la prochaine inspection ou
  au prochain callback après expiration. L’application ne doit pas rester ouverte
  pour que l’expiration OS s’applique. L’heure affichée est indicative; le contrôle
  utilise aussi l’horloge monotone et l’identité du démarrage Android.
- Un simple retour à l’application ou redémarrage de son processus inspecte la
  génération conservée sans démarrer/recentrer une zone. Cette présence locale ne
  garantit pas que Google Play services l’a conservée. Après arrêt forcé, reboot
  du téléphone ou mise à jour, arrêter puis démarrer explicitement un nouveau test.
  Aucun receiver de démarrage ni réenregistrement automatique n’est ajouté.

## Construire et vérifier

Depuis le dépôt, avec Flutter/SDK Android et `JAVA_HOME` configurés :

```powershell
.\tool\build_geofence_field_test_apk.ps1
# Pour l’instrumentation isolée sur émulateur uniquement :
.\tool\build_geofence_field_test_apk.ps1 -Instrumentation
flutter test test/geofence_field_test_app_test.dart test/development_worksite_monitor_test.dart test/development_worksite_composition_test.dart
flutter analyze
```

Le script utilise `lib/geofence_field_test_main.dart`, debug, les trois ABI et
les opt-ins Gradle `developmentGeofencing=true`, `geofencingFieldTest=true` et
Dart `DEVELOPMENT_GEOFENCING_FIELD_TEST=true`. Il n’utilise aucune configuration
Supabase ni admission pilote. Les scénarios d’instrumentation `field_contracts`,
`field_restart_prepare`, `field_restart_recover` complètent ceux de M3.10a.
Les mouvements sur émulateur utilisent le fournisseur mock; **le test physique
de départ/retour reste à effectuer par le développeur**.

Validation du 29 novembre 2026 : **17 tests Flutter réussis** (les deux tests de
composition avec opt-in distinct restent ignorés dans ce run désactivé par défaut),
analyse Flutter sans anomalie et builds debug terrain/pilote réussis.
**74 vérifications natives** passent sur Pixel 9/API 37 : contrats, permissions,
services, état conservé après redémarrage, expiration simulée par horloge monotone,
retrait et callbacks réels du receiver EXIT/ENTER aux deux rayons, avec positions
mock explicitement identifiées. Le parcours UI de l’APK a aussi acquis une mesure
fraîche d’émulateur, enregistré 100 m, conservé l’état après arrière-plan/retour,
puis confirmé le retrait au clic Arrêter. Le pilote ordinaire a été contrôlé sans
permissions de fond/notification, receiver, classe Google Geofencing ou interface
de terrain. Aucun APK n’a été installé sur les téléphones physiques; aucune donnée
hébergée ni application normale n’a été modifiée.

Références : [géorepérage Android](https://developer.android.com/develop/sensors-and-location/location/geofencing),
[mesure ponctuelle fraîche](https://developers.google.com/android/reference/com/google/android/gms/location/CurrentLocationRequest).
