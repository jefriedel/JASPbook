#!/usr/bin/env bash
# Convert a chapter — or RE-convert it after changing the converter — and carry the change
# into any sections already adopted from it (3-way merge, so my edits are kept).
# Use this instead of tex_to_qmd.sh once a chapter has adopted sections.
# Usage (from repo root): .qmd_translation/rebuild_chapter.sh chapter01_whystats

set -euo pipefail

name="$1"
here="$(dirname "$0")"

# keep the current base so we can merge old base -> new base into my files
old=""
if [ -d "qmd/.sections/$name" ]; then
  old="$(mktemp -d)"
  cp -R "qmd/.sections/$name" "$old/"
fi

"$here/tex_to_qmd.sh" "$name"

[ -z "$old" ] && { echo "First conversion of $name — nothing to merge."; exit 0; }

clean=0; conflicted=0; same=0
while IFS= read -r mine; do
  key="$(sed -n '1s/^<!-- upstream: \(.*\) -->$/\1/p' "$mine")"
  [ "${key%%/*}" = "$name" ] || continue

  base="$old/$key.qmd"
  new="qmd/.sections/$key.qmd"
  if [ ! -f "$new" ]; then echo "  GONE after conversion: $key (used by $mine) — check by hand"; continue; fi
  if [ ! -f "$base" ]; then echo "  no previous base for $key ($mine) — skipped"; continue; fi

  # same marker line on all three versions, so it never counts as a change
  { head -n 1 "$mine"; cat "$base"; } > "$old/b.qmd"
  { head -n 1 "$mine"; cat "$new"; }  > "$old/t.qmd"
  if cmp -s "$old/b.qmd" "$old/t.qmd"; then same=$((same + 1)); continue; fi

  rc=0
  git merge-file --diff3 -L mine -L old-base -L new-base "$mine" "$old/b.qmd" "$old/t.qmd" || rc=$?
  if [ "$rc" -eq 0 ]; then echo "  updated:  $mine"; clean=$((clean + 1))
  elif [ "$rc" -gt 0 ]; then echo "  CONFLICT: $mine"; conflicted=$((conflicted + 1))
  else echo "  ERROR merging $mine" >&2; exit 1; fi
done < <(find qmd/_sections -name '*.qmd' 2>/dev/null)

rm -rf "$old"
echo "Done: $clean updated, $conflicted with conflicts, $same unchanged."
[ "$conflicted" -gt 0 ] && echo "Fix conflict markers (search for <<<<<<<) before committing."
exit 0
