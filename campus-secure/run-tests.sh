#!/usr/bin/env bash
# campus-test: uji koneksi nyata dari VM Web, App, dan Database.
# Terpasang otomatis di /usr/local/bin/campus-test pada setiap VM.
# Cara pakai: masuk ke VM lewat Azure Bastion, lalu jalankan: campus-test
# (Uji dari zona Mahasiswa, Dosen, Admin memakai zone-tests.sh, bukan skrip ini.)
#
# Hasil probe:
#   PASS    = koneksi TCP berhasil
#   BLOCK   = koneksi timeout (paket dibuang oleh NSG)  -> bukti pemblokiran
#   REFUSED = host terjangkau tapi port tertutup (BUKAN pemblokiran NSG)

WEB=10.10.1.10
APP=10.10.2.10
DB=10.10.3.10
HOST=$(hostname)
ok=0
bad=0

probe() { # $1=host $2=port
  timeout 5 bash -c "exec 3<>/dev/tcp/$1/$2" 2>/dev/null
  case $? in
    0) echo PASS ;;
    124) echo BLOCK ;;
    *) echo REFUSED ;;
  esac
}

t() { # $1=id $2=deskripsi $3=expected $4=host $5=port
  local got res
  got=$(probe "$4" "$5")
  if [ "$got" = "$3" ]; then res="OK   "; ok=$((ok+1)); else res="GAGAL"; bad=$((bad+1)); fi
  printf '%s %s %-5s %s: %s (%s:%s) expected=%-5s got=%s\n' \
    "$(date -u +%H:%M:%S)" "$res" "$1" "$HOST" "$2" "$4" "$5" "$3" "$got"
}

# Tunggu cloud-init selesai supaya nginx, app 8080, dan MariaDB sudah aktif sebelum diuji.
cloud-init status --wait >/dev/null 2>&1 || true

echo "=== campus-test di $HOST ($(hostname -I | awk '{print $1}')) $(date -u +%FT%TZ) ==="

case "$HOST" in
  vm-web)
    t T10  "Web -> App"                  PASS  $APP 8080
    t T11  "Web -> DB (harus lewat App)" BLOCK $DB  3306
    ;;
  vm-app)
    t T12  "App -> DB MySQL"             PASS  $DB  3306
    ;;
  vm-db)
    t T16  "DB -> Web (lateral)"         BLOCK $WEB 443
    t T16b "DB -> App (lateral)"         BLOCK $APP 8080
    ;;
  *)
    echo "Hostname tidak dikenal: $HOST (skrip ini hanya untuk vm-web, vm-app, vm-db)"
    ;;
esac

echo "=== RINGKASAN: $ok OK, $bad GAGAL ==="
[ "$bad" -eq 0 ]
