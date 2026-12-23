# Stack Tracker : direction de design

**But** : après une session, les potes ouvrent le site pour voir qui a carry et se chambrer.

**Approche retenue** : la bande alignée comme à la sélection des agents, hauteur proportionnelle à l'ACS moyen.
Écartées : peaufiner l'ancien tableau de bord (reste anonyme) ; un journal de matchs en premier (le classement passe après).

**Règles**
- Une couleur fixe par joueur, partout (classement, matchs, duel).
- Vert = victoire, rouge = défaite, jaune = MVP et action principale.
- Ambiance e-sport : fond nuit #0D1124, couleurs vives des joueurs en dégradé, angles coupés, titres penchés en Saira (largeur variable).
- Texte de 14 px minimum. Navigation en bas sur téléphone.
- L'ajout d'un match s'ouvre à part et la saisie n'est jamais perdue.
- Le mouvement montre un changement (entrée, dépassement, nouveau MVP, duel) et disparaît si l'appareil demande moins d'animations.
- Les données et le schéma Supabase ne changent pas.
