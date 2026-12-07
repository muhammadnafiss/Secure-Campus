#!/usr/bin/env bash
# Deploy Secure Campus Cloud Network ke Azure.
# Prasyarat: Azure CLI (az) sudah login (az login), Bicep terpasang (az bicep install).
# Jalankan dari folder yang berisi main.bicep, run-tests.sh, dan cloud-init-*.yaml.
set -euo pipefail

RG="${RG:-rg-campus-secure}"
LOCATION="${LOCATION:-eastasia}"   # eastasia/malaysiawest/koreacentral sudah dicek: SKU B2ats_v2 tersedia, kuota 6 vCPU
VNET="campus-vnet"

read -rsp "Password admin VM (min 12 karakter, huruf besar/kecil/angka/simbol): " ADMIN_PASS
echo

echo ">> Mendaftarkan resource provider"
for ns in Microsoft.Network Microsoft.Compute Microsoft.Storage Microsoft.OperationalInsights Microsoft.Insights; do
  az provider register --namespace "$ns" --wait >/dev/null
done

echo ">> Membuat Resource Group $RG di $LOCATION"
az group create -n "$RG" -l "$LOCATION" -o none

echo ">> Deploy main.bicep (5-10 menit)"
az deployment group create -g "$RG" -f main.bicep \
  -p adminPassword="$ADMIN_PASS" location="$LOCATION" \
  -o table

OUT() { az deployment group show -g "$RG" -n main --query "properties.outputs.$1.value" -o tsv; }
WS_ID=$(OUT workspaceId)
STORAGE=$(OUT flowStorageName)
WEB_IP=$(OUT webPublicIp)

echo ">> Mengaktifkan VNet flow log + Traffic Analytics"
# NSG flow log baru tidak bisa dibuat lagi; gunakan VNet flow log.
az network watcher flow-log create \
  --location "$LOCATION" \
  --name fl-campus-vnet \
  --resource-group "$RG" \
  --vnet "$VNET" \
  --storage-account "$STORAGE" \
  --workspace "$WS_ID" \
  --traffic-analytics true \
  --interval 10 \
  --retention 7 \
  --enabled true \
  -o none

echo ">> Membuat alert: banyak koneksi ditolak (opsional, butuh ekstensi scheduled-query)"
az extension add -n scheduled-query -y >/dev/null 2>&1 || true
az monitor scheduled-query create \
  --name alert-denied-burst \
  --resource-group "$RG" \
  --scopes "$WS_ID" \
  --description "Lebih dari 20 koneksi ditolak NSG dari satu IP dalam 10 menit" \
  --severity 2 \
  --evaluation-frequency 10m \
  --window-size 10m \
  --condition "count 'DeniedBurst' > 0" \
  --condition-query DeniedBurst="NTANetAnalytics | where TimeGenerated > ago(10m) | where FlowStatus == 'Denied' and FlowDirection == 'Inbound' | extend Src = iff(isnotempty(SrcIp), SrcIp, extract(@'^(\d+\.\d+\.\d+\.\d+)', 1, SrcPublicIps)) | where isnotempty(Src) | summarize n=count() by Src | where n > 20" \
  -o none || echo "   (alert gagal dibuat otomatis; buat manual di Azure Monitor > Alerts, query ada di queries.kql)"

cat <<EOF

SELESAI.
  IP publik Web   : $WEB_IP   (uji: curl -k https://$WEB_IP)
  Resource Group  : $RG
  Admin VM        : username azureadmin, masuk lewat Azure Bastion (portal > VM > Connect > Bastion)

Langkah berikut:
  1. Tunggu ~5 menit sampai cloud-init selesai (nginx, MariaDB terpasang).
  2. Jalankan ./internet-tests.sh dari laptop (T01-T04, T15).
  3. Login vm-web, vm-app, vm-db via Bastion lalu jalankan: campus-test. Lalu di Cloud Shell: ./zone-tests.sh
  4. Tunggu 10-30 menit, lalu buka Log Analytics dan jalankan queries.kql.
  5. SETELAH SELESAI: az group delete -n $RG --yes --no-wait   (hindari habisnya kredit)
EOF
