# Géorepérage des chantiers — M3.10a, développement uniquement

Pour le test physique fictif sans backend de M3.10b, utiliser le
[guide Samsung et l’application de terrain séparée](geofence-field-test.md).
Les restrictions de recette ci-dessous décrivent le périmètre historique M3.10a.

Ce parcours est **désactivé dans les APK pilotes ordinaires**. Aucun suivi sur
téléphone physique ni déploiement Supabase/Pages n’est autorisé par ce jalon.
Aucune sortie automatique, minuterie de départ, interrogation GPS périodique ou
modification de note n’est introduite.

## Intégration

Le prototype `96e27bb` (`spike/android-geofencing`) fournit les principes repris :
zone temporaire de 100/150 m, ENTER/EXIT sans événement initial, expiration,
horodatage des callbacks et retrait après la session. Son plugin Flutter, son
service et sa simulation de clôture automatique ne sont pas intégrés. Le chemin
natif utilise directement la même API Android Geofencing de Google Play services.

Le workflow existant publie une observation facultative seulement après état
canonique vérifié (`confirmed` ou `ready`). Cette observation n’intervient jamais
dans la décision de succès, la consommation du justificatif ou les journaux de
présence/note. Seule une session active `external_worksite` peut être suivie;
`factory` et `location_unverified` restent exclus.

Le centre provient du SELECT RLS de **l’observation GPS originale du check-in**,
filtré par session, employé et entreprise, sous l’autorité de pointage courante.
Il ne provient pas d’une nouvelle position prise au redémarrage. Les coordonnées
doivent être finies et valides, avec précision positive ≤ la moitié du rayon et
horodatage à moins de deux minutes du début canonique. Toute absence, ambiguïté
ou erreur de lecture laisse le suivi indisponible.

Une génération aléatoire native lie les callbacks au propriétaire complet
(empreinte environnement/projet/Auth/entreprise/profil) et à la session. Les
opérations sont sérialisées; une invalidation ne peut pas être contournée par une
ancienne lecture asynchrone. Une sortie confirmée, un changement d’autorisation
ou une sélection canonique vide invalide le suivi avant le retrait Android.
Un redémarrage de l’application invalide d’abord l’ancien suivi; une lecture
canonique courante permet ensuite un nouvel enregistrement. Le redémarrage du
téléphone n’active aucun receiver de réenregistrement automatique.

## Preuves locales et notification

Un buffer chiffré AES-GCM/Android Keystore, séparé des journaux de pointage et
placé dans `noBackupFilesDir`, conserve au maximum 256 événements de développement.
Il ne stocke aucun JWT, mot de passe ou clé serveur. Les callbacks d’une ancienne
génération/session sont ignorés. Les répétitions et échantillons hors ordre sont
écartés. Un échantillon manquant, antérieur à l’enregistrement ou retardé de plus
de deux minutes est indisponible/inconclusif, jamais une preuve de départ.

`device_observed_at` est l’heure de **l’échantillon de position déclencheur**,
pas une heure connue de franchissement. `callback_received_at` et `processed_at`
restent distincts; `server_received_at` reste nul. Les types suivent les structures
existantes : `location_observation`/`monitoring_status`, `geofence_exit`,
`geofence_enter`, `unavailable`. Aucune trace GPS continue n’est créée.

Un EXIT ne devient suffisamment crédible pour une notification que si sa
précision est ≤ rayon/2 et que distance − précision dépasse le rayon. Une entrée
crédible exige distance + précision < rayon. Le texte de notification est générique,
sans identité ni coordonnées; l’autorisation Android des notifications est aussi
nécessaire. Refus, échec et absence de réponse laissent toujours la session active.
Les problèmes de permission, service ou enregistrement ne deviennent jamais EXIT.
La disponibilité est revérifiée au retour de l’Activity et lors des callbacks;
aucune détection immédiate ni heure exacte de livraison n’est promise.

Les preuves restent **locales et provisoires**, attachées à leur session originale.
Le téléphone hors ligne ne peut pas connaître immédiatement une révocation ou une
clôture distante. L’enregistrement expire après 12 h sans renouvellement automatique.
Un futur upload devra vérifier l’autorisation et la session côté serveur, gérer
les reçus/idempotences et faire approuver ses règles. Les tables existantes savent
représenter ENTER/EXIT, mais aucun nouveau writer, RPC ou migration n’est ajouté ici.
Ces événements ne sont donc pas encore visibles dans le tableau administrateur.

## Construction isolée

Deux opt-ins sont nécessaires : Gradle `-PdevelopmentGeofencing=true` et Dart
`DEVELOPMENT_GEOFENCING_ENABLED=true` (debug Android seulement). Le rayon se choisit
par `DEVELOPMENT_GEOFENCE_RADIUS=100` ou `150`. Gradle impose le package distinct
`com.example.chantipoint.geofencingdev` et refuse les tâches release dans ce mode.

