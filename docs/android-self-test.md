# Autotest Android → administration — M3.8

Installation pilote actuelle : voir [pilot-installation.md](pilot-installation.md).
Le candidat universel M3.8 remplace la procédure d’activation manuelle pour les
installations neuves autorisées. Une mise à jour du Redmi conserve le paquet,
la signature et toutes les données; son autorisation signée reste vérifiée.
La recette M3.7 et son APK ci-dessous restent l’historique du jalon précédent.

## Démarrage M3.7

Cause du bouton de vérification récurrent : après consommation d’un justificatif,
le journal conserve un checkpoint vide chiffré, mais `_emptyProof` est une preuve
en mémoire du coordinateur. Un redémarrage perd cette preuve. La simple lecture
du checkpoint ne prouve pas sa durabilité; auparavant l’écran attendait la
vérification native explicite, même après une entrée/sortie entièrement terminée.

L’écran appelle maintenant `initialize()` une seule fois par workflow. Sous les
mêmes gardes d’identité, d’autorisation, de file d’opérations et de notes, la
sélection peut vérifier un checkpoint **vide uniquement** avec le mécanisme
`recoverEmpty` existant : barrière native, comparaison exacte des octets et
relecture indépendante. Puis une sélection canonique détermine si une session
est active. Cette vérification n’écrit pas de commande, ne renvoie aucune
présence/note et ne crée pas de clé ni d’observation GPS. Une preuve déjà valable
évite la barrière; aucun nouvel appel serveur n’est ajouté par cette vérification.

Une commande conservée, une note/sortie en attente, un journal altéré ou une
vérification native non concluante restent bloqués. Il n’y a ni boucle de reprise,
ni consommation automatique d’un ancien justificatif, ni déduction d’un succès
après délai. La récupération explicite reste disponible; **Actualiser le pointage**
ne déclenche pas de nouvelle tentative automatique de vérification native.

Le champ **Lieu de travail (facultatif)** reste visiblement étiqueté avant l’entrée,
avec l’exemple « Chantier rue Principale, atelier JMService, etc. ». Il décrit où
l’employé travaille; la note décrit le travail effectué ou une information utile.
Le texte reste facultatif, exact et limité à 500 points de code Unicode. Il ne
remplace ni les observations GPS ni la classification canonique du serveur.
La note unique, son enregistrement explicite et la sortie atomique restent inchangés.

Validation : **355 tests ciblés réussis** : checkpoints propres, redémarrages après
entrée/sortie et note, absence de renvoi, concurrence, échec/altération, perte
d’autorisation, reprise protégée et parcours normal note/sortie. Les simulations
ne constituent pas une recette native du nouvel APK. Le téléphone connecté conserve
l’APK M3.4 attendu et exactement la même autorisation signée; aucune donnée n’est
effacée et aucune mise à jour n’est installée automatiquement.

Analyseur Flutter : aucune anomalie. Build Android debug normal réussi hors ligne.
APK ARM32 pour le Redmi du développeur :
`C:\Projects\chantipoint\build\m37\ChantiPoint-developer-debug.apk`.
SHA-256 : `c64464d96b1be1d84b0d1306db90cb9a2797e3f0eb9d5d5c9cd295657b281f51`.
Signature vérifiée identique à l’APK installé M3.4; paquet
`com.example.chantipoint`, version 1 / 1.0.0 et configuration publique hébergée
originale conservés. Le kernel contient la nouvelle initialisation et la composition
normale, sans contrôleur d’activation. Cet APK ne contient pas de moteur ARM64;
ce n’est pas une nouvelle distribution Samsung universelle.

Mise à jour manuelle, en utilisant l’adresse actuelle de `adb devices` :

```powershell
& "$env:LOCALAPPDATA\Android\sdk\platform-tools\adb.exe" -s <adresse-actuelle> install -r "C:\Projects\chantipoint\build\m37\ChantiPoint-developer-debug.apk"
```

Conserver l’installation et ses données si Android refuse cette mise à jour.
Aucune désinstallation, réinitialisation ou nouvelle activation n’est nécessaire.
Après mise à jour, ouvrir l’application, attendre la fin de la vérification, puis
fermer et rouvrir deux fois : le checkpoint vide doit être vérifié automatiquement.
Lors du prochain vrai pointage, vérifier le lieu facultatif, la note et la sortie,
puis la présence du résultat dans l’administration. Ne pas créer de fixtures hébergées.
Cette dernière recette sur le nouvel APK reste manuelle.

Inventaire M3.7 :

```text
docs/android-self-test.md
lib/src/attendance/attendance_operation_coordinator.dart
lib/src/attendance/employee_attendance_workflow.dart
lib/src/ui/employee_attendance_screen.dart
test/active_session_note_integration_test.dart
test/employee_attendance_screen_test.dart
test/employee_receipt_consumption_test.dart
test/employee_startup_test.dart
```

Les tranches M3.3/M3.4/M3.6 ont été conservées et poussées sur
`origin/feature/attendance-live-integration` : `63f96ec` (administration) et
`8d55025` (parcours employé). Aucun APK, build Web, cache ou fichier privé n’entre
dans ces commits. Aucun changement de backend, compte, rôle, gate ou époque.

