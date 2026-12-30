#!/bin/bash
# Puts the pictures, the film and the notes on a branch of their own.
set -eu
cd out
# GitHub takes files up to 100 MB
if [ -f film.mov ] && [ "$(stat -f %z film.mov)" -gt 90000000 ]; then
  avconvert --preset Preset1280x720 --source film.mov --output film-small.mov && rm film.mov
fi
git init -q -b "$BRANCH"
git config user.name "github-actions[bot]"
git config user.email "41898282+github-actions[bot]@users.noreply.github.com"
git add -A
git commit -q -m "Results of run $GITHUB_RUN_NUMBER"
git push -q --force "https://x-access-token:$TOKEN@github.com/$GITHUB_REPOSITORY.git" "$BRANCH"
