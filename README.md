# XDTunnel — Auto Installer

Installer sekali jalan untuk semua service XDTunnel. Domain diambil dari input
user, license memakai whitelist IP.

## Instalasi

```bash
apt update && apt install -y curl wget screen
bash <(curl -fsSL https://raw.githubusercontent.com/skpdid/xdtunnel/main/install.sh)
```

Disarankan di dalam `screen` supaya aman kalau koneksi SSH terputus:

```bash
screen -S install
# jalankan installer, lalu Ctrl+A D untuk keluar tanpa mematikan
screen -r install     # kembali
```

## Opsi

```bash
bash install.sh                          # interaktif, domain diketik
bash install.sh --domain vps.domain.com  # non-interaktif
bash install.sh --domain d.com --ns ns.d.com
bash install.sh --license                # cek license saja
```

## License

Memakai sistem script lama: whitelist IP di
`https://raw.githubusercontent.com/skpdid/izin/main/ip`

Format tiap baris:

```
username expired ipvps
```

- `expired` = `YYYY-MM-DD` atau `lifetime`
- IP yang tidak terdaftar akan melihat banner penolakan dan instalasi berhenti
- IP yang sudah lewat masa aktif juga ditolak

Untuk menambah VPS, tambahkan barisnya di repo `izin`.

## Yang dipasang

| Service | Keterangan |
|---|---|
| Xray | core mod 25.10.15, config dari repo |
| Nginx | frontend WS/HTTPUpgrade |
| HAProxy | TLS frontend + routing ke nginx |
| Dropbear | SSH port 109, dibangun dari source |
| OpenSSH | port 22 |
| ePro WS | WebSocket proxy SSH |
| Payload Shim | HTTPUpgrade + payload kamuflase (mode PROXY), port 10007 |
| UDPGW | badvpn 7300, 3 instance |
| SlowDNS | dnstt-server ePro (opsional, butuh domain NS) |
| Squid | proxy |
| Fail2ban | proteksi brute force |
| Vnstat | monitoring bandwidth |
| BBR | TCP congestion control |
| Swap | 1 GB + swappiness 80 |
| Menu | panel `menu` |

## Prasyarat

- Debian 12+ / Ubuntu 20.04+
- Root access
- Domain dengan A record sudah mengarah ke IP VPS **sebelum** instalasi
  (dipakai untuk menerbitkan SSL Let's Encrypt)
- Port 80 terbuka saat instalasi (untuk ACME standalone)
- Bukan OpenVZ

## Domain SlowDNS (opsional)

Kalau diisi, `setup-slowdns.sh` akan dipasang. Butuh:

1. A record tanpa proxy Cloudflare (awan abu-abu) ke IP VPS
2. Record NS untuk domain SlowDNS yang mengarah ke domain utama

Cek record yang perlu dibuat:

```bash
bash /usr/local/sbin/setup-slowdns.sh --records
```

Perintah lain:

```bash
bash /usr/local/sbin/setup-slowdns.sh --status       # cek status + pubkey
bash /usr/local/sbin/setup-slowdns.sh --regen-key    # buat kunci baru
bash /usr/local/sbin/setup-slowdns.sh --disable      # matikan service
bash /usr/local/sbin/setup-slowdns.sh --xray-ns xr.domain.com   # jalur Xray
```

## Setelah instalasi

```bash
menu                      # panel utama
systemctl status xray     # cek service
journalctl -u xray -f     # log
```

## Struktur repo

```
install.sh              installer utama
setup-slowdns.sh        pemasang SlowDNS (dnstt-server)
config/                 config service (nginx, haproxy, xray, squid, ...)
core/                   binary (xdtunnel, ws, badvpn, speedtest, dnstt, shim)
cron/                   cron job
service/                systemd unit
v1/menu.zip             panel menu
```

## Payload Shim (mode PROXY)

Shim adalah **pintu masuk langsung** di port `10007`, bukan di belakang nginx.
Alur mode PROXY memakai satu koneksi TCP dengan tiga tahap:

```
GET /            -> 200  (decoy)
PATCH /          -> 101  (upgrade)
HTTP/ 69         -> magic
GET /<path>      -> request asli klien
```

Proxy HTTP di depan shim memecah tahap itu menjadi koneksi terpisah sehingga
alur rusak. Ini sudah diuji dengan nginx dan gagal, jadi shim didengarkan
langsung di `0.0.0.0:10007`.

| Path | Tujuan |
|---|---|
| `/vless-upgrade` | Xray `20013` |
| `/vmess-upgrade` | Xray `20014` |
| `/trojan-upgrade` | Xray `20015` |
| `/shadowsocks-upgrade` | Xray `20016` |
| lainnya | ePro `ws` `10015` (SSH-WS) |

Klien httpupgrade **biasa** (tanpa decoy/magic) tetap jalan lewat jalur ini —
shim hanya membuang magic bila memang ada.

Konfigurasi: `/etc/xd-payload-shim.env`. Nilai `SHIM_MAGIC` dan `SHIM_101`
sengaja tidak ditulis di sana: systemd membaca EnvironmentFile secara literal,
sehingga `\r\n` akan terkirim sebagai backslash mentah dan merusak banner 101.
Keduanya memakai default di dalam binary.

## Kredit

- **dnstt-server** — proyek [ePro](https://github.com/ePro-tech) untuk SlowDNS
  over DNS tunnel. Binary di `core/dnstt-server-amd64` adalah build dengan
  patch ePro; bukan buatan pihak lain.
- **Xray core** — mod 25.10.15.
- **badvpn** — UDPGW.
- Menu dan konfigurasi — milik pemilik repo ini.
