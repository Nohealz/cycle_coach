#!/usr/bin/env bash
# Publish only the generated data. Never check out or run files from the feed branch.
set -euo pipefail
blob=$(git hash-object -w --stdin)
ref=refs/heads/ios-updates
remote=$(git ls-remote --heads origin "$ref")
parents=()
if [[ -n "$remote" ]]; then
  git fetch --depth=1 origin "$ref"
  parents=(-p FETCH_HEAD)
  if [[ "$(git ls-tree -r --name-only FETCH_HEAD)" != "updates/ios.json" ]]; then
    echo "::error::Unexpected files on the ios-updates branch"
    exit 1
  fi
  if [[ "$(git rev-parse FETCH_HEAD:updates/ios.json)" == "$blob" ]]; then
    echo 'TestFlight availability is unchanged'
    exit 0
  fi
fi
export GIT_INDEX_FILE="$RUNNER_TEMP/feed-index"
git update-index --add --cacheinfo "100644,$blob,updates/ios.json"
tree=$(git write-tree)
commit=$(git -c user.name='github-actions[bot]' \
  -c user.email='41898282+github-actions[bot]@users.noreply.github.com' \
  commit-tree "$tree" "${parents[@]}" -m 'Sync available Cycle Coach TestFlight build [skip ci]')
git push origin "$commit:$ref"
