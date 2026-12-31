#!/bin/bash
# usage: essai.sh fournisseur modele [adresse]
export LANG=en_US.UTF-8
D=io.github.mickadoua.reformule
defaults write $D provider "$1"; defaults write $D "$1Model" "$2"; defaults write $D mode proofread
if [ -n "$3" ]; then defaults write $D "$1Address" "$3"; else defaults delete $D "$1Address" 2>/dev/null; fi
for i in ${N:-1}; do
  pbcopy < essai/texte.txt
  echo "--- $1 $2 $3 (essai $i)"
  /usr/bin/time -p ${APP:-build/Reformule.app}/Contents/MacOS/Reformule --pasteboard 2>&1 | grep -v -e user -e sys
  pbpaste
done
