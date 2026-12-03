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
core/                   binary (xdtunnel, ws, badvpn, speedtest, dnstt)
cron/                   cron job
service/                systemd unit
v1/menu.zip             panel menu
```

## Kredit

- **dnstt-server** — proyek [ePro](https://github.com/ePro-tech) untuk SlowDNS
  over DNS tunnel. Binary di `core/dnstt-server-amd64` adalah build dengan
  patch ePro; bukan buatan pihak lain.
- **Xray core** — mod 25.10.15.
- **badvpn** — UDPGW.
- Menu dan konfigurasi — milik pemilik repo ini.