## Historique M3.3 / M3.4

M3.4 : le développeur a confirmé un cycle réel avec session, note et observations
GPS visibles sur Pages. L'APK préparé ci-dessous simplifie ce parcours; cette
nouvelle version n'est pas installée automatiquement.

## Mise à jour M3.4 (sans désinstallation)

APK : `C:\Projects\chantipoint\build\m34\ChantiPoint-developer-debug.apk`.
SHA-256 : `fbd164ab54413a1febae1e6a4adcf3b97a12bb5172642b87d853314023ad2ccc`.
Utiliser l'adresse actuelle affichée par `adb devices` :

```powershell
& "$env:LOCALAPPDATA\Android\sdk\platform-tools\adb.exe" -s <adresse-actuelle> install -r "C:\Projects\chantipoint\build\m34\ChantiPoint-developer-debug.apk"
```

Même paquet, version et certificat debug; même configuration hébergée, époque,
ancre publique, journal et autorisation native. Aucune réactivation n'est requise
pour la mise à jour de l'installation actuellement activée. Si Android refuse
la mise à jour, conserver l'application et ses données; ne pas désinstaller.

Après un succès vérifié, entrée/sortie consomment automatiquement leur confirmation
via le coordinateur existant. L'exclusion reste active jusqu'à la fin de cette
étape et de la relecture canonique; un délai ou un justificatif invalide ne devient
jamais un succès. Les boutons de vérification restent réservés à la reprise d'une
opération incertaine ou conservée, y compris après redémarrage.

La note utilise un seul champ et **Enregistrer la note**. Le fallback MVP explicite
évite d'ajouter une boucle de sauvegarde/reprise automatique au coordinateur, qui
exige de résoudre une opération incertaine avant un nouvel envoi. Les indications
enregistrement/enregistrée et les erreurs restent visibles. Un champ vidé déclenche
`clear`; les autres textes restent exacts, sans normalisation ni troncature, avec
la limite existante de 1 000 points de code Unicode. Les brouillons survivent aux
rebuilds ordinaires du même workflow/session et aux erreurs transitoires; un
changement d'identité/session retire l'ancien brouillon. À la sortie, le texte
modifié est transmis atomiquement (`clear` si vide, sinon `replace`); sans
modification, la note enregistrée est préservée. Toute note en attente bloque
une sortie concurrente; sa reprise emploie le justificatif et la clé existants.

### Vérification et inventaire M3.4

**226 tests ciblés réussis** : workflow, écran et note, composition réelle avec
HTTP/stockage fictifs, consommation des justificatifs et reprise après erreurs,
coordinateur de notes, reprise d'une note après fermeture de session et liens GPS.
Analyseur sans anomalie; builds Android debug
et Web release réussis. L'APK vérifie le certificat original, le paquet, ARM32,
la nouvelle composition et les valeurs publiques originales; il n'est pas installé.
Le bundle Web statique contient 40 fichiers et respecte les limites Direct Upload.
Les nouveaux parcours restent à confirmer sur le téléphone et dans le navigateur
après mise à jour/publication manuelles. Aucune donnée hébergée n'est utilisée
comme fixture ni modifiée; aucun commit, push, déploiement ou activation M3.4.

Fichiers concernés par M3.4 (les modifications M3.3 préexistantes sont conservées) :

```text
docs/admin-dashboard.md
docs/android-self-test.md
lib/src/admin/admin_browser_stub.dart
lib/src/admin/admin_browser_web.dart
lib/src/admin/admin_map_link.dart
lib/src/admin/admin_session_details.dart
lib/src/attendance/employee_attendance_workflow.dart
lib/src/ui/employee_attendance_screen.dart
test/active_session_note_integration_test.dart
test/admin_map_link_test.dart
test/employee_attendance_screen_test.dart
test/employee_attendance_workflow_test.dart
test/employee_note_ui_test.dart
test/employee_receipt_consumption_test.dart
test/normal_attendance_integration_test.dart
test/support/employee_workflow_fixture.dart
```

M3.3 seulement, toujours présents dans le worktree : `lib/src/admin/admin_app.dart`,
`lib/src/admin/admin_dashboard.dart`, `test/admin_export_dashboard_test.dart`.
Les deux documents et le détail administrateur incluent aussi la tranche M3.3.

## Installation et autorisation M3.3 — historique achevé

Le Redmi A2 du développeur (Android 13, ARM32) a été reconnecté et inspecté.
Le paquet normal `com.example.chantipoint` était absent, même de la liste des
paquets conservés. Le développeur confirme l'avoir désinstallé et confirme que
toutes les opérations étaient acquittées, sans session active ni travail incertain.
L'ancienne autorisation liée à la clé Android de cette installation ne peut pas
être réutilisée : une nouvelle activation certifiée propre est nécessaire.
L'ancien paquet `jamaldemo` et ses données sont conservés.

APK normal M3.3 antérieur, construit avec la configuration publique de développement
déjà approuvée :

```text
C:\Projects\chantipoint\build\m33\ChantiPoint-developer-debug.apk
SHA-256 ae7e8360d3fccb10050ab73e769ff94090ebf8a2724c207ef67e02e418e11f17
```

