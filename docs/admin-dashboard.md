# Administration Web — MVP démo

**M3.9 — gestion des employés déployée le 29 novembre 2026 :** ajout et
invitation privée sans SMTP, nom/numéro modifiables, désactivation/réactivation
confirmées et comptes administrateurs protégés. La huitième migration et l’Edge
Function sont déployées sur `chantipoint-dev` après approbation. Le tableau existant,
Excel et ses autorisations restent conservés. Voir
[procédure, limites et recette](employee-management.md). Les mentions de gestion
différée ci-dessous décrivent les jalons précédents.

Entrée distincte : `lib/admin_main.dart`. Le point d’entrée Android `lib/main.dart`
et ses implémentations de pointage/localisation/journal ne sont pas modifiés.

Socle M3.1/M3.1.1 accepté dans Chrome : octobre 2026, **3 sessions terminées,
23 minutes affichées, 1 à examiner**; novembre, zéro session. Le commit local
`9c660ee` conserve la correction de pagination UUID explicitement ascendante.

Implémenté : authentification administrateur, annuaire en lecture seule, présences
mensuelles, détails/notes/états et export Excel. M3.2a et sa correction Excel sont
conservés par le commit local `b32ba5f`; aucun push ni déploiement.

Différé : onboarding intégré, invitations/gestion de comptes, corrections et
approbations, durcissement de production. Microsoft Forms reste externe; aucune
URL n'est inventée. Le pilote conserve le provisionnement Supabase assisté par
un opérateur autorisé. Les fonctions Android restantes, le monitoring de chantier,
les tests intégrés employé/administrateur et la qualification sécurité/confidentialité
restent nécessaires avant la V1 complète : voir [périmètre](product-blueprint.md).

## M3.6 — retour d’onglet et sélection du texte

Le remplacement visuel restant est reproduit par le cycle Flutter : chaque
`resumed` appelle `revalidateOnResume()`, puis `checkingSession` masquait encore
le tableau conservé par M3.3 derrière un écran de chargement complet. Aucun appel
de rechargement du document n’est ajouté; aucun abandon d’onglet Chrome n’a été
constaté par une recette automatisée.

Le retour d’onglet conserve désormais la vue en cache avec une fine barre de
vérification. Pendant cette vérification, pointeur, focus et sélection sont
bloqués et l’ancien repository est immédiatement invalide. Ce cache ne constitue
pas une autorisation : `state.user` reste absent jusqu’à la nouvelle validation.
Les événements Auth de connexion/changement d’identité masquent le cache; échec,
révocation ou déconnexion le retirent. Un changement de profil, entreprise ou
rôles invalide aussi la vue entre deux frames. Les réponses et exports de l’ancien
accès sont rejetés. Les données déjà chargées ne sont pas relues à chaque retour;
les lectures interrompues peuvent reprendre sous le nouvel accès.

La continuité est une option de l’administrateur uniquement; le comportement
Android par défaut et les rafraîchissements Supabase restent inchangés.
`SelectionArea` rend le contenu du tableau sélectionnable; les `SelectableText`
existants conservent la sélection des notes, détails et coordonnées. Aucun moteur
HTML alternatif ni adaptation d’extension de capture n’est introduit.

Fichiers M3.6 : `lib/src/admin/admin_app.dart`,
`lib/src/admin/admin_dashboard.dart`, `lib/src/auth/auth_controller.dart`,
`test/admin_export_dashboard_test.dart`, `test/admin_web_ux_test.dart`,
`test/auth_controller_test.dart`, ce document. Les changements M3.3/M3.4 en
attente sont conservés.

Validation : **110 tests ciblés réussis**, dont cinq tests UX couvrant retours
répétés, défilement/détail/filtres, événements Auth, changement d’entreprise entre
frames et copie réelle vers le presse-papiers en test de widgets. Analyseur Flutter
complet et dernière analyse des fichiers modifiés : aucune anomalie. Les tests
existants de repository, autorisation, export Excel et liens GPS passent.
Build Web release réussi; 40 fichiers, ressources Flutter locales et configuration
publique attendue vérifiées, aucun fichier privé ou secret privilégié détecté.
La recette Chrome reste manuelle; aucun déploiement n’a été exécuté.

