#!/bin/sh
# One-time provisioning. This script never starts a listener or runs sudo.
set -eu
umask 077
if [ "$#" -lt 1 ] || [ "$#" -gt 3 ]; then
    echo "Usage: $0 /absolute/new-profile-directory [127.0.0.1|tailscale-ipv4] [port]" >&2
    exit 2
fi
profile=$1
host=${2:-127.0.0.1}
port=${3:-48743}
case "$profile" in /*) ;; *) echo "Use an absolute profile path." >&2; exit 2 ;; esac
if ! awk -v ip="$host" -v port="$port" 'BEGIN {
    if (port !~ /^[1-9][0-9]*$/ || port < 1024 || port > 65535) exit 1
    if (ip == "127.0.0.1") exit 0
    if (split(ip, a, /[.]/) != 4) exit 1
    for (i=1; i<=4; i++) if (a[i] !~ /^(0|[1-9][0-9]?[0-9]?)$/ || a[i]+0 > 255) exit 1
    if (a[1] != 100 || a[2]+0 < 64 || a[2]+0 > 127) exit 1
}'; then
    echo "Choose 127.0.0.1 or the Tailscale IPv4 address and a port from 1024 to 65535." >&2
    exit 2
fi
mkdir -m 700 -- "$profile"
cd "$profile"
openssl req -x509 -newkey ec -pkeyopt ec_paramgen_curve:prime256v1 -nodes -days 365 \
    -subj '/CN=Collie desktop approvals' -keyout key.pem -out cert.pem
openssl x509 -in cert.pem -outform DER -out cert.der
openssl rand -out client.key 32
printf '%s %s\n' "$host" "$port" > listen
{
    printf 'COLLIE-APPROVALS-1\n%s\n%s\n' "$host" "$port"
    openssl dgst -sha256 -r cert.der | awk '{print $1}'
    od -An -tx1 -v client.key | tr -d ' \n'
    printf '\n'
} > phone.collie
echo "Transfer only $profile/phone.collie privately to Collie on Android."
echo "Import it in Desktop approvals, then delete both copies of phone.collie."
echo "Start Collie with --approvals \"$profile\". Keep this directory private."
