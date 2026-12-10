#!/usr/bin/env bash
# One-time: create the Compute Engine VM, a static IP and HTTP/HTTPS firewall rules.
# Run locally: ./deploy/create_vm.sh <instance>   (create deploy/instances/<instance>.env first)
set -euo pipefail
source "$(dirname "$0")/config.sh" "${1:-}"
banner
G="gcloud --project=${PROJECT}"

$G services enable compute.googleapis.com

if ! $G compute addresses describe "${VM_NAME}-ip" --region="$REGION" >/dev/null 2>&1; then
  $G compute addresses create "${VM_NAME}-ip" --region="$REGION"
fi
IP=$($G compute addresses describe "${VM_NAME}-ip" --region="$REGION" --format='value(address)')

if ! $G compute firewall-rules describe allow-http-https >/dev/null 2>&1; then
  $G compute firewall-rules create allow-http-https \
    --allow=tcp:80,tcp:443 --target-tags=http-server,https-server --source-ranges=0.0.0.0/0
fi

if ! $G compute instances describe "$VM_NAME" --zone="$ZONE" >/dev/null 2>&1; then
  $G compute instances create "$VM_NAME" \
    --zone="$ZONE" \
    --machine-type="$MACHINE_TYPE" \
    --image-family=ubuntu-2404-lts-amd64 --image-project=ubuntu-os-cloud \
    --boot-disk-size=30GB --boot-disk-type=pd-balanced \
    --address="$IP" \
    --tags=http-server,https-server
fi

echo "VM ${VM_NAME} is at ${IP}"
