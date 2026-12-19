#!/usr/bin/env bash
set +e
set -uo pipefail

BASE="https://cheburcheck.ru/api/v1"
TOKEN="${CHEBURCHECK_TOKEN:-}"
WEBHOOK="${CHEBURCHECK_WEBHOOK_URL:-}"
TARGETS="${CHEBURCHECK_TARGETS:-}"
LOG_HOSTS="${CHEBURCHECK_LOG_HOSTS:-}"
STATE_DIR="${CHEBURCHECK_STATE_DIR:-/var/lib/cheburcheck-monitor}"
STATE_FILE="$STATE_DIR/state.json"

TARGETS="${TARGETS//,/ }"
LOG_HOSTS="${LOG_HOSTS//,/ }"

mkdir -p "$STATE_DIR"
chmod 700 "$STATE_DIR" 2>/dev/null || true

NOW_EPOCH=$(date +%s)
NOW_ISO=$(date -u +%FT%TZ)

OLD='{}'
if [ -s "$STATE_FILE" ]; then
  OLD=$(cat "$STATE_FILE" 2>/dev/null) || OLD='{}'
fi
OLD_CHECKS=$(jq -c '.checks // {}' <<<"$OLD" 2>/dev/null) || OLD_CHECKS='{}'
OLD_LOGS=$(jq -c '.logs // {}' <<<"$OLD" 2>/dev/null) || OLD_LOGS='{}'
NEW_CHECKS='{}'
NEW_LOGS='{}'

if [ -z "$TOKEN" ] || [ "$TOKEN" = "REPLACE_ME" ]; then
  echo "CHEBURCHECK_TOKEN is not configured" >&2
  exit 1
fi

notify() {
  if [ -z "$WEBHOOK" ] || [ "$WEBHOOK" = "REPLACE_ME" ]; then
    echo "webhook not configured: $1" >&2
    return 0
  fi
  jq -n --arg content "$1" '{content:$content}' |
    curl -fsS --max-time 15 -H 'Content-Type: application/json' --data-binary @- "$WEBHOOK" >/dev/null ||
    echo "webhook post failed" >&2
}

for target in $TARGETS; do
  ips=$(getent ahostsv4 "$target" 2>/dev/null | awk '{print $1}' | sort -u)
  if [ -z "$ips" ]; then
    echo "no IPv4 for $target" >&2
    continue
  fi

  for ip in $ips; do
    echo "probing $ip ($target)" >&2

    id=$(curl -fsS --max-time 20 --get --data-urlencode "target=$ip" "$BASE/check" 2>/dev/null |
      jq -r '.id // empty' 2>/dev/null)
    if [ -z "$id" ]; then
      echo "no probe id for $ip" >&2
      continue
    fi

    if ! results=$(curl -fsS --max-time 120 -H "Authorization: Bearer $TOKEN" "$BASE/probe/$id" |
      awk '/^event: result/{getline; sub(/^data: ?/,""); sub(/\r$/,""); print}' |
      jq -s '.' 2>/dev/null); then
      echo "probe failed for $ip" >&2
      continue
    fi
    bad=$(jq -c '[.[] | .verdicts[]? | select(. == "tspu_block" or . == "sni_block" or . == "dns_spoofing" or . == "cdn_block")] | unique' <<<"$results" 2>/dev/null)
    bad=${bad:-[]}

    obj=$(jq -n --arg domain "$target" --argjson bad "$bad" '{domain:$domain,bad:$bad}')
    old=$(jq -c --arg ip "$ip" '.[$ip] // {}' <<<"$OLD_CHECKS" 2>/dev/null) || old='{}'
    old_bad=$(jq -c '.bad // [] | sort' <<<"$old" 2>/dev/null) || old_bad='[]'
    old_alert=$(jq -r '.last_alert // 0' <<<"$old" 2>/dev/null) || old_alert=0
    new_bad=$(jq -c '.bad | sort' <<<"$obj" 2>/dev/null) || new_bad='[]'
    last_alert="$old_alert"

    if [ "$bad" != "[]" ]; then
      if [ "$old_bad" != "$new_bad" ] || [ $((NOW_EPOCH - old_alert)) -ge 3600 ]; then
        notify "🚨 **Cheburcheck block**
