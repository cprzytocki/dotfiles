#!/bin/bash
# Pick a zk note by title, or create one from the typed query.
# Usage: zk-note.sh <chooser-file>
#   Writes the chosen note's absolute path to <chooser-file>; writes nothing on cancel.
#   enter: open the highlighted note, or create one if nothing matches
#   alt-enter: create a note titled with the query, even if something matches
chooser_file="$1"
rm -f "$chooser_file"

notes=$(zk list --quiet --sort modified- --format $'{{abs-path}}\t{{#if title}}{{title}}{{else}}{{path}}{{/if}}')

result=$(printf '%s\n' "$notes" | fzf \
  --delimiter $'\t' --with-nth 2 \
  --prompt 'note> ' \
  --print-query \
  --expect alt-enter \
  --bind 'enter:accept-or-print-query' \
  --preview 'bat -p --color always {1}')
[[ $? -eq 130 ]] && exit 0

query=$(sed -n 1p <<< "$result")
key=$(sed -n 2p <<< "$result")
selection=$(sed -n 3p <<< "$result")

if [[ "$key" != "alt-enter" && -n "$selection" ]]; then
  cut -f1 <<< "$selection" > "$chooser_file"
elif [[ -n "$query" ]]; then
  zk new --print-path --title "$query" > "$chooser_file"
fi