Recette Chrome après mise à jour : choisir un mois et un employé, ouvrir un détail,
défiler, puis changer d’onglet et revenir plusieurs fois. La même vue et le même
défilement doivent rester en place, sans nouvelles lectures de présences/GPS
après un chargement terminé. Sélectionner/copier un nom dans le tableau, puis une
note et des coordonnées dans le détail. Vérifier filtres, navigation, export,
lien cartographique et déconnexion. Les requêtes d’autorisation restent normales.
Un vrai rechargement du document se distingue par une nouvelle requête Document
dans DevTools; aucune recette Chrome automatisée n’est revendiquée.

Le build reste celui de la commande publique ci-dessous : `build/web`, avec
CanvasKit et polices locaux (`--no-web-resources-cdn`). Pour cette livraison
JavaScript, `--no-wasm-dry-run` évite le contrôle de compatibilité Wasm optionnel.
Ne publier que ce dossier, sans configuration privée. Construction puis publication
manuelle avec le projet Pages existant :

```powershell
flutter build web --release --no-pub --target lib/admin_main.dart --no-web-resources-cdn --no-wasm-dry-run --dart-define-from-file="$env:TEMP\ChantiPointM31\admin.public-config.json"
npx wrangler pages deploy build/web --project-name=chantipoint-admin --branch=main
```