target: \`$ip\` ($target)
verdicts: \`$(jq -r 'join(", ")' <<<"$bad")\`
time: $NOW_ISO"
        last_alert="$NOW_EPOCH"
      fi
    elif [ "$old_bad" != "[]" ]; then
      notify "✅ **Cheburcheck recovered**
target: \`$ip\` ($target)
time: $NOW_ISO"
      last_alert="$NOW_EPOCH"
    fi

    obj=$(jq -c --argjson last_alert "$last_alert" '. + {last_alert:$last_alert}' <<<"$obj")
    NEW_CHECKS=$(jq -c --arg ip "$ip" --argjson obj "$obj" '. + {($ip):$obj}' <<<"$NEW_CHECKS")
  done
done

for host in $LOG_HOSTS; do
  echo "auditing $host" >&2
  remote_cmd="journalctl -u remnawave-node-supervisor --since '-10min' --no-pager -o cat | grep -Ei 'accepted (tcp|udp)[^ ]*(\.ru:|(^|[^[:alnum:]])(yandex|yastatic|ya-content|vk|userapi|alfabank|sberbank|sber|ozon|wildberries|tbank|tinkoff|vtb|network-lc|p-on|sendsay|rutor|rublacklist|jivo|carrotquest|2gis|avito|rutube|dzen|kinopoisk|megafon|mts|beeline|tele2|yota)([^[:alnum:]]|$))' || true"
  if ! output=$(ssh -o BatchMode=yes -o ConnectTimeout=8 \
    -o StrictHostKeyChecking=accept-new \
    -o UserKnownHostsFile="$STATE_DIR/known_hosts" \
    "$host" "$remote_cmd" 2>>"$STATE_DIR/ssh-errors.log"); then
    echo "log audit failed for $host" >&2
    continue
  fi

  direct_output=$(grep -F '>> DIRECT' <<<"$output" 2>/dev/null) || direct_output=''
  direct=$(grep -c 'accepted ' <<<"$direct_output" 2>/dev/null) || direct=0
  top=$(grep -oE 'accepted (tcp|udp):[^ ]+' <<<"$direct_output" |
    sed -E 's/^.*accepted (tcp|udp)://' |
    sed -E 's/:[0-9]+$//' |
    sort | uniq -c | sort -nr | head -5 |
    awk '{n=$1; $1=""; sub(/^ +/,""); printf "%s (%s)\n", $0, n}' 2>/dev/null) || top=''
  users=$(grep -oE 'email: [0-9]+' <<<"$direct_output" |
    sed 's/email: //' |
    sort | uniq -c | sort -nr | head -5 |
    awk '{n=$1; $1=""; sub(/^ +/,""); printf "%s (%s)\n", $0, n}' 2>/dev/null) || users=''
  top_json=$(printf '%s\n' "$top" | jq -R -s 'split("\n") | map(select(length>0))' 2>/dev/null) || top_json='[]'
  users_json=$(printf '%s\n' "$users" | jq -R -s 'split("\n") | map(select(length>0))' 2>/dev/null) || users_json='[]'

  obj=$(jq -n --argjson direct "$direct" --argjson top "$top_json" --argjson users "$users_json" '{direct:$direct,top:$top,users:$users}')
  old=$(jq -c --arg host "$host" '.[$host] // {}' <<<"$OLD_LOGS" 2>/dev/null) || old='{}'
  old_direct=$(jq -r '.direct // 0' <<<"$old" 2>/dev/null) || old_direct=0
  old_alert=$(jq -r '.last_alert // 0' <<<"$old" 2>/dev/null) || old_alert=0
  last_alert="$old_alert"

  if [ "$direct" -ge 1 ] && { [ "$old_direct" -eq 0 ] || [ $((NOW_EPOCH - old_alert)) -ge 3600 ]; }; then
    notify "⚠️ **egress detected**
host: \`$host\`
users: $(printf '%s' "$users" | paste -sd ', ' -)
direct connections: $direct
top: $(printf '%s' "$top" | paste -sd ', ' -)
time: $NOW_ISO"
    last_alert="$NOW_EPOCH"
  fi

  obj=$(jq -c --argjson last_alert "$last_alert" '. + {last_alert:$last_alert}' <<<"$obj")
  NEW_LOGS=$(jq -c --arg host "$host" --argjson obj "$obj" '. + {($host):$obj}' <<<"$NEW_LOGS")
done

tmp=$(mktemp "$STATE_DIR/state.XXXXXX")
jq -n --arg updated "$NOW_ISO" --argjson checks "$NEW_CHECKS" --argjson logs "$NEW_LOGS" \
  '{updated:$updated,checks:$checks,logs:$logs}' >"$tmp"
mv "$tmp" "$STATE_FILE"
chmod 600 "$STATE_FILE" 2>/dev/null || true