Vérifiés : signature identique au certificat développeur accepté, paquet normal,
version 1 / 1.0.0, debug, min SDK 24, moteur Flutter ARM32. Le kernel contient
`lib/main.dart` et la composition normale, pas le contrôleur d'activation. URL,
clé publique, époque et ancre P-256 correspondent aux valeurs originales de
`chantipoint-dev`; les options History notes/examen sont activées. Aucun secret
serveur ni clé privée n'est fourni au build. Aucun code Android/employé n'est modifié.

Pour une installation **déjà activée et présente**, utiliser exclusivement une
mise à jour de même paquet/signature, sans désinstallation ni effacement :

```powershell
& "$env:LOCALAPPDATA\Android\sdk\platform-tools\adb.exe" -s <adresse-actuelle> install -r "C:\Projects\chantipoint\build\m33\ChantiPoint-developer-debug.apk"
```

Cela conserve données, journal chiffré, clé d'installation et autorisation native.
En cas d'erreur de signature, de version ou de journal, s'arrêter; ne pas forcer
une désinstallation, réinitialisation ou réactivation pour contourner l'erreur.
Sur ce Redmi, la nouvelle activation a été terminée avec l'outil existant, après
connexion manuelle au compte développeur original. La nouvelle demande a été
comparée au binding original complet et signée avec la même clé opérateur; la
signature a été vérifiée contre l'ancre publique configurée. Les confirmations
de provenance et les octets exacts sont conservés dans les preuves privées.

**Préparation physique réussie** : mise à jour `install -r` vers l'APK normal,
empreinte de l'APK installé vérifiée, requête et approbation native inchangées
octet pour octet, connexion restaurée, vérification existante du journal vide
réussie et bouton **Pointer une entrée activé**. Cela exerce l'autorisation native
avec la nouvelle clé et le contrôle frais gate 2/époque originale. Aucun pointage
ni enregistrement de note n'a été effectué; le téléphone reste prêt pour l'essai.

## Un cycle réel court, effectué par le développeur

1. Activer la localisation Android. Ouvrir ChantiPoint et se connecter avec le
   compte développeur original, qui conserve ses rôles employé et administrateur.
   Dans Mon pointage, actualiser puis terminer la vérification locale demandée
   avant une nouvelle entrée. Si une opération conservée est incertaine, suivre
   sa vérification existante au lieu de créer une autre entrée.
2. À ciel dégagé, autoriser **Position précise / Lorsque l'application est
   utilisée**. Décrire le lieu, par exemple « Essai développeur — extérieur »,
   puis **Pointer une entrée**. Attendre la confirmation et sa finalisation
   automatique. Vérifier qu'une seule session active apparaît et que le champ
   de note est utilisable, sans bouton de vérification dans le parcours normal.
3. Saisir une note normale, par exemple « Vérification de matériel sur place »,
   cliquer **Enregistrer la note**, attendre sa confirmation. Laisser passer
   quelques minutes pour obtenir une durée lisible.
4. **Pointer une sortie** conserve la note, ou enregistre atomiquement le dernier
   texte modifié. Attendre la finalisation automatique. Vérifier la session fermée,
   la note et les horaires dans l'Historique personnel.
5. Ouvrir https://chantipoint-admin.pages.dev/, se connecter comme développeur,
   choisir le mois/année de la session selon **Montréal**, puis **Actualiser**.
   Filtrer le développeur, ouvrir le détail et comparer entrée, sortie, note,
   durée et état d'examen. Après publication autorisée de M3.4, utiliser **Ouvrir
   sur la carte** pour les observations GPS valides et vérifier la précision
   en mètres. Octobre conserve ses trois anciennes sessions; après
   cet essai réel, novembre n'est plus censé être vide si l'essai y est daté.
6. **Exporter Excel** pour le même mois et filtre. Vérifier la nouvelle ligne
   dans Détail des présences et son inclusion dans le récapitulatif. Les sessions
   incomplètes ne contribuent pas aux durées terminées; les passages de mois
   sont répartis par le calcul existant. Aucun parcours GPS n'est exporté.

## Ce que le GPS fait actuellement

L'entrée et la sortie demandent chacune une position ponctuelle au premier plan,
indépendamment l'une de l'autre. L'enregistrement d'une note ne demande pas de GPS.
Une position insuffisante ou indisponible reste honnêtement signalée et peut
conduire à « lieu non vérifié » / examen; elle ne prouve pas une présence précise.
Une configuration de site entreprise absente peut aussi empêcher la classification.
Les premiers essais de ce téléphone avaient une précision insuffisante.

Il n'y a **ni suivi continu en arrière-plan, ni geofencing, ni détection automatique
du départ du chantier, ni notification de sortie ni fermeture automatique** dans
ce parcours. Les champs d'état de surveillance affichés ne prouvent pas que ces
fonctions soient intégrées. Aucun réglage de surveillance ou compte hébergé n'est
modifié pour cet autotest. Le développeur crée lui-même les nouvelles présences;
aucune donnée de démonstration n'est fabriquée par la préparation.
