# Travailler à trois sur gestion-stages

## En bref

```sh
git pull --ff-only
scripts/agent.sh --list
```

Puis, dans une session de ton agent ouverte à la racine du dépôt :

- **« quels tickets sont prenables ? »** : la liste à jour, avec ce que les autres ont déjà pris ;
- **« implémente le ticket 12 »** : un agent mène ce ticket jusqu'à la PR ;
- **« orchestre »** : ton orchestrateur lance plusieurs tickets en parallèle, autant que ta machine
  le permet, puis relit les PR.

## Installation, une fois par machine

1. Git, Java 17, [Docker](https://docs.docker.com/get-docker/) et [GitHub CLI](https://cli.github.com).
2. `gh auth login`, avec un compte qui a le droit d'écrire sur le dépôt.
3. Sous Windows : lancer les scripts depuis **Git Bash**.

MySQL n'a pas besoin d'être installé : les scripts le lancent dans Docker, sur le port 3307.

## 1. Les règles

1. **Personne ne pousse sur `main`.** Tout passe par un ticket, une branche et une PR.
2. **Un ticket = une branche = une PR = un sujet.** Au-delà d'environ 400 lignes, on découpe.
3. **Une autre personne de l'équipe relit** avant le merge, et la CI est verte.
4. **Squash merge**, puis suppression de la branche.
5. **Aucun nouveau secret dans le dépôt** : il est public.
6. La personne qui a lancé un agent répond de sa PR.

## 2. Les tickets et leurs labels

Un ticket utilise le formulaire **Tâche** : objectif, fichiers pressentis, hors périmètre, critères
d'acceptation, vérifications. Il reçoit `statut/pret` quand son contenu est validé par l'équipe ;
sans ce label, aucun agent ne peut le prendre.

| Famille | Labels |
|---|---|
| `type/` | `feat`, `fix`, `refactor`, `chore`, `docs`, `test` (un seul) |
| `zone/` | `backend`, `pages`, `outillage`, `docs` |
| `shared/` | `modele`, `config`, `securite`, `gabarit` (§3) |
| `statut/` | `pret`, `en-cours`, `bloque` |
| `file/1` à `file/9` | Ordre conseillé |
| — | `parent` (regroupe des sous-tickets), `agent` (code écrit par un agent) |

Si un ticket en attend un autre, on l'indique avec la relation « bloqué par » de GitHub : il ne
devient prenable qu'une fois l'autre fermé.

`scripts/labels.sh` recrée les labels.

## 3. Ce qui ne se fait pas en parallèle

Certains fichiers sont touchés par beaucoup de tickets. Un ticket qui les modifie porte le label
correspondant, et **un seul ticket en cours à la fois** par label. Les scripts refusent le second.

| Label | Fichiers |
|---|---|
| `shared/modele` | Entités JPA : Hibernate en déduit les tables |
| `shared/config` | `pom.xml`, `application.properties` |
| `shared/securite` | Configuration de Spring Security : connexion, rôles, accès aux pages |
| `shared/gabarit` | Mise en page et menu communs des pages Thymeleaf |

Deux tickets qui annoncent le même fichier se suivent aussi, même sans label commun. Le plus simple
est de créer les entités principales dans un premier ticket, puis de répartir les écrans.

## 4. Prendre, rendre, terminer

```sh
scripts/agent.sh 12               # réserve, prépare le dossier, ouvre claude dedans
scripts/agent.sh 12 --no-launch   # sans ouvrir claude (autre agent, ou travail à la main)
scripts/agent.sh --release 12     # rend le ticket
scripts/agent.sh --finish 12      # après le merge : libère et nettoie
```

GitHub n'accepte qu'une réservation par ticket : si deux personnes le prennent en même temps, une
seule l'obtient. Le ticket passe `statut/en-cours` et est assigné à cette personne. On ne reprend un
ticket déjà pris qu'après en avoir parlé avec elle.

## 5. Un dossier, une base et un port par ticket

Chaque ticket vit dans `.worktrees/<numéro>-<intention>/`, avec sa base MySQL et son port. Le dossier
principal reste sur `main`.

```sh
scripts/wt.sh ls            # tickets ouverts sur cette machine
scripts/wt.sh info 12       # dossier, branche, base, adresse
scripts/wt.sh run 12        # http://localhost:8112
scripts/wt.sh test 12
```

`scripts/agent.sh --capacity` dit combien d'agents la machine peut encore lancer : 2 cœurs et 1,5 Go
de mémoire libre par agent. Pour fixer toi-même le maximum : `GS_MAX_AGENTS=3`.

## 6. Commits, branches et PR

- Branche : `<type>/<numéro>-<intention>`, créée par le script.
- Commit et titre de PR : `type(zone): impératif`, par exemple `feat(pages): ajoute la liste des offres`.
- PR en brouillon d'abord, prête quand les vérifications passent.
- `Closes #12` si tous les critères sont livrés, `Refs #12` sinon.
- Retard sur `main` : `git rebase origin/main`, puis `git push --force-with-lease` sur sa propre branche.

**Preuves.** Pour chaque critère, la PR montre l'état avant, l'action et l'état après : test rouge puis
vert, réponse d'une page, résultat SQL ou capture d'écran. « Testé, ça marche » n'est pas une preuve.

## 7. Relire

Le relecteur lit le ticket, puis le diff, et rejoue au moins une preuve. Il préfixe ses remarques :
`[bloquant]`, `[suggestion]` ou `[détail]`. Une PR sans preuve, ou qui sort du ticket sans
l'expliquer, est refusée.
