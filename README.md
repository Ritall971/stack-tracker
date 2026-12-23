# Stack Tracker

Le site qui dit qui carry vraiment le stack. Chaque joueur note ses stats Valorant après la partie, et le classement de la bande se met à jour pour tout le monde.

**[Ouvrir le site](https://ritall971.github.io/stack-tracker/)** : sans compte, il affiche une démo avec des joueurs d'exemple.

![Page d'accueil avec le classement des joueurs](docs/images/accueil.png)

## Ce qu'on peut faire

- **Classement** : ACS moyen, K/D, victoires et headshots, avec le MVP en tête. Il faut 3 parties pour y prétendre, ou moins tant que personne ne les a jouées.
- **Matchs** : l'historique des parties, avec les stats de chacun.
- **Duel** : deux joueurs face à face, stat par stat.
- **Ligue privée** : on y entre avec un code d'invitation, et seuls ses membres voient les stats.
- **Mises à jour en direct** : un match ajouté apparaît chez les autres sans recharger la page.

![Duel entre deux joueurs](docs/images/duel.png)

## Rejoindre une ligue

1. Ouvre le site, clique sur **Connexion**, puis sur **Créer un compte**. Note bien ton mot de passe : il ne peut pas être récupéré.
2. Choisis ton pseudo. Ton email n'est jamais montré aux autres.
3. Entre le code d'invitation d'un pote, ou crée ta propre ligue.

Après une partie, **un seul joueur ajoute le match**. Les autres ouvrent ce match et cliquent sur **Ajouter mes stats**. Les kills, les morts et l'ACS sont obligatoires. Si un match existe déjà à la même date sur la même map, le site te prévient.

> **ACS** (*Average Combat Score*) : le score de combat moyen par round. Il se trouve dans le tableau des scores, à la fin de la partie.

## Qui peut faire quoi

| Action | Joueur | Auteur du match | Capitaine |
|---|:---:|:---:|:---:|
| Saisir, modifier ou retirer ses propres stats | ✅ | ✅ | ✅ |
| Modifier les stats d'un autre | ❌ | ❌ | ❌ |
| Modifier le résultat, la map ou la date | ❌ | ✅ | ✅ |
| Supprimer un match, avec toutes ses stats | ❌ | ✅ | ✅ |
| Renommer la ligue, changer le code, retirer un joueur | ❌ | ❌ | ✅ |

Le capitaine est le créateur de la ligue. Il peut nommer un autre joueur à sa place. Ces règles sont appliquées par la base de données, pas seulement par la page.

## Installer sa propre version

Il faut un compte [Supabase](https://supabase.com/) et un hébergement de pages statiques, comme GitHub Pages.

1. Crée un projet Supabase.
2. Dans **SQL Editor**, exécute le contenu de [`stack_tracker_supabase.sql`](stack_tracker_supabase.sql).
3. Dans **Authentication > Sign In / Providers**, désactive **Confirm email**, sauf si tu as configuré un service d'envoi d'emails (SMTP).
4. Dans [`index.html`](index.html), remplace l'adresse et la clé de `LEAGUE_CONFIG` par celles de ton projet :

   ```js
   const LEAGUE_CONFIG={url:'https://ton-projet.supabase.co',key:'sb_publishable_...'};
   ```

5. Publie `index.html`.

La clé *publishable* est faite pour être visible : ce sont les règles d'accès de la base qui protègent les données. Ne mets **jamais** de clé `secret` ou `service_role` dans la page.

Pour essayer sans Supabase, laisse `url` et `key` vides et ouvre `index.html` dans un navigateur : la démo enregistre tout sur ton appareil.

## Technique

Une seule page en HTML, CSS et JavaScript, sans framework ni étape de compilation. Supabase gère les comptes, la base Postgres et les mises à jour en direct.

| Fichier | Contenu |
|---|---|
| [`index.html`](index.html) | Tout le site |
| [`stack_tracker_supabase.sql`](stack_tracker_supabase.sql) | Tables et règles d'accès |
| [`docs/design.md`](docs/design.md) | Choix de design |
| [`LISEZ-MOI-Stack-Tracker.txt`](LISEZ-MOI-Stack-Tracker.txt) | Guide en texte simple |

## Limites

- Les stats sont saisies à la main : rien n'est récupéré automatiquement depuis Valorant.
- Il n'y a pas encore de « mot de passe oublié ».

---

Site de fans, sans lien avec Riot Games. Valorant est une marque de Riot Games.