Le source set de développement ajoute seul Google Play services Location,
`ACCESS_BACKGROUND_LOCATION`, `POST_NOTIFICATIONS` et le receiver non exporté.
Les builds ordinaires compilent une implémentation inerte sans ces ajouts.
`tool/build_pilot_apk.ps1` force explicitement `developmentGeofencing=false`.
La signature et l’identité de mise à jour du pilote restent celles existantes.
Le package isolé peut utiliser l’admission pilote existante uniquement avec les
deux flags pilote habituels (`pilotAttendance`, `ATTENDANCE_PILOT_ENABLED`) et
une identité de test approuvée. L’opt-in natif géorepérage est aussi exigé pour
ce namespace supplémentaire; aucune approbation ni journal du package normal
n’est copié ou adopté. Le harnais ci-dessous n’utilise pas cette admission.

Depuis `android`, construire le harnais sans configuration Supabase :

```powershell
$geoDefines = @('DEVELOPMENT_GEOFENCING_ENABLED=true', 'DEVELOPMENT_GEOFENCE_RADIUS=100') |
  ForEach-Object { [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($_)) }
.\gradlew.bat :app:assembleDebug :app:assembleDebugAndroidTest --no-daemon --max-workers=1 -PdevelopmentGeofencing=true -Ptarget=lib/main.dart -Ptarget-platform=android-x64 "-Pdart-defines=$($geoDefines -join ',')"
```

Ce harnais ne possède aucun compte ni backend; son instrumentation utilise des
sessions fictives. Installer seulement sur un émulateur explicitement ciblé,
en conservant les données existantes. Accorder les permissions uniquement à ce
package isolé. Ne pas distribuer cet APK ni remplacer l’APK normal du Redmi.

L’instrumentation `GeofenceInstrumentation` accepte `contracts`, `no_permission`,
`no_services`, `restart_prepare`, `restart_recover`, `movement100`, `movement150`.
Les contrats injectent directement des callbacks fictifs et vérifient des
enregistrements Android réels; **cela ne prouve pas une livraison OS en arrière-plan**.
Les scénarios `movement*` utilisent le fournisseur mock de l’émulateur et attendent
les véritables callbacks du receiver, séparément des injections directes.

La recette physique ultérieure devra mesurer délais/absences de callbacks,
permissions, notifications refusées, précision en chantier réel, veille,
restrictions constructeur, arrêt forcé et reboot, révocation/clôture distante et
arrêt du suivi après checkout. Elle exige une décision explicite avant activation.

## Validation du 29 novembre 2026

- **176 tests Dart ciblés** : suivi désactivé par défaut, ancre/scopes, courses de
  cleanup, contrats de pointage, consommation automatique et notes. Trois anciennes
  attentes de confirmation manuelle ont été alignées sur le comportement M3.4;
  les tests inspectent toujours les justificatifs confirmés avant consommation.
- **2 tests de composition avec flag actif** relient réellement le workflow, son
  autorité et le SELECT d’ancre au canal natif simulé, puis vérifient l’arrêt après
  sélection canonique vide ou logout. Aucun POST de pointage dans ces deux tests.
- **41 vérifications natives**, sept scénarios sur Pixel 9/API 37 : permissions
  absentes, localisation désactivée, enregistrements Android 100/150 m,
  EXIT/ENTER injectés, doublons/retards, incertitude de précision, notification,
  chiffrement, changement de propriétaire/session, nettoyage et redémarrage du
  processus. Les scénarios de mouvement ont reçu de **véritables callbacks du
  receiver Android** pour EXIT puis ENTER aux deux rayons, via fournisseur mock.
- Builds debug de développement et pilote ordinaire réussis. Le pilote conserve
  package/certificat et les trois ABI, sans permissions de fond/notification,
  receiver ni implémentation Google Geofencing. Analyse Flutter sans anomalie.

Ces résultats ne constituent ni une recette Auth/présence/GPS hébergée de bout
en bout ni une preuve de livraison autonome en veille sur téléphone physique.
Le harnais natif est fictif et sans configuration Supabase. Aucun APK n’a été
installé sur le Redmi; aucune migration, donnée hébergée ou publication Pages
n’a été modifiée. Le suivi reste désactivé dans le pilote ordinaire.

Artefacts locaux (ne pas distribuer le harnais) :
`build/m310a/ChantiPoint-geofencing-development-debug.apk`,
`build/m310a/ChantiPoint-geofencing-instrumentation.apk`,
`build/m310a/ChantiPoint-pilot-monitoring-off-debug.apk`.

Références : [Android Geofencing](https://developer.android.com/develop/sensors-and-location/location/geofencing),
[GeofencingEvent](https://developers.google.com/android/reference/com/google/android/gms/location/GeofencingEvent).
