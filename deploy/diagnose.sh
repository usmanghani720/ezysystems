#!/usr/bin/env bash
# Health/speed report for an instance. Compare a slow one with a good one:
#   ./deploy/diagnose.sh omnizord
#   ./deploy/diagnose.sh bizeross
set -uo pipefail
cd "$(dirname "$0")/.."
source deploy/config.sh "${1:-}"
banner
DOMAIN=${SERVER_NAMES%% *}

echo; echo "== VM machine type / status"
gcloud compute instances describe "$VM_NAME" --project="$PROJECT" --zone="$ZONE" \
  --format="value(machineType.basename(),status)" 2>/dev/null

echo; echo "== From this Mac: https://${DOMAIN}/ (3 tries)"
for i in 1 2 3; do
  curl -sS -o /dev/null --max-time 30 -w "  http=%{http_code} dns=%{time_namelookup}s connect=%{time_connect}s tls=%{time_appconnect}s first_byte=%{time_starttransfer}s total=%{time_total}s ip=%{remote_ip}\n" "https://${DOMAIN}/" 2>&1 | sed 's/^curl:/  ERROR curl:/'
done
echo "  this Mac resolves ${DOMAIN} to: $(dscacheutil -q host -a name "${DOMAIN}" 2>/dev/null | awk '/ip_address/{print $2}' | tr '\n' ' ')"
grep -n "${DOMAIN}" /etc/hosts 2>/dev/null | sed 's/^/  \/etc\/hosts line /' 

"${GCLOUD_SSH[@]}" --command "sudo bash -s" <<REMOTE 2>/dev/null
echo; echo "== Load (CPUs: \$(nproc))"; uptime
echo; echo "== CPU breakdown (st = steal: CPU taken away by Google on shared-core VMs)"
top -bn2 -d1 | grep '^%Cpu' | tail -1
echo; echo "== Memory / swap (MB)"; free -m
echo; echo "== Disk"; df -h / | tail -1
echo; echo "== Top CPU processes"; ps -eo pid,pcpu,pmem,etime,args --sort=-pcpu | head -8 | cut -c1-160
echo; echo "== Services"
for u in ${APP_NAME}-puma ${APP_NAME}-setup nginx postgresql; do printf '  %-22s %s\n' "\$u" "\$(systemctl is-active \$u 2>&1)"; done
echo "  failed units: \$(systemctl --failed --no-legend | awk '{print \$1}' | tr '\n' ' ')"
echo; echo "== Puma workers"; ps -eo pid,pcpu,pmem,rss,etime,args | grep -E '[p]uma' | cut -c1-140
echo; echo "== Out-of-memory kills (last 7 days)"
journalctl -k --since '-7 days' 2>/dev/null | grep -iE 'out of memory|killed process' | tail -5 || true
echo; echo "== Rails directly on the VM (skips network, nginx, TLS) - 3 tries"
for i in 1 2 3; do curl -s -o /dev/null -H "Host: ${DOMAIN}" -H "X-Forwarded-Proto: https" -w "  http=%{http_code} first_byte=%{time_starttransfer}s total=%{time_total}s\n" http://127.0.0.1:3000/; done
echo; echo "== Slowest recent Rails requests (>=300ms, last 3h): time  request  controller#action"
journalctl -u ${APP_NAME}-puma --since '-3 hours' --no-pager -o cat 2>/dev/null | awk '
  { id=""; if (match(\$0, /-- : \[[0-9a-f-]+\]/)) id=substr(\$0, RSTART+6, RLENGTH-7) }
  /Started (GET|POST|PATCH|PUT|DELETE) / { r=\$0; sub(/.*Started /,"",r); sub(/ for .*/,"",r); st[id]=r }
  /Processing by / { a=\$0; sub(/.*Processing by /,"",a); sub(/ as .*/,"",a); pr[id]=a }
  /Completed [0-9]+ .* in [0-9]+ms/ { m=\$0; sub(/.* in /,"",m); ms=m+0; if (ms>=300) printf "%7dms  %-45s %s\n", ms, st[id], pr[id] }
' | sort -rn | head -12
echo; echo "== Recent errors in the app log"
journalctl -u ${APP_NAME}-puma --since '-2 hours' --no-pager 2>/dev/null | grep -iE 'error|timeout|exception' | tail -6 | cut -c1-200
echo; echo "== Cron jobs (deploy user)"; crontab -u ${APP_USER} -l 2>/dev/null | grep -v '^#' | grep . | cut -c1-150
REMOTE
