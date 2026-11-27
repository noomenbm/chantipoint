# ChantiPoint — guide du MVP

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

## M3.1 — première tranche administrateur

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
Les calculs conservent les microsecondes; l’affichage tronque à la minute.
Ce sont des **durées de présence**, pas des montants de paie approuvés.

L’interface utilise les données autorisées du serveur; les données fictives sont
réservées aux tests. Un compte administrateur provisionné par un opérateur reste
nécessaire à la recette avec les données hébergées. Aucun rôle n’est créé par M3.1.
Voir [lancement et recette](admin-dashboard.md).

## Prochaines tranches

1. Provisionnement administrateur explicitement approuvé et recette du premier
   accès réel; export Excel `.xlsx` utilisant les mêmes règles de calcul.
2. Invitations et gestion des comptes, puis corrections auditées et examen des
   anomalies par l’administrateur.
3. **Exigence V1 : détection du départ d’un chantier extérieur, notification et
   examen administrateur.** Intégrer et éprouver le monitoring Android en conditions
   réelles; la disponibilité de champs serveur ou d’un ancien prototype ne vaut
   pas intégration. Les règles de fermeture automatique doivent être décidées
   explicitement et distinctement de la détection et de la notification.
4. Qualification finale : récupération après interruption (dont la réservation
   de sortie orpheline connue), sécurité/confidentialité, appareils Android réels,
   fiabilité du monitoring, signature de diffusion et déploiement statique approuvé.

La priorité reste un MVP employé/administrateur fonctionnel, sans graphiques,
analyse BI ni élargissement de périmètre.
