# Gestion des employés et invitations — M3.9

**Déployé le 29 novembre 2026 après approbation explicite** sur `chantipoint-dev`
et [l’administration Pages](https://chantipoint-admin.pages.dev/), branche de
production `main`. La huitième migration `20261129000100` est appliquée;
`employee-management` est active et le Web utilise
`EMPLOYEE_MANAGEMENT_ENABLED=true`. Les sept migrations précédentes, comptes,
rôles, présences, notes, GPS, RLS, gate 2 et epoch original sont conservés.

Les contrôles hébergés confirment CORS limité au domaine Pages, refus des jetons
absents/invalides, RPC réservé au service et protection des deux administrateurs.
Les sources Edge téléchargées et les assets servis correspondent à cette version.
La recette visuelle connectée reste à confirmer par l’opérateur; aucune invitation
ni aucun compte de test n’a été créé. La recette complète d’invitation exige une
identité pilote explicitement autorisée séparément.

## Utilisation

Dans **Employés**, l’administrateur peut ajouter un nom, un courriel et un numéro
facultatif; préparer et copier un lien privé; modifier le nom/numéro; désactiver
ou réactiver après confirmation. Le courriel de connexion reste affiché mais
non modifiable : son changement et sa vérification sont un parcours distinct,
hors M3.9. Les comptes portant un rôle administrateur actif sont protégés contre
toutes ces modifications, même s’il existe d’autres administrateurs.

Le destinataire ouvre le lien, choisit/confirme son mot de passe, puis se connecte
dans l’APK pilote Android normal. L’interface demande au moins 12 caractères;
la politique Supabase Auth existante reste aussi applicable. Une installation
Android reste liée à son employé selon M3.8 : ne pas effacer ses données pour
changer de compte. M3.9 ne nécessite pas de nouvel APK; le parcours pilote
[M3.8](pilot-installation.md) utilise le même backend et l’epoch existant.
Microsoft Forms reste entièrement externe; aucune URL ou
intégration de formulaire n’est ajoutée.

Les états sont **Invité**, **Actif**, **Désactivé**. Réactiver un compte dont
l’invitation n’est pas terminée le laisse **Invité**, sans accès au pointage.
Une désactivation ne retire pas les rôles et ne supprime aucune présence/note;
une session serveur active interdit la désactivation. L’administrateur doit
aussi demander la synchronisation de tout travail encore conservé sur le
téléphone. Aucune session n’est fermée automatiquement.

## Autorisation et reprise

L’Edge Function `employee-management` vérifie chaque Bearer auprès d’Auth
`GET /auth/v1/user`. La fonction SQL `employee_management` est exécutable
uniquement par `service_role`; elle dérive l’entreprise de l’identité vérifiée,
revérifie profil/rôle administrateur et entreprise actifs, et verrouille les
profils concernés. Le navigateur ne choisit ni entreprise, ni identité acteur,
ni rôles. Les permissions SELECT/RLS et RPC de présence existants restent intacts.

Une réservation privée préalloue les UUID Auth/profil et lie un seul courriel
normalisé à cette opération. Auth Admin `createUser` crée cette identité précise,
sans mot de passe transmis à l’employé et sans confirmation automatique. Un
marqueur dans **app_metadata**, non modifiable par l’utilisateur, prouve l’origine
de cette création. Un compte Auth préexistant sans cette réservation n’est jamais
adopté. Profil invité, rôle `employee` unique et audit sont créés atomiquement.

La génération du lien utilise l’API officielle Auth Admin `generateLink`, sans
envoi de courriel/SMTP. Type `invite` initialement, puis `recovery` uniquement si
Auth a déjà confirmé ce même compte mais que son profil reste invité. Aucune
réinitialisation d’un compte actif ou administrateur n’est exposée.

Le lien porte un ticket de génération et le `hashed_token` Auth dans le fragment
URL, sans courriel ni mot de passe. Le fragment n’est pas envoyé à Pages et est
retiré de l’historique avant l’initialisation Auth. Le parcours public utilise
un **SupabaseClient séparé, en mémoire**, et conserve la session administrateur
existante. Après vérification OTP, le serveur vérifie le ticket, l’identité et
l’entreprise **avant** le changement de mot de passe. L’activation exige ensuite
la confirmation Auth et une empreinte du hash de mot de passe différente de
celle relevée à l’émission. La seule confirmation du courriel ne suffit pas.

Les liens ne sont ni journalisés ni stockés en base/localStorage/sessionStorage.
Ils restent uniquement en mémoire dans la vue Employés; les revérifications du
même administrateur et de la même entreprise ne les effacent pas (M3.9a).
**Masquer le lien**, quitter cette vue, se déconnecter ou perdre/changer l’accès
efface le lien. Une nouvelle émission/renouvellement retire le lien précédent
dès la tentative, car une réponse incertaine peut déjà avoir invalidé son ticket.
La copie exige toujours un clic explicite et un accès courant vérifié.
Le presse-papiers et le partage manuel relèvent de
l’administrateur. Ne pas joindre de lien, capture de requête ou mot de passe aux
rapports de test. Les audits existants reçoivent les actions de gestion, sans
credential, courriel, mot de passe ni contenu du profil.

La durée OTP Supabase reste applicable; un ticket d’activation non terminé a
aussi une limite de 24 h. **Renouveler le lien** invalide le ticket ChantiPoint
précédent, y compris une ancienne session de vérification. Une émission interrompue
reste bloquée pendant au plus 90 secondes, puis peut être renouvelée. Une reprise
après création Auth retrouve uniquement l’UUID réservé. Si une erreur survient
avant le profil, réutiliser **Ajouter un employé avec les mêmes informations**
pour terminer cette réservation; ne pas créer/supprimer un autre compte.

Les modifications/statuts utilisent une clé de requête et l’audit pour rendre
une même tentative idempotente, même après une action ultérieure. Le formulaire
conserve sa tentative exacte après une réponse incertaine. Annuler/actualiser
relit l’état réel avant une nouvelle intention; modifier un profil utilise aussi
sa version `updated_at`. Les réponses d’un ancien accès ne sont pas affichées.

## Procédure de déploiement — approbation requise

Le déploiement initial M3.9 est terminé. Les étapes ci-dessous conservent sa
procédure; ne pas réappliquer une migration déjà enregistrée.

1. Vérifier le lien CLI vers **chantipoint-dev**, les sept migrations existantes,
   gate 2 et l’epoch original. Examiner
   `supabase/migrations/20261129000100_employee_management.sql` : une table privée,
   extension des actions d’audit, index d’idempotence et RPC service-only. Aucun
   changement de présence ou de RLS. L’approbation doit couvrir cette huitième
   migration et la fonction privilégiée; ne pas appliquer automatiquement.
2. Après approbation, vérifier que le dry-run ne propose que cette migration,
   puis l’appliquer selon la procédure de sauvegarde/déploiement existante :

   ```powershell
   supabase db push --linked --dry-run --skip-vault
   supabase db push --linked --skip-vault
   ```

3. Préparer hors Git un fichier d’environnement de fonction :

   ```text
   EMPLOYEE_INVITATION_URL=https://chantipoint-admin.pages.dev/
   EMPLOYEE_MANAGEMENT_ORIGINS=https://chantipoint-admin.pages.dev
   ```

   Pour les tests locaux, ajouter l’origine locale exacte, sans slash final,
   séparée par une virgule. Ne pas accepter `*` ni une URL de redirection fournie
   par le navigateur. Les variables Supabase URL/service-role sont fournies par
   l’environnement Edge. **Ne jamais les recopier dans les defines Flutter**.

   ```powershell
   supabase secrets set --env-file <fichier-externe-approuvé>
   supabase functions deploy employee-management --project-ref <projet-vérifié> --use-api
   ```

   `verify_jwt = false` dans la configuration de CETTE fonction est intentionnel :
   son handler vérifie chaque jeton via Auth, puis le RPC service-only vérifie les
   droits actuels en base. Ce paramètre ne rend aucune action anonyme. Déployer
   ensemble le handler et ces gardes; ne pas remplacer ces vérifications par un
   simple décodage de JWT. CORS ne constitue pas une autorisation.
4. Ajouter l’URL HTTPS exacte à la liste **Auth Redirect URLs** pour les métadonnées
   de génération de lien. Le parcours utilise directement le hash OTP, pas une
   redirection vers une URL fournie par l’utilisateur. Aucun changement du Site
   URL, des modèles d’email ou de SMTP n’est indispensable à ce parcours; ne pas
   modifier inutilement une configuration existante. Un lien expiré nécessite
   simplement une nouvelle émission pour le profil toujours invité.
5. Construire le Web avec seulement la configuration publique existante. Le
   fichier local `.dart_tool/m39-admin.public.json` préparé sur ce poste contient
   uniquement URL et clé publique. Il est exclu de Git.

   ```powershell
   flutter run -d chrome --target lib/admin_main.dart --dart-define-from-file=.dart_tool/m39-admin.public.json --dart-define=EMPLOYEE_MANAGEMENT_ENABLED=true
   flutter build web --release --no-pub --target lib/admin_main.dart --no-web-resources-cdn --no-wasm-dry-run --dart-define-from-file=.dart_tool/m39-admin.public.json --dart-define=EMPLOYEE_MANAGEMENT_ENABLED=true
   npx wrangler pages deploy build/web --project-name=chantipoint-admin --branch=main
   ```

   Publier seulement `build/web`, jamais le dépôt, les sources de fonction ou un
   fichier privé. Les ressources Flutter sont locales; `_headers` interdit le
   referrer. Sans `EMPLOYEE_MANAGEMENT_ENABLED=true`, l’annuaire existant reste
   en lecture seule. Ce drapeau ne donne aucun droit serveur.

## Recette et limites

Validation du 29 novembre 2026 : **111 tests Flutter ciblés**, **19 tests du
handler Edge** et **50 vérifications SQL locales** réussis. Analyseur Flutter :
aucune anomalie. Point d’entrée Edge vérifié par Deno. Build Web release réussi,
41 fichiers statiques contrôlés, ressources Flutter locales et configuration
publique originale; aucun fichier privé, source SQL/fonction, JWT service-role
ou matériel de signature privé dans les assets publiables. Le cluster local de
validation a été arrêté en conservant ses fixtures. Ces résultats locaux précèdent
le déploiement décrit ci-dessus. Lors du déploiement, **52 tests Flutter ciblés**
(gestion, invitation, Excel, export et cartes) et **19 tests Edge** ont été
relancés avec succès; le Web release a été reconstruit et ses assets contrôlés.

Tests contrôlés, aucun compte hébergé utilisé comme fixture : repository et UI
français, copie explicite, comptes protégés, confirmations/reprises, invalidation
d’accès, SDK OTP/changement de mot de passe isolé de la session administrateur;
régressions tableau/Excel/Auth. Le handler Fetch est testé avec de fausses réponses
Auth officielles et vérifié par Deno. Le SQL est exécuté dans un cluster PostgreSQL
local isolé, avec un schéma Auth fictif : isolation, concurrence de réservation,
reprise, expiration, activation, statut et historique, audits et ACL. Les sept
migrations précédentes et leurs RPC sont conservés; aucun ancien fichier SQL
de migration n’est édité.

Ces tests ne constituent **pas** une recette de l’Auth hébergé. Après approbation
du déploiement, une recette opérateur avec un employé pilote explicitement
autorisé devra vérifier : créer, copier/partager, ouvrir en navigation privée,
choisir le mot de passe, se connecter sur son Android, pointer normalement,
vérifier History/tableau/Excel; désactiver seulement sans session/travail en attente,
constater le refus d’accès puis réactiver. Vérifier aussi un lien expiré/remplacé.
Ne pas utiliser Jamel ou le compte développeur comme fixture de mutation.

Les changements de courriel, suppressions de comptes, rôles administrateurs,
invitations d’Auth préexistants non gérés et corrections de présence ne sont pas
exposés. Une réservation incohérente ou un conflit d’identité reste bloqué pour
examen opérateur, sans suppression ni adoption automatique.

Références : [Auth Admin generateLink](https://supabase.com/docs/reference/javascript/auth-admin-generatelink),
[Auth Admin createUser](https://supabase.com/docs/reference/javascript/auth-admin-createuser),
[validation Auth getUser](https://supabase.com/docs/reference/javascript/auth-getuser),
[OTP Flutter](https://supabase.com/docs/reference/dart/auth-verifyotp).
