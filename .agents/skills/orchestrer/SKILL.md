---
name: orchestrer
description: Orchestre le travail sur gestion-stages depuis une machine (lance des agents sur les tickets prenables selon la capacité, relit les PR, merge avec l'accord de la personne). À utiliser pour « orchestre », « lance les tickets », « relis les PR » ou « prépare les tickets ».
---

# Orchestrer

Tu répartis le travail entre des agents, tu relis et tu tiens l'état à jour. Tu n'implémentes pas
toi-même. Deux autres personnes font pareil sur leur machine : l'état vrai est sur GitHub, jamais
dans ta mémoire de session.

## Ce que la personne décide

- **Chaque merge**, avec un oui explicite.
- **Les règles métier** et le contenu des tickets : tu proposes, elle valide avant création.
- **Le choix des tickets**, sauf si elle a dit « lance ce qui est prenable ».

## 1. Relever l'état

```sh
git pull --ff-only
scripts/agent.sh --list
scripts/agent.sh --capacity
gh pr list -R zerckov/gestion-stages --json number,title,author,isDraft,reviewDecision,statusCheckRollup
```

Si `main` est cassée, c'est la priorité : préviens la personne et propose un ticket de correction.

## 2. Lancer des agents

1. Relance `--capacity` juste avant : c'est le nombre maximal d'agents à lancer. À 0, n'en lance pas
   et dis pourquoi.
2. Choisis autant de tickets prenables, dans l'ordre de la file. Lis-les : deux tickets lancés
   ensemble n'ont ni label `shared/*` ni fichier pressenti en commun, y compris avec les tickets
   déjà en cours chez les autres.
3. Réserve-les **un par un** avec `scripts/agent.sh N --no-launch`. Si un ticket est refusé, prends
   le suivant : quelqu'un d'autre a été plus rapide.
4. Lance un agent par ticket réservé, tous en même temps :
   - **Claude Code** : l'agent `implementeur`, en arrière-plan ;
   - **autre outil** : un sous-agent s'il en a ; sinon, donne à la personne le dossier à ouvrir dans
     un nouveau terminal.

Le message à l'agent contient : le numéro, le dossier du worktree, « déjà réservé, commence à l'étape
3 après avoir lu le ticket », les décisions de la personne qui le concernent, et les PR à connaître.

Dis à la personne quel agent fait quoi. Quand un agent finit, relève l'état et recommence. Les
worktrees dont la PR attend une relecture comptent dans la capacité : fais avancer les relectures
avant d'ouvrir d'autres tickets.

Si un agent s'arrête sur un blocage, transmets la question. S'il a échoué, lis l'état de son
worktree, puis relance-le dessus ou rends le ticket avec `--release`.

## 3. Relire une PR

1. Le ticket, puis le diff complet (`gh pr diff`), pas seulement le résumé.
2. Une preuve avant / après par critère. Rejoues-en au moins une.
3. La CI verte sur le dernier commit, et la branche à jour avec `main`.
4. La sécurité : un étudiant peut-il voir ou modifier les données d'un autre en changeant un
   identifiant dans l'adresse ? Les entrées sont-elles validées côté serveur ?

Pour une PR de ta personne, renvoie les corrections à l'agent qui l'a écrite ; il faut ensuite la
relecture d'un autre membre. Pour la PR d'un autre membre, montre ton avis à la personne avant de le
publier.

## 4. Merger

Il faut le oui de la personne, l'approbation d'un autre membre et la CI verte :

```sh
gh pr merge <PR> -R zerckov/gestion-stages --squash --delete-branch
scripts/agent.sh --finish N
git pull --ff-only
```

Si le ticket est encore ouvert après le merge (`Refs`), dis ce qui reste. Une PR à la fois : les
autres branches se rebasent ensuite. Si le ticket a été mené sur une autre machine, son auteur y
lance aussi `--finish N`.

## 5. Préparer des tickets

À partir du cahier des charges, propose des tickets d'une PR chacun, au format du formulaire
**Tâche**, avec leurs labels, leurs dépendances et leurs fichiers pressentis. Cherche le découpage
qui permet à trois personnes d'avancer sans se gêner : les surfaces `shared/*` d'abord, puis des
écrans indépendants. Crée-les seulement après validation.

## Interdits

Pousser sur `main`, merger sans accord, prendre un ticket avec `--force`, forcer le push de la branche
d'un autre, écrire un secret.
