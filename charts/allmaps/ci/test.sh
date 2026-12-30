#!/usr/bin/env bash
# Checks the chart as ci/values.yaml installs it, in the current kubectl context.
# shellcheck disable=SC2154 # the loop below assigns $editor, $rest and the others
set -euo pipefail
cd "$(dirname "$0")"

trap 'kill $(jobs -p) 2>/dev/null || true' EXIT
port=18080
for s in editor viewer rest annotations live tileserver; do
  kubectl port-forward "svc/allmaps-$s" "$port:80" >/dev/null &
  declare "$s=localhost:$port"
  port=$((port + 1))
done
for s in editor viewer rest annotations live tileserver; do
  curl -fsS --retry 30 --retry-delay 1 --retry-all-errors -o /dev/null "${!s}/" 2>/dev/null
  echo "ok: $s answers"
done

check() { # what, wanted, got
  if [[ "$2" != "$3" ]]; then echo "FAILED: $1: wanted $2, got $3" >&2; exit 1; fi
  echo "ok: $1"
}
status() { curl -s -o /dev/null -w '%{http_code}' "$@"; }

location=$(curl -s -o /dev/null -w '%{redirect_url}' "$rest/login/github?returnTo=http://allmaps-editor.default.svc/")
case "$location" in
  https://github.com/login/oauth/authorize*redirect_uri=http%3A%2F%2Fallmaps-rest.default.svc%2Fauth%2Fcallback%2Fgithub*) echo "ok: signing in goes to GitHub" ;;
  *) echo "FAILED: signing in goes to '$location'" >&2; exit 1 ;;
esac

post=(-X POST -H 'content-type: application/json' --data @map.json)
check "Live refuses a map without the token" 401 "$(status "${post[@]}" "$live/maps")"
saved=$(curl -fsS "${post[@]}" -H 'authorization: Bearer ci-only-live-token' "$live/maps")
map=$(tr -d ' \n' <<<"$saved" | sed -nE 's/.*"mapIds":\["([0-9a-f]{16})".*/\1/p')
[[ -n "$map" ]] || { echo "FAILED: Live gave no map id: $saved" >&2; exit 1; }
echo "ok: Live takes a map with the token"

# Live writes to the maps table a few seconds after an edit.
for _ in $(seq 30); do [[ "$(status "$annotations/maps/$map")" == 200 ]] && break; sleep 1; done
annotation=$(curl -fsS "$annotations/maps/$map")
grep -qE "\"id\": *\"http://allmaps-annotations.default.svc/maps/$map\"" <<<"$annotation" ||
  { echo "FAILED: Annotations does not use its public address: $annotation" >&2; exit 1; }
echo "ok: Annotations serves the map under its public address"

# The Tile Server reads annotations over the public addresses, so this fails if a pod cannot
# reach them.
check "the Tile Server finds the map" 200 "$(status "$tileserver/maps/$map/tiles.json")"
