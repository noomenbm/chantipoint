# ChantiPoint — guide du MVP

M3.9 : la [gestion des employés et des invitations](employee-management.md) est
déployée le 29 novembre 2026 sur `chantipoint-dev` et Pages après approbation de la
migration/Edge Function. Sa recette complète attend une identité pilote autorisée
séparément. Elle conserve les rôles multiples,
protège les administrateurs et garde Microsoft Forms externe. Les constats de
gestion différée dans l’historique M3.2c ci-dessous ne décrivent plus le code M3.9.

## Architecture et périmètre

- Application employé : Flutter Android, en français, avec authentification,
  pointage, notes et historique personnel. Les commandes conservées sur l’appareil,
  leur récupération et l’autorisation native restent dans ce parcours.
- Administration : entrée Flutter Web indépendante `lib/admin_main.dart`, dans
  ce dépôt. Aucun import des implémentations Android de localisation ou de stockage.
- Serveur commun : Supabase Auth, PostgreSQL, RLS et fonctions existantes.
  Les rôles `employee` et `administrator` peuvent coexister sur un même compte.
  Un rôle employé seul ne donne aucun accès au tableau administrateur.
- Horloge métier : `America/Montreal`; les instants UTC restent la référence.
- Hébergement cible : site statique, de préférence Cloudflare Pages Free, avec
  lien depuis `jmservice.ca`. Pas d’intégration WordPress à ce stade.

## Démonstration MVP administrateur — implémentée (M3.2c)

Interface française responsive : connexion courriel/mot de passe, restauration
de session, déconnexion, présences par mois/année et employé, récapitulatifs,
liste des employés et état de leur compte. Les détails affichent lieu,
classification, entrée/sortie, durée, note, état/examen, surveillance déclarée et
observations de localisation déjà enregistrées. Lecture seule; aucun GPS navigateur.

Les lectures Supabase sont limitées à l’entreprise, paginées et soumises aux RLS
existantes. L’autorisation administrateur active est revérifiée avant et après
chaque chargement. Aucun changement de schéma, de droits employés ou de RPC.

Les durées terminées sont réparties selon leur intersection avec le mois civil
montréalais, y compris les nuits, changements d’heure et passages de mois. Les
sessions incomplètes et annulées sont présentées séparément et exclues des heures.
Les calculs conservent les microsecondes; le tableau affiche des minutes tronquées.
Ce sont des **durées de présence**, pas des montants de paie approuvés.

L'export Excel mensuel respecte le filtre employé et réutilise ces calculs :
récapitulatif et détail en français, dates et durées numériques h:mm:ss, notes
traitées comme texte. La correction de styles pour Excel 2016 est implémentée.
Le premier compte développeur administrateur est provisionné; aucun rôle n'est
créé par l'application. Octobre 2026 a été accepté dans Chrome : **3 sessions,
23 minutes, 1 à examiner**; novembre est vide. Les données de développement
restent identifiables et ne sont pas modifiées pour la démonstration.
Voir [validation, limites et déploiement statique](admin-dashboard.md).

Recette manuelle confirmée par le développeur le 27 novembre 2026 : connexion,
navigation, données octobre/novembre, export et déconnexion réussis sur le build
release statique local; classeur corrigé ouvert dans Excel 2016 sans réparation,
avec en-têtes visibles. La démonstration administrateur est acceptée localement;
la publication HTTPS reste une étape distincte non exécutée.

## Différé après la démonstration

- Intégration de l'onboarding : le questionnaire Microsoft Forms de JMService
  reste externe et distinct des comptes ChantiPoint. Aucun formulaire de
  remplacement; un lien pourra être ajouté une fois son URL fournie.
- Invitations et gestion des comptes : provisionnement Supabase assisté par un
  opérateur autorisé pendant le pilote, sans interface CRUD ni API privilégiée.
- Corrections de présence et actions d'approbation/examen : lecture seule pour
  le MVP; les états existants sont affichés sans action de validation.
- Durcissement du déploiement de production. La préparation Pages Free est
  locale; aucune publication, modification DNS, IONOS ou WordPress.

## Encore requis avant la V1 opérationnelle complète

1. Terminer les fonctions Android employé restantes et la récupération après
   interruption, notamment la réservation de sortie orpheline connue.
2. Intégrer et éprouver la détection du départ d'un chantier extérieur,
   les notifications et le monitoring en conditions réelles. Les champs serveur
   et prototypes ne prouvent pas cette intégration; toute fermeture automatique
   reste une décision explicite distincte, jamais une conséquence d'une panne GPS.
3. Tester le parcours intégré employé → serveur → administrateur → export sur
   appareils réels, avec interruptions et changements de permissions.
4. Qualifier sécurité, confidentialité, fiabilité du monitoring, signature et
   diffusion Android, puis déploiement approuvé. La démonstration administrateur
   ne constitue pas une autorisation de surveillance réelle des employés.

La priorité reste un MVP employé/administrateur fonctionnel, sans graphiques,
analyse BI ni élargissement de périmètre.
