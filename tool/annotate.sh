#!/bin/sh
# Zet het einde van een log als melding bij de controle in de pull request.
printf '::error title=%s::' "$1"
grep -vE '^\s*$' "$1" | tail -c 3500 | sed 's/%/%25/g' | tr '\r' ' ' | sed ':a;N;$!ba;s/\n/%0A/g'
echo
