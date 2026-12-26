# gestion-stages

Application de gestion des stages : Spring Boot 4, Java 17, Thymeleaf, Spring Security, JPA, MySQL.
Trois personnes y travaillent, chacune avec ses agents, sur sa machine.

## Avant de travailler

- « Ticket N » ou `#N` désigne l'issue N de `zerckov/gestion-stages`.
- Les règles sont dans [CONTRIBUTING.md](CONTRIBUTING.md) : un ticket = une branche = un dossier = une PR.
  Personne ne pousse sur `main`.
- Au début d'une session : `git pull --ff-only` sur `main`.

## Quelle procédure suivre

| Demande | À suivre |
|---|---|
| « Quels tickets sont prenables ? » | `scripts/agent.sh --list`, rendre la sortie telle quelle |
| « Implémente le ticket 12 » | [implementer-ticket](.agents/skills/implementer-ticket/SKILL.md) |
| « Orchestre », « lance les tickets », « relis les PR » | [orchestrer](.agents/skills/orchestrer/SKILL.md) |

Les skills se modifient dans `.agents/skills/`. Ceux de `.claude/skills/` ne font qu'y renvoyer.

## Commandes

Pour un ticket, passe par `scripts/wt.sh` : il fournit la base et le port du ticket.

```sh
scripts/wt.sh test 12                     # tests
scripts/wt.sh run 12                      # application
scripts/wt.sh sql 12 "SHOW TABLES"        # base du ticket
```
