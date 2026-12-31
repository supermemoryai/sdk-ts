set -euo pipefail

version=$(jq -er '.version' package.json)
cli_tree=351f615f1ab6d4605889c08ccf51533526f54ffa
sdk_src=2f2153e3da57726e9a2a08435f0ef882e0af426d

fail() {
  echo "::error::$1" >&2
  exit 1
}

check_registry() {
  local registry latest
  registry=$(curl -fsS --retry 3 https://registry.npmjs.org/supermemory)
  latest=$(jq -er '."dist-tags".latest' <<<"$registry")
  if jq -e --arg v "$version" '.versions[$v]' <<<"$registry" >/dev/null; then
    jq -e --arg v "$version" --arg tree "$cli_tree" \
      '.versions[$v].supermemoryCliTree == $tree' <<<"$registry" >/dev/null ||
      fail "$version is taken by another release. Do not reuse it."
    [ "$latest" = "$version" ] || fail "Local is published but not latest. Not moving any tags."
    echo "Local $version already published."
    exit 0
  fi
  [ "$latest" = 5.1.8 ] || fail "npm latest changed; not moving any tags."
}

case "$1" in
  check)
    if [ "$GITHUB_EVENT_NAME" = schedule ] && [ "$(date -u +%Y%m%d)" -gt 20270107 ]; then exit 0; fi
    [ "$GITHUB_REF" = refs/heads/main ] || fail "Run the Local release from main."
    [ "${TAG:-latest}" = latest ] || fail "Local is a stable release."
    check_registry
    [ "$(git rev-parse HEAD:src)" = "$sdk_src" ] || fail "SDK source differs from 5.1.8."
    sha=$(gh api 'repos/supermemoryai/mono/commits?sha=main&path=apps/cli/release.json&per_page=1' --jq '.[0].sha // empty')
    if [ -z "$sha" ]; then
      echo "Waiting for the CLI release manifest on mono main."
      exit 0
    fi
    [[ "$sha" =~ ^[0-9a-f]{40}$ ]] || fail "Invalid mono commit."
    printf 'mono_sha=%s\nversion=%s\ntag=latest\npublish=true\n' "$sha" "$version" >> "$GITHUB_OUTPUT"
    ;;
  verify)
    jq -e --arg v "$version" --arg tree "$cli_tree" \
      '.version == $v and .cliTree == $tree' ../mono/apps/cli/release.json >/dev/null ||
      fail "Unexpected CLI release manifest."
    tree=$(git -C ../mono ls-tree HEAD:apps/cli | grep -v $'\trelease.json$' | git -C ../mono mktree)
    [ "$tree" = "$cli_tree" ] || fail "Merged CLI does not match the approved tree."
    npm pkg set "supermemoryCliTree=$tree"
    ;;
  publish)
    tarball=$(npm pack --silent)
    tar -xOf "$tarball" package/package.json | jq -e --arg v "$version" --arg tree "$cli_tree" \
      '.name == "supermemory" and .version == $v and .supermemoryCliTree == $tree' >/dev/null
    tmp=$(mktemp -d)
    trap 'rm -rf "$tmp"' EXIT
    baseline=$(npm pack supermemory@5.1.8 --ignore-scripts --pack-destination "$tmp" --silent)
    mkdir "$tmp/old" "$tmp/new"
    tar -xzf "$tmp/$baseline" -C "$tmp/old"
    tar -xzf "$tarball" -C "$tmp/new"
    for dir in "$tmp/old" "$tmp/new"; do
      jq -S 'del(.version,.supermemoryCliTree)' "$dir/package/package.json" > "$dir/metadata"
      rm "$dir/package/package.json" "$dir/package/bin/cli.mjs"
    done
    diff -qr "$tmp/old" "$tmp/new" || fail "Unexpected SDK payload changes since 5.1.8."
    check_registry
    npm publish "$tarball" --tag latest
    ;;
  *) fail "Unknown Local release step." ;;
esac
