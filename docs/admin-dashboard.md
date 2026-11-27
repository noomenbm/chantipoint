# Administration Web — M3.1

Entrée distincte : `lib/admin_main.dart`. Le point d’entrée Android `lib/main.dart`
et ses implémentations de pointage/localisation/journal ne sont pas modifiés.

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

La configuration publique déjà revue pour le bêta peut aussi être utilisée :

```powershell
flutter run -d chrome -t lib/admin_main.dart --web-port=7357 --dart-define-from-file="E:\ChantiPointReviews\client-beta-jamal-20261025\private\main.private.json"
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

## Premier administrateur : étape opérateur distincte

L’application ne crée ni utilisateur ni rôle. S’il n’existe pas d’administrateur,
la recette hébergée attend l’autorisation explicite de l’opérateur :

1. Vérifier l’identité Auth confirmée, le profil et l’entreprise JMService exacts.
2. Pour un profil existant actif dans cette entreprise, l’action minimale est
   **une affectation active `administrator`**, après contrôle d’absence de doublon.
   Le rôle employé existant peut être conservé. Si aucun profil approuvé n’existe,
   son provisionnement doit également être autorisé séparément.
3. Répéter d’abord dans une transaction annulée, puis valider seulement après
   approbation. Aucun mot de passe, identifiant opérateur ou secret serveur ne
   doit entrer dans le navigateur ou les fichiers versionnés.
4. Se connecter via l’interface, choisir un mois contenant les sessions existantes
   (notamment octobre 2026), vérifier récapitulatif, note et localisations, puis
   déconnexion/reconnexion. Vérifier aussi le refus d’un compte employé seul.

## Vérifications ciblées et build

```powershell
flutter analyze --no-pub
flutter test --no-pub --concurrency=1 test/admin_configuration_test.dart test/admin_monthly_totals_test.dart test/admin_repository_test.dart test/admin_dashboard_test.dart
flutter build web --release --target lib/admin_main.dart --dart-define-from-file="C:\chemin-prive\admin.public-config.json"
flutter build apk --debug --target lib/main.dart --no-pub
```

Le build statique produit `build/web`. Pour un aperçu sans mode développement :
`python -m http.server 7357 --directory build/web --bind 127.0.0.1`.
Publication et configuration de Cloudflare Pages restent une étape approuvée
ultérieure; utiliser le même build Flutter Web, sans serveur applicatif ni WordPress.

Limites M3.1 : liste employés en lecture seule, aucune correction de pointage,
invitation ou export; données rafraîchies à la demande, pas de suivi en temps réel.
Pas d’accès administrateur fictif de secours dans le produit.

## Validation de cette tranche — 27 novembre 2026

- Analyseur : aucune anomalie. **26 tests ciblés réussis**, calculs, configuration,
  requêtes REST, droits administrateur/double rôle, refus employé, isolation
  interentreprises, pagination, changement de session et parcours responsive.
- Build Web release administrateur et compilation Android debug du point
  d’entrée employé vérifiés. Aucun APK n’est installé par cette validation.
- Sur ce poste, le pont socket de `flutter test` échoue avant le chargement des
  tests (`SocketException 10057`). Les quatre mêmes fichiers ont été compilés par
  `flutter build bundle` dans un point d’entrée ignoré sous `.dart_tool`, puis
  exécutés par `flutter_tester` avec `FLUTTER_TEST=true`, assertions et assets
  activés. La sortie complète confirme `+26: All tests passed!`.
- Les lectures anonymes réelles des profils, sessions et localisations sont
  refusées par le serveur (`42501`). Aucun droit n’a été élargi.
- Le contrôle du nombre d’administrateurs hébergés n’a pas abouti : transport
  CLI indisponible et connexion PostgreSQL refusée localement (`10013`). Ne pas
  interpréter cet échec comme une preuve qu’aucun administrateur n’existe.
  La recette des données réelles nécessite encore une connexion administrateur
  approuvée; ne pas présenter les tests HTTP simulés comme une telle recette.
- Aucun navigateur automatisable n’est disponible dans cette session. Les
  parcours responsive ont été contrôlés par les tests de widgets.

Inventaire exact de M3.1 :

```text
lib/admin_main.dart
lib/src/admin/admin_app.dart
lib/src/admin/admin_dashboard.dart
lib/src/admin/admin_models.dart
lib/src/admin/admin_repository.dart
lib/src/admin/admin_session_details.dart
lib/src/admin/supabase_admin_repository.dart
test/admin_configuration_test.dart
test/admin_dashboard_test.dart
test/admin_monthly_totals_test.dart
test/admin_repository_test.dart
test/support/admin_fixture.dart
docs/admin-dashboard.md
docs/product-blueprint.md
web/index.html
```
