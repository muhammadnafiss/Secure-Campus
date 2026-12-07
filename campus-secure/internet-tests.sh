#!/usr/bin/env bash
# Uji dari "Internet" (laptop Anda) dan uji konfigurasi via Azure CLI: T01-T04, T15.
# Prasyarat: az login. Jalankan dari laptop atau Azure Cloud Shell.
RG="${RG:-rg-campus-secure}"
WEB_IP=$(az network public-ip show -g "$RG" -n pip-web --query ipAddress -o tsv)
echo "IP publik Web: $WEB_IP"
echo

echo "--- T01 Internet -> Web 443 (harapan: PASS, HTTP 200) ---"
curl -sk -o /dev/null -w "HTTP %{http_code}\n" --max-time 10 "https://$WEB_IP/" || echo "gagal terhubung"

echo
echo "--- T02 Internet -> Web 22 (harapan: BLOCK / timeout) ---"
timeout 6 bash -c "exec 3<>/dev/tcp/$WEB_IP/22" 2>/dev/null
case $? in 0) echo "PASS (tidak diharapkan!)";; 124) echo "BLOCK (timeout, sesuai harapan)";; *) echo "REFUSED";; esac

echo
echo "--- T03 & T04 Internet -> App:8080 dan DB:3306 (IP flow verify, harapan: Denied) ---"
echo "(Catatan: VM App/DB tidak punya IP publik, jadi dibuktikan dengan Network Watcher IP flow verify.)"
for spec in "vm-app 10.10.2.10 8080 T03" "vm-db 10.10.3.10 3306 T04"; do
  set -- $spec
  # Hasil ditangkap ke variabel supaya label tidak tertimpa animasi progres az di terminal.
  r=$(az network watcher test-ip-flow -g "$RG" --vm "$1" --nic "nic-$1" \
    --direction Inbound --protocol TCP \
    --local "$2:$3" --remote "8.8.8.8:50000" \
    --query "[access,ruleName]" -o tsv 2>&1 | tr '\n\t' '  ')
  echo "$4 $1:$3 dari 8.8.8.8 -> $r"
done

echo
echo "--- T15 Hanya Web yang punya IP publik (harapan: hanya pip-web terpasang ke NIC) ---"
az network nic list -g "$RG" \
  --query "[].{nic:name, publicIp:ipConfigurations[0].publicIPAddress.id}" -o table
