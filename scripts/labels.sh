#!/usr/bin/env bash
# Crée ou met à jour les labels de CONTRIBUTING.md §2. Relançable sans risque : n'en supprime aucun.
set -euo pipefail
REPO="${GS_REPO:-zerckov/gestion-stages}"
while IFS='|' read -r name color desc; do
  [ -n "$name" ] || continue
  gh label create "$name" -R "$REPO" --color "$color" --description "$desc" --force </dev/null
done <<'L'
type/feat|1D76DB|Nouvelle fonctionnalité
type/fix|D73A4A|Correction de bug
type/refactor|5319E7|Restructuration sans changement de comportement
type/chore|BFD4F2|Outillage, dépendances, configuration
type/docs|0075CA|Documentation seule
type/test|C2E0C6|Tests seuls
zone/backend|0E8A16|src/main/java
zone/pages|0E8A16|src/main/resources/templates et static
zone/outillage|0E8A16|scripts, CI, configuration
zone/docs|0E8A16|Documentation et conventions
shared/modele|B60205|Entités JPA — un ticket à la fois
shared/config|B60205|pom.xml, application.properties — un ticket à la fois
shared/securite|B60205|Configuration Spring Security — un ticket à la fois
shared/gabarit|B60205|Mise en page et menu communs — un ticket à la fois
statut/pret|0E8A16|Critères écrits, peut démarrer
statut/en-cours|1D76DB|Pris par une personne ou son agent
statut/bloque|E11D21|En attente d'une décision
file/1|EDEDED|Position 1 dans la file
file/2|EDEDED|Position 2 dans la file
file/3|EDEDED|Position 3 dans la file
file/4|EDEDED|Position 4 dans la file
file/5|EDEDED|Position 5 dans la file
file/6|EDEDED|Position 6 dans la file
file/7|EDEDED|Position 7 dans la file
file/8|EDEDED|Position 8 dans la file
file/9|EDEDED|Position 9 dans la file
agent|7057FF|Code écrit par un agent
parent|3E4B9E|Regroupe des sous-tickets
L
