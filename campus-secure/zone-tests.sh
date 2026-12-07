#!/usr/bin/env bash
# Uji zona Mahasiswa, Dosen, dan Admin TANPA VM, memakai Network Watcher "IP flow verify".
# Cara kerja: menanyakan ke NSG (subnet + NIC) apakah paket dari IP sumber tertentu ke VM tujuan
# akan diizinkan (Access: Allow) atau ditolak (Access: Deny), dan aturan mana yang memutuskan.
# Jalankan dari Azure Cloud Shell setelah deploy selesai:  ./zone-tests.sh
RG="${RG:-rg-campus-secure}"
ok=0; bad=0

# t ID "deskripsi" expected(Allow|Deny) vm ip-tujuan port ip-sumber
t() {
  local id="$1" desc="$2" exp="$3" vm="$4" dst="$5" port="$6" src="$7" out access rule res
  out=$(az network watcher test-ip-flow -g "$RG" --vm "$vm" --nic "nic-$vm" \
        --direction Inbound --protocol TCP \
        --local "$dst:$port" --remote "$src:50000" \
        --query "[access,ruleName]" -o tsv 2>&1 | tr '\n\t' '  ')
  access=$(echo "$out" | awk '{print $1}')
  rule=$(echo "$out" | cut -d' ' -f2-)
  if [ "$access" = "$exp" ]; then res="OK   "; ok=$((ok+1)); else res="GAGAL"; bad=$((bad+1)); fi
  printf '%s %-5s %-34s dari %-12s ke %s:%-5s expected=%-5s got=%-5s aturan=%s\n' \
    "$res" "$id" "$desc" "$src" "$vm" "$port" "$exp" "$access" "$rule"
}

S=10.10.10.10   # IP contoh di zona Mahasiswa
T=10.10.11.10   # IP contoh di zona Dosen
A=10.10.4.10    # IP contoh di zona Admin
WEB=10.10.1.10; APP=10.10.2.10; DB=10.10.3.10

echo "=== Uji zona via IP flow verify ($(date -u +%FT%TZ)) ==="
t T05  "Mahasiswa -> Web HTTPS"        Allow vm-web $WEB 443  $S
t T06  "Dosen -> Web HTTPS"            Allow vm-web $WEB 443  $T
t T07  "Mahasiswa -> Database"         Deny  vm-db  $DB  3306 $S
t T14  "Mahasiswa -> App"              Deny  vm-app $APP 8080 $S
t T14b "Mahasiswa -> Web SSH"          Deny  vm-web $WEB 22   $S
t T09b "Dosen -> Database"             Deny  vm-db  $DB  3306 $T
t T09c "Dosen -> App"                  Deny  vm-app $APP 8080 $T
t T09d "Dosen -> Web SSH"              Deny  vm-web $WEB 22   $T
t T13a "Admin -> Web SSH"              Allow vm-web $WEB 22   $A
t T13b "Admin -> App SSH"              Allow vm-app $APP 22   $A
t T13c "Admin -> DB SSH"               Allow vm-db  $DB  22   $A
echo "=== RINGKASAN: $ok OK, $bad GAGAL ==="
echo "Catatan: T08/T09 (Mahasiswa/Dosen -> server Admin) tidak diuji karena tidak ada VM Admin;"
echo "buktinya adalah daftar aturan nsg-admin (hanya Bastion yang diizinkan) dan nsg-student/teacher (Deny keluar ke Admin)."
[ "$bad" -eq 0 ]
