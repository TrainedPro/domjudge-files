#!/bin/sh -eu
# 60-lockdown.sh: keep a local DOMjudge contest local (Part 5).
# The domjudge/domserver image runs every executable file in
# /scripts/start.d at each start; files mounted in /scripts/start.ro are
# copied there first (/scripts/start.sh). 50-domjudge.sh rewrites the nginx
# snippet at every start, so this runs after it.
#
# LAB_NETS    space separated networks that may open DOMjudge
# ALLOW_HOST  1 (default) also allows the Docker gateway: the server itself,
#             and anything the host forwards (ssh -L, a tunnel on the host)
# The container's own Docker subnet is always allowed: the judgehost
# containers poll the API from it. Without that, judging stops (403).
# Judgehosts on other machines must be inside LAB_NETS.
F=/etc/nginx/snippets/domjudge-inner
LAB_NETS="${LAB_NETS:-10.99.0.0/16}"
GW=$(/sbin/ip route | awk '/default/ { print $3 }')
SUBNET=$(/sbin/ip route | awk '/scope link/ { print $1; exit }')

# 1. Stop trusting X-Forwarded-For from the gateway (added by 50-domjudge.sh).
sed -i '/^set_real_ip_from/d; /^real_ip_header/d; /^real_ip_recursive/d' "$F"

# 2. Allow only the lab networks, deny everything else.
sed -i '/^# lockdown begin/,/^# lockdown end/d' "$F"
{
  echo "# lockdown begin"
  # nginx uses the first rule that matches, and the gateway is inside the
  # subnet, so the gateway rule must come before the subnet rule.
  if [ "${ALLOW_HOST:-1}" = 1 ]; then echo "allow $GW;"; else echo "deny $GW;"; fi
  echo "allow $SUBNET;"
  for n in $LAB_NETS; do echo "allow $n;"; done
  echo "deny all;"
  echo "# lockdown end"
} > /tmp/lockdown.conf
cat /tmp/lockdown.conf "$F" > /tmp/domjudge-inner.new
cat /tmp/domjudge-inner.new > "$F"
rm /tmp/lockdown.conf /tmp/domjudge-inner.new
echo "[ok] lockdown: gateway $GW $( [ "${ALLOW_HOST:-1}" = 1 ] && echo allowed || echo denied ), subnet $SUBNET and $LAB_NETS allowed, X-Forwarded-For not trusted"
