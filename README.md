# Secure Campus Cloud Network — Universitas XYZ (Microsoft Azure)

Repositori ini berisi paket **Infrastructure as Code (Bicep)**, skrip deployment otomatis, skrip pengujian keamanan, dan query monitoring KQL untuk proyek **Judul 2: Secure Campus Cloud Network** di Microsoft Azure.

Seluruh file siap pakai tersedia baik dalam bentuk arsip **[`campus-secure.zip`](./campus-secure.zip)** (praktis untuk langsung di-upload ke Azure Cloud Shell) maupun folder hasil ekstraknya di [`campus-secure/`](./campus-secure/).

---

## Arsitektur Jaringan

![Arsitektur Secure Campus Cloud Network](./docs/network-architecture.png)

**Ringkasan Infrastruktur yang Dibangun (`rg-campus-secure`):**
* **Virtual Network:** `campus-vnet` (`10.10.0.0/16`)
* **7 Subnet:** `snet-web` (`10.10.1.0/24`), `snet-app` (`10.10.2.0/24`), `snet-db` (`10.10.3.0/24`), `snet-admin` (`10.10.4.0/24`), `snet-student` (`10.10.10.0/24`), `snet-teacher` (`10.10.11.0/24`), dan `AzureBastionSubnet` (`10.10.250.0/26`)
* **6 NSG (`Default-Deny` Priority `4096`):** `nsg-web`, `nsg-app`, `nsg-db`, `nsg-admin`, `nsg-student`, `nsg-teacher`
* **3 Virtual Machine (`Standard_B2ats_v2`, Ubuntu 22.04):** `vm-web` (nginx HTTPS 443 — satu-satunya VM dengan IP Publik), `vm-app` (App Server 8080, privat), dan `vm-db` (MariaDB 3306, privat)
* **Azure Bastion (`bas-campus`):** Akses SSH (port 22) aman tanpa membuka SSH publik di VM mana pun
* **NAT Gateway (`nat-campus`):** Akses keluar (egress) satu arah untuk instalasi paket (`apt`) pada VM privat
* **Monitoring:** VNet Flow Logs (`fl-campus-vnet`) + Traffic Analytics → Log Analytics Workspace (`campus-law`) + Alert (`alert-denied-burst`)

---

## Isi Paket `campus-secure.zip`

| File | Fungsi |
| :--- | :--- |
| `main.bicep` | Template Bicep IaC untuk membangun VNet, 7 subnet, 6 NSG, 3 VM, Bastion, NAT Gateway, Log Analytics, & Storage |
| `deploy.sh` | Skrip otomasi deployment + pembuatan VNet Flow Logs, Traffic Analytics, dan Alert |
| `cloud-init-*.yaml` | Konfigurasi otomatis layanan pada VM (nginx HTTPS 443, Python App 8080, MariaDB 3306, dan skrip `campus-test`) |
| `internet-tests.sh` | Pengujian akses dari Internet & audit IP Publik NIC (`T01`–`T04`, `T15`) |
| `run-tests.sh` | Terpasang otomatis di VM sebagai perintah `campus-test` untuk uji koneksi nyata antar-VM via Bastion (`T10`–`T12`, `T16`, `T16b`) |
| `zone-tests.sh` | Pengujian zona Mahasiswa, Dosen, dan Admin menggunakan Azure Network Watcher *IP Flow Verify* (`T05`–`T14b`) |
| `queries.kql` | Kumpulan 13 query KQL (`Q1`–`Q13`) + query Alert untuk dashboard monitoring di Log Analytics |

---

## Prasyarat