La branche de production `main` est confirmée par les métadonnées Pages existantes.
L’option `--branch` doit correspondre à cette branche; ne pas
utiliser automatiquement la branche Git de travail pour une publication de
production. Référence : [Direct Upload avec Wrangler](https://developers.cloudflare.com/pages/get-started/direct-upload/).
Aucun déploiement ni push n’est exécuté par M3.6.

## GPS dans les détails

M3.4 : chaque observation GPS valide du détail propose **Ouvrir sur la carte**.
Le helper `admin_map_link.dart` valide les deux coordonnées finies et leurs bornes,
puis construit un lien [OpenStreetMap](https://wiki.openstreetmap.org/wiki/Browsing#Other_URL_tricks)
avec marqueur et centre au point enregistré. Les nombres restent affichés avec
leur précision stockée, ainsi que la précision annoncée en mètres. Les points
absents/invalides n'ont pas de lien; une précision inconnue reste signalée.
Seul le clic ouvre un nouvel onglet, sans opener ni referrer; aucune carte, requête
au fournisseur ou géolocalisation navigateur n'est déclenchée au chargement.
Aucune clé API, SDK cartographique, trace ou coordonnée n'est ajoutée à Excel.

Pour publier M3.4 après validation, reconstruire `lib/admin_main.dart` avec la
commande publique existante, puis téléverser uniquement `build/web` dans un
nouveau déploiement Direct Upload du projet Pages existant. La préparation ne
publie rien et conserve le correctif de focus M3.3 déjà présent dans le worktree.

## Export Excel

Dans **Présences**, choisir mois, année et employé, puis **Exporter Excel**.
Le navigateur télécharge `ChantiPoint-presences-AAAA-MM.xlsx`. L'export relit
toutes les pages avec les droits Supabase courants; il ne dépend pas du nombre
de lignes visibles. Une erreur ou une session invalidée empêche le téléchargement.

- **Récapitulatif** : entreprise, période, filtre, résultats par employé et TOTAL.
- **Détail des présences** : heures de Montréal, décalages UTC, durée affectée au
  mois, classification, chantier, note, état et examen. Aucun parcours GPS,
  aucune coordonnée, aucun identifiant technique ni courriel dans le classeur.
- Comptes et minutes affichées : cellules numériques entières. Durées exactes :
  fractions de jour Excel au format `[h]:mm:ss`; les minutes affichées utilisent
  la même troncature après totalisation que le tableau de bord. Le détail affiche
  seulement la durée h:mm:ss, sans colonne de minutes tronquées par session.
  L'affichage arrondit à la seconde; les valeurs numériques gardent leur précision.
- Dates : cellules date/heure locales. Les colonnes de décalage UTC distinguent
  les deux occurrences de l'heure répétée au changement d'heure. Le calcul reste
  celui de `AdminMonth.contribution` et `AttendanceTotals`, en temps UTC écoulé.
- Sessions incomplètes et annulées : identifiées et exclues des durées; les
  compteurs séparés restent visibles. Un mois vide produit un classeur valide.
- Tous les textes, y compris noms, descriptions et notes commençant par `=`,
  `+`, `-` ou `@`, sont des cellules de texte explicites. Aucune formule,
  macro, connexion externe ou promotion automatique d'un texte en formule.

Bibliothèque libre : `excel` 4.0.6, licence MIT; téléchargement par Blob et
lien navigateur, via les bindings officiels `web` 1.1.1. Aucun service payant,
aucune clé privilégiée. Les fichiers exportés sont ensuite sous la responsabilité
de l'administrateur qui les télécharge.

## Conservation des filtres

M3.3 : le code ne recharge pas le document à la prise de focus. La cause reproduite
est la reconstruction Flutter : chaque `resumed` déclenchait `checkingSession`,
retirait le tableau, changeait sa clé (`_revision` et état Auth), puis relançait
les lectures mensuelles à son remontage. Cela se produit aussi en release.

La correction conserve le tableau monté, masqué et sans focus pendant la
revalidation. Son ancien accès est immédiatement invalide; une confirmation du
même profil/entreprise/rôles renouvelle le repository sans relire les données
déjà chargées. Page, détail et filtres restent sélectionnés. Échec, déconnexion,
perte du rôle ou changement de périmètre retirent les anciennes données; toute
réponse en attente de l'ancien accès est écartée. Une lecture interrompue peut
reprendre avec le nouvel accès. Les vérifications Auth, rafraîchissements de jeton,
RLS et contrôles avant/après les lectures et exports restent inchangés.

Une brève vérification d'accès reste normale au retour. **Actualiser** permet de
voir les nouvelles présences du téléphone; l'export relit les données autorisées.
La correction M3.3 n'est pas redéployée automatiquement sur Pages.

Sans navigateur automatisable, aucun rechargement documentaire ou abandon d'onglet
par Chrome n'a été observé directement. Pour distinguer un autre cas : DevTools →
Network, activer Preserve log, basculer d'onglet; une nouvelle requête Document
signale un vrai chargement, tandis que les seules requêtes Auth indiquent la
revalidation. Ne pas partager jetons ou réponses réseau. Aucun contournement de
gestion mémoire Chrome n'est ajouté. Référence : [cycle Flutter](https://api.flutter.dev/flutter/dart-ui/AppLifecycleState.html).

Validation M3.3 : **44 tests ciblés réussis**, analyseur sans anomalie, build Web
release réussi; tests de conservation de détail/filtres, revalidation obligatoire,
échec/retrait du rôle, changement d'entreprise, réponses tardives et refus entre
deux frames. La correction n'a pas été recettée dans un navigateur automatisé.
Le site Pages déjà déployé reste inchangé. Pour produire de nouvelles présences
réelles depuis le téléphone préparé : [autotest Android → administrateur](android-self-test.md).

`sessionStorage` conserve seulement année, mois, identifiant du filtre employé
et empreinte de son propriétaire entreprise/profil. Aucun nom, courriel,
pointage, mot de passe ou jeton n'est ajouté à ce stockage. La session Auth
existante conserve son fonctionnement. Déconnexion : suppression de la sélection;
changement de compte/entreprise : abandon de l'ancienne sélection. Le filtre
employé est aussi revérifié contre l'annuaire autorisé après chaque lecture.
Le stockage est limité à l'onglet et à l'origine (même URL/port); il survit au
rechargement. S'il est interdit par le navigateur, seul un repli en mémoire est
possible. La revalidation de sécurité au retour au premier plan reste active.

## Recette manuelle M3.2a

1. Redémarrer Flutter (`R` majuscule); si les nouveaux packages ne sont pas
   reconnus, arrêter puis relancer avec la commande ci-dessous.
2. Choisir octobre 2026 et tous les employés. Exporter et ouvrir le `.xlsx` :
   deux feuilles, TOTAL = 3 terminées, 23 minutes affichées, 1 à examiner.
3. Filtrer un employé et exporter : les deux feuilles doivent respecter ce filtre.
   Choisir novembre : classeur valide, compteurs zéro, message de période vide.
4. Choisir octobre et un employé; passer à Employés puis Présences, changer
   d'onglet navigateur puis revenir, et recharger la page. Vérifier la sélection.
   Se déconnecter, puis vérifier l'absence de sélection héritée lors d'une
   nouvelle connexion ou d'un changement de compte.

## Lancer localement dans Chrome

Dans un fichier JSON externe au dépôt, fournir uniquement l’URL du projet et sa
clé **publique** (publishable ou ancienne clé `anon`) :

```json
{
  "SUPABASE_URL": "https://<projet>.supabase.co",
  "SUPABASE_PUBLISHABLE_KEY": "<cle-publique>"
}
```

```powershell
flutter run -d chrome -t lib/admin_main.dart --web-port=7357 --dart-define-from-file="C:\chemin-prive\admin.public-config.json"
```

Sur le poste de développement, la copie limitée aux deux valeurs publiques est :

```powershell
flutter run -d chrome -t lib/admin_main.dart --web-port=7357 --dart-define-from-file="$env:TEMP\ChantiPointM31\admin.public-config.json"
```

Se connecter avec un compte ayant un profil actif et un rôle `administrator`
actif dans l’entreprise active. Un compte cumulant `employee` et `administrator`
est accepté. Un compte employé seul reçoit un refus, sans requête de données
administrateur. Une session Supabase normale est restaurée au rechargement;
le retour au premier plan revalide les droits. Déconnexion et changement de compte
retirent les vues et invalident leurs réponses en cours.

Les sessions sont sélectionnées par **chevauchement** du mois, pas seulement par
date d’entrée. Les bornes sont des minuits de Montréal convertis en UTC. Les
totaux, calculés sans arrondis intermédiaires, ne comprennent ni sessions ouvertes
ni sessions annulées. Les observations affichées proviennent du serveur;
`raw_metadata`, événements complets et clés d’idempotence ne sont pas demandés.
Les erreurs d’accès ou de schéma ne sont jamais transformées en liste vide.

Le premier administrateur développeur est déjà provisionné. L'application ne crée
ni utilisateur ni rôle; le provisionnement de futurs comptes reste une opération
Supabase distincte et explicitement autorisée.

## Vérifications ciblées et build

```powershell
flutter analyze --no-pub
flutter test --no-pub test/admin_excel_test.dart test/admin_preferences_test.dart test/admin_export_dashboard_test.dart test/admin_monthly_totals_test.dart test/admin_repository_test.dart test/admin_dashboard_test.dart
flutter build web --release --no-pub --target lib/admin_main.dart --no-web-resources-cdn --dart-define-from-file="C:\chemin-prive\admin.public-config.json"
flutter build apk --debug --target lib/main.dart --no-pub
```

Le build statique produit `build/web`. Pour un aperçu sans mode développement :
`python -m http.server 7357 --directory build/web --bind 127.0.0.1`.
Publication et configuration de Cloudflare Pages restent une étape approuvée
ultérieure; utiliser le même build Flutter Web, sans serveur applicatif ni WordPress.

## Cloudflare Pages Free — Direct Upload préparé, non exécuté

Construire avec **uniquement** les deux valeurs publiques du JSON décrit plus
haut; ne pas utiliser une configuration opérateur ou Android complète :

```powershell
flutter build web --release --no-pub --target lib/admin_main.dart --no-web-resources-cdn --dart-define-from-file="$env:TEMP\ChantiPointM31\admin.public-config.json"
python -m http.server 7360 --directory build/web --bind 127.0.0.1
```

La commande utilise la copie publique existante sur ce poste; ailleurs, remplacer
le chemin par un JSON externe contenant seulement URL et clé publique. Les
variables Cloudflare ne modifient pas un bundle déjà compilé : reconstruire si
ces valeurs changent. Tout `dart-define` doit être considéré comme public.

Après autorisation de publication :

1. Dans Cloudflare, **Workers & Pages → Create application → Get started →
   Drag and drop your files**, choisir un nom de projet Pages (sans formule payante).
2. Téléverser uniquement `build/web`, avec `index.html` à la racine, puis
   **Deploy site**. Ne jamais téléverser le dépôt, les configurations privées,
   sauvegardes, requêtes/signatures d'activation ou classeurs téléchargés.
3. Utiliser l'URL HTTPS `https://<nom-attribué>.pages.dev/`. Aucun domaine
   personnalisé, DNS, WordPress ou IONOS n'est requis pour cette démonstration.
   Pour une mise à jour : **Create a new deployment**, puis le nouveau `build/web`.

Le dépôt n'a besoin ni de serveur, de Pages Functions, de `_worker.js`, de
`wrangler.toml`, ni de règle `_redirects` : entrée à la racine et repli SPA Pages
par défaut tant qu'aucun `404.html` racine n'est ajouté. Aucun cache personnalisé
ni politique CSP supplémentaire n'est introduit dans ce jalon. Le téléversement
glisser-déposer accepte 1 000 fichiers, chacun au plus 25 Mio; le build est contrôlé
contre ces limites. Un projet Direct Upload ne se convertit pas ensuite en
intégration Git. Sources : [Direct Upload](https://developers.cloudflare.com/pages/get-started/direct-upload/),
[comportement SPA](https://developers.cloudflare.com/pages/configuration/serving-pages/).

La page statique et la clé publique sont accessibles à tous; les données restent
protégées par Supabase Auth, les contrôles de rôle et les RLS existants. Aucune clé
service-role/secret ne doit entrer dans le bundle. Le déploiement ne demande ni
migration, ni changement de rôle, de gate, d'époque ou de backend.

**Supabase Auth** : le parcours actuel utilise `signInWithPassword` sans lien
magique, OAuth ou redirection, puis une déconnexion existante. Aucun changement
Site URL/Redirect URLs n'est nécessaire pour cette connexion. Lorsqu'une URL
définitive sera choisie et qu'un parcours par courriel sera réellement activé,
revoir Auth → URL Configuration : Site URL est le retour par défaut des courriels;
autoriser seulement les destinations exactes nécessaires. Préserver les retours
Android existants et éviter les jokers globaux. Aucun réglage Auth n'est modifié
ici. Source : [Supabase Redirect URLs](https://supabase.com/docs/guides/auth/redirect-urls).

**Dernière recette manuelle release** : ouvrir `http://localhost:7360/`, se
connecter avec le compte développeur administrateur, naviguer Employés/Présences,
ouvrir un détail, vérifier octobre **3 / 23 / 1** puis novembre vide; exporter
les deux mois et un filtre employé, ouvrir dans Excel 2016 sans réparation ni
titres invisibles, puis se déconnecter et vérifier le retour à la connexion.
Répéter brièvement sur l'URL HTTPS après publication autorisée.

## Vérification M3.2c — 27 novembre 2026

- **55 tests administrateur ciblés réussis**, analyseur sans anomalie, nouveau
  build Web release réussi. Aucun changement de code après le commit `b32ba5f`.
- Bundle final : **40 fichiers**, plus gros fichier **7 284 602 octets**; limites
  Direct Upload respectées. Inspection : configuration attendue publique seulement,
  aucun JWT privilégié, clé privée/secret détecté ou fichier privé dans les assets.
  Les RLS, rôles, RPC, comptes et données hébergées ne sont pas modifiés.
- Serveur statique local : HTTP 200 pour index, bootstrap, application JavaScript,
  CanvasKit WASM et manifeste de polices, avec types de contenu appropriés.
- Chrome hébergé précédemment accepté : octobre **3 / 23 / 1**, novembre vide.
  Les classeurs corrigés passent le validateur Office2016 (voir ci-dessous).
  Le développeur confirme le 27 novembre 2026 que **toute la recette release sur
  http://localhost:7360/ réussit** : connexion, navigation Employés/Présences,
  octobre **3 / 23 / 1**, novembre vide, téléchargement Excel et déconnexion.
  Il confirme aussi l'ouverture du classeur corrigé dans **Excel 2016 sans
  réparation, avec les en-têtes visibles**. Ce sont des confirmations manuelles,
  distinctes des tests automatisés et du validateur OOXML.
- Aucun obstacle technique identifié à l'hébergement statique; choix de l'URL
  et autorisation de publier restent à obtenir. Aucun
  déploiement, push, ressource payante, changement DNS ou configuration Auth.

Limites M3.1 : liste employés en lecture seule, aucune correction de pointage,
invitation; export Excel disponible depuis M3.2a; données rafraîchies à la demande, pas de suivi en temps réel.
Pas d’accès administrateur fictif de secours dans le produit.

## Vérification M3.2a — 27 novembre 2026

- **53 tests ciblés réussis** : classeur, textes non exécutables, mois vide,
  filtre employé, plus de 200 lignes, découpage mensuel, DST, pagination et
  contrôle d'accès existants, action d'export, invalidation pendant export,
  restauration après recréation/focus, navigation et suppression à la déconnexion.
- `flutter analyze --no-pub` : aucune anomalie.
- Build Web release administrateur et Android debug employé réussis. Aucun APK
  installé; aucun fichier Android/employé modifié.
- Trois classeurs générés par le code de production depuis les réponses REST
  réelles conservées : octobre, novembre et filtre employé. Lecture indépendante
  avec `openpyxl` : deux feuilles valides, types date/nombre/durée corrects,
  octobre **3 / 23 / 1**, novembre **0 / 0 / 0**, aucune formule, macro ou liaison
  externe. Il s'agit des réponses conservées, pas d'une nouvelle recette Auth.
- Aucun navigateur automatisable disponible. Le clic/téléchargement réel dans
  Chrome et la conservation après rechargement restent à confirmer par la recette
  manuelle ci-dessus; les parcours correspondants passent en tests de widgets.
- Aucun déploiement, push ou changement de données hébergées. Seul le socle
  M3.1.1 vérifié est commité localement; M3.2a reste à examiner dans le worktree.

## Compatibilité Excel 2016 — M3.2a.1

Le téléchargement fourni pour diagnostic avait déjà été réparé et enregistré par
Microsoft Excel : texte d'en-tête blanc, mais aucun fond. L'échantillon conservé
avant réparation reproduit deux défauts de sérialisation de `excel` 4.0.6 :

- Le fond `152D3A`, fourni sans préfixe alpha `FF`, produit une référence à un
  remplissage absent : `fills count="3"`, deux éléments et un `fillId="2"`.
- La police blanche en gras est écrite avec `color` avant `b`; le validateur
  Microsoft Open XML SDK rejette cet ordre dans `xl/styles.xml`.

Correction minimale : en-têtes noirs en gras, sans couleur ni fond explicites.
Les formats numériques de dates et durées sont conservés. Le détail utilise
désormais h:mm:ss pour éviter la confusion liée aux minutes tronquées par ligne.
Les calculs, notes, données hébergées et filtres du tableau de bord restent inchangés.

Validation ciblée : **22 tests réussis**, analyseur sans anomalie et build Web
release réussi. Trois classeurs générés par l'exporteur corrigé depuis les réponses
REST réelles conservées (octobre, novembre, filtre employé) passent le validateur
**Microsoft Open XML SDK 2.20, cible Office2016 : zéro erreur**. Contrôles distincts
des références de styles et comparaison des cellules : octobre **3 / 23 / 1**,
novembre **0 / 0 / 0**, dates, durées précises, notes et états conservés. Le filtre
est aussi couvert par un test avec deux employés. Un parseur générique seul ne
constitue pas une validation de compatibilité Excel.

Pour régénérer : redémarrer Flutter avec `R` majuscule, sélectionner octobre 2026
et **Exporter Excel**. Vérifier dans Excel 2016 l'absence de réparation, les titres
noirs visibles et les deux feuilles françaises. L'ouverture finale dans Excel
2016 a été confirmée par le développeur le 27 novembre 2026 : aucune réparation
et en-têtes visibles. Le validateur ne remplace pas ce test manuel.
Les valeurs de notes de développement sont conservées; leur remplacement relève
d'une étape distincte autorisée ultérieurement.

Fichiers concernés par cette correction uniquement : `lib/src/admin/admin_excel.dart`,
`test/admin_excel_test.dart`, `pubspec.yaml`, `pubspec.lock`, ce document. Les dépendances
directes de test `archive` et `xml` utilisent les versions déjà présentes dans le
verrouillage, pour contrôler le XML réellement écrit.

## Inventaire exact des fichiers M3.2a

```text
docs/admin-dashboard.md
lib/src/admin/admin_app.dart
lib/src/admin/admin_browser.dart
lib/src/admin/admin_browser_stub.dart
lib/src/admin/admin_browser_web.dart
lib/src/admin/admin_dashboard.dart
lib/src/admin/admin_excel.dart
lib/src/admin/admin_preferences.dart
pubspec.lock
pubspec.yaml
test/admin_excel_test.dart
test/admin_export_dashboard_test.dart
test/admin_preferences_test.dart
```
