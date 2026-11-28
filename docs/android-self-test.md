# Autotest Android → administration — M3.3 / M3.4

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