1. Akun **Microsoft Azure** (disarankan **Azure for Students**; arsitektur ini sudah disesuaikan dengan batas kuota **6 vCPU per region**).
2. **Azure Cloud Shell (Bash)** di [portal.azure.com](https://portal.azure.com) *(paling mudah, tidak perlu instal apa pun di laptop)* **ATAU** **Azure CLI (`az`)** + Bicep di terminal lokal.

---

## Cara Pakai di Azure CLI / Azure Cloud Shell

### Opsi A — Menggunakan Azure Cloud Shell (Direkomendasikan)

1. **Download file** [`campus-secure.zip`](./campus-secure.zip) dari repositori ini (klik file → klik tombol **Download raw file**).
2. Buka **[Azure Portal](https://portal.azure.com)** lalu klik ikon **Cloud Shell (`>_`)** di kanan atas dan pilih mode **Bash**.
3. Upload `campus-secure.zip` ke Cloud Shell melalui menu **Manage files → Upload**.
4. Ekstrak file dan masuk ke foldernya:
   ```bash
   unzip campus-secure.zip -d campus-secure
   cd campus-secure
   chmod +x *.sh
   ```
5. Jalankan deployment (memakan waktu sekitar **5–10 menit**):
   ```bash
   ./deploy.sh
   ```
   * Kamu akan diminta memasukkan **password admin VM** (minimal 12 karakter, kombinasi huruf besar, huruf kecil, angka, dan simbol).
   * Region bawaan adalah `eastasia`. Jika muncul error kuota/region ditolak, ganti region dengan:
     ```bash
     LOCATION=koreacentral ./deploy.sh
     # atau
     LOCATION=malaysiawest ./deploy.sh
     ```

### Opsi B — Menggunakan Azure CLI di Laptop / WSL (Bash)

1. Login ke akun Azure dan pastikan Bicep terpasang:
   ```bash
   az login
   az bicep install
   ```
2. Clone repositori ini, masuk ke folder `campus-secure`, lalu jalankan deployment:
   ```bash
   git clone https://github.com/muhammadnafiss/Secure-Campus.git
   cd Secure-Campus/campus-secure
   chmod +x *.sh
   ./deploy.sh
   ```

---

## Langkah Pengujian & Monitoring Setelah Deploy

1. **Tunggu ~5 menit** setelah `./deploy.sh` selesai agar `cloud-init` selesai memasang nginx, App Server, dan MariaDB.
2. **Uji dari Internet & Audit NIC (`T01`–`T04`, `T15`):**
   ```bash
   ./internet-tests.sh
   ```
3. **Uji Zona Mahasiswa, Dosen, & Admin via IP Flow Verify (11 tes):**
   ```bash
   ./zone-tests.sh
   ```
4. **Uji Koneksi Nyata Antar-VM via Azure Bastion:**
   * Buka Azure Portal → masuk ke `vm-web` → **Connect → Bastion** → login dengan username `azureadmin` dan password yang tadi dibuat.
   * Di dalam terminal VM, jalankan:
     ```bash
     campus-test
     ```
   * Ulangi langkah yang sama untuk `vm-app` dan `vm-db`.
5. **Melihat Monitoring & Grafik KQL:**
   * Tunggu **10–30 menit** agar data *VNet Flow Logs + Traffic Analytics* masuk ke Log Analytics.
   * Buka Azure Portal → **Log Analytics workspaces → `campus-law` → Logs**.
   * Salin dan jalankan query `Q1`–`Q13` dari file [`campus-secure/queries.kql`](./campus-secure/queries.kql).

---

## PENTING: Hapus Resource Setelah Selesai!

> **Peringatan Kredit Azure for Students:** **Azure Bastion** dan **NAT Gateway** ditagih per jam selama aktif. Setelah selesai mencoba dan mengambil screenshot, **wajib hapus Resource Group** agar kredit tidak habis:
>
> ```bash
> az group delete -n rg-campus-secure --yes --no-wait
> ```

---

## Troubleshooting Singkat

* **`SkuNotAvailable` / Region ditolak:** Jalankan ulang dengan `LOCATION=koreacentral ./deploy.sh` atau `LOCATION=malaysiawest ./deploy.sh`.
* **Layanan nginx/MariaDB belum aktif di VM:** Tunggu 3–5 menit lagi, lalu cek status instalasi di VM dengan `sudo cloud-init status --long`.
* **Tabel `NTANetAnalytics` masih kosong:** Tunggu 15–30 menit setelah pengujian pertama, lalu pastikan flow log `fl-campus-vnet` berstatus **Enabled** di **Network Watcher → Flow logs**.
