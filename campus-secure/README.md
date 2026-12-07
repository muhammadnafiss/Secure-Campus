# Secure Campus Cloud Network: paket kerja

Isi folder ini:

| File | Fungsi |
| --- | --- |
| main.bicep | Infrastruktur: VNet, 6 subnet, 6 NSG, 3 VM nyata (web, app, db), Bastion, NAT, Log Analytics, Storage |
| cloud-init-*.yaml | Pemasangan layanan otomatis (nginx, app 8080, MariaDB, skrip uji) |
| run-tests.sh | Skrip `campus-test` (otomatis terpasang di vm-web, vm-app, vm-db) |
| zone-tests.sh | Uji zona Admin, Student, Teacher memakai Network Watcher IP flow verify (tanpa VM) |
| deploy.sh | Deploy + VNet flow log + alert |
| internet-tests.sh | Uji T01-T04 dan T15 dari laptop / Cloud Shell |
| queries.kql | Query KQL untuk dashboard (Q1-Q13) dan alert |

Semua file harus berada di satu folder yang sama saat deploy (main.bicep membaca run-tests.sh dan cloud-init-*.yaml).

## Urutan kerja

1. Buka Azure Cloud Shell (Bash) atau terminal dengan Azure CLI, upload semua file.
2. `chmod +x *.sh && ./deploy.sh` (5-10 menit). Region bawaan `eastasia`. Jika ditolak: `LOCATION=koreacentral ./deploy.sh` atau `LOCATION=malaysiawest ./deploy.sh`.
3. Tunggu 5 menit agar cloud-init selesai. Cek di vm-web: `sudo systemctl status nginx`.
4. Jalankan `./internet-tests.sh`. Screenshot hasilnya (T01-T04, T15).
5. Portal Azure > tiap VM > Connect > Bastion. Login `azureadmin` + password. Jalankan `campus-test`. Screenshot hasilnya.
   Lakukan di: vm-web, vm-app, vm-db (zona Admin, Student, Teacher tidak punya VM; kuota akun pelajar 6 vCPU hanya cukup untuk 3 VM).
5b. Di Cloud Shell jalankan `./zone-tests.sh` untuk zona Admin, Student, Teacher. Ini evaluasi aturan NSG (IP flow verify), bukan paket nyata; tulis demikian di laporan BAB 6.
6. Tunggu 10-30 menit. Buka Log Analytics `campus-law` > Logs, jalankan Q1-Q13 dari queries.kql. Screenshot.
7. Buat Workbook (Monitor > Workbooks > New), tambahkan tiap query sebagai panel, simpan, screenshot.
8. Uji tambahan (laporan 6.3): hapus rule Deny-All-Inbound di nsg-db, jalankan ulang `./zone-tests.sh` (T07 harus berubah dari Deny menjadi Allow), lalu pulihkan rule: Inbound, priority 4096, source Any, destination Any, port *, protocol Any, action Deny, nama Deny-All-Inbound.
9. Screenshot konfigurasi untuk bukti: VNet > Subnets, tiap NSG > Inbound/Outbound rules, VM > Networking (hanya vm-web punya IP publik), Bastion, Network Watcher > Effective security rules.
10. Isi kolom Hasil di BAB 6 dan BAB 8 laporan, tempel screenshot.
11. HAPUS: `az group delete -n rg-campus-secure --yes --no-wait` (Bastion dan NAT ditagih per jam).

## Jika ada masalah

- `SkuNotAvailable` / region ditolak: ganti `LOCATION` atau `vmSize` (mis. Standard_B2s) di deploy.sh/main.bicep.
- Layanan tidak aktif di VM (apt gagal): pastikan NAT Gateway ter-deploy (`deployNatGateway=true`), lalu `sudo cloud-init status --long`.
- Alert gagal dibuat: buat manual di Azure Monitor > Alerts memakai query terakhir di queries.kql.
- Query KQL error "failed to resolve": cek nama kolom di tab Schema tabel NTANetAnalytics.
- Tabel NTANetAnalytics kosong: tunggu lebih lama, dan pastikan flow log ada di Network Watcher > Flow logs dengan Traffic Analytics aktif.
- `az network watcher test-ip-flow` (T03/T04) butuh Network Watcher aktif di region; bila gagal, buktikan lewat Network Watcher > IP flow verify di portal.
