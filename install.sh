#!/bin/bash
# ============================================================================
#  XDTunnel Auto Installer — sekali jalan, semua service
#
#  Pakai:
#    bash install.sh                          # interaktif (input domain)
#    bash install.sh --domain d.domain.com    # non-interaktif
#    bash install.sh --domain d.com --ns ns.d.com
#    bash install.sh --license                # cek license saja
#
#  License memakai sistem script lama: whitelist IP di
#    https://raw.githubusercontent.com/skpdid/izin/main/ip
#  Format tiap baris: <username> <expired> <ipvps>
#  expired = YYYY-MM-DD atau "lifetime"
# ============================================================================
set -o pipefail

# ------------------------------------------------------------------ warna ---
NC='\033[0m'; rbg='\033[41;37m'; r='\033[1;91m'; g='\033[1;92m'
y='\033[1;93m'; u='\033[0;35m'; c='\033[0;96m'; w='\033[1;97m'; a='\033[0;34m'

lane_atas()  { echo -e "${c}┌──────────────────────────────────────────┐${NC}"; }
lane_bawah() { echo -e "${c}└──────────────────────────────────────────┘${NC}"; }

print_install() { clear; lane_atas; echo -e "${y}  $1 ${NC}"; lane_bawah; sleep 0.4; }
print_error()   { echo -e "${r} ${rbg} $1 ${NC}"; }
print_success() { lane_atas; echo -e "${g}   $1 berhasil dipasang${NC}"; lane_bawah; }
print_warn()    { echo -e "${y} ! $1${NC}"; }

die() { print_error "$*"; exit 1; }

# ------------------------------------------------------------------ root ----
if [ "$(id -u)" -ne 0 ]; then
    print_error "Script ini harus dijalankan sebagai root."
    exit 1
fi

# ------------------------------------------------------------------- arg ----
DOMAIN_ARG=""
NS_ARG=""
LICENSE_ONLY=0
while [ $# -gt 0 ]; do
    case "$1" in
        --domain) DOMAIN_ARG="${2:-}"; shift 2 ;;
        --ns)     NS_ARG="${2:-}"; shift 2 ;;
        --license) LICENSE_ONLY=1; shift ;;
        -h|--help)
            sed -n '3,20p' "$0" | sed 's/^# \{0,1\}//'
            exit 0 ;;
        *) die "argumen tidak dikenal: $1" ;;
    esac
done

# ------------------------------------------------------------- arsitektur ---
if [[ "$(uname)" != 'Linux' ]]; then
    die "Operating system not supported"
fi
case "$(uname -m)" in
    'amd64'|'x86_64') ARCH='amd64' ;;
    'arm64'|'armv8'|'aarch64') ARCH='arm64' ;;
    *) die "Arsitektur tidak didukung: $(uname -m)" ;;
esac

if [ "$(systemd-detect-virt 2>/dev/null)" == "openvz" ]; then
    die "OpenVZ is not supported"
fi

# ============================================================================
#  BAGIAN 1 — LICENSE (sistem script lama: whitelist IP)
# ============================================================================
LICENSE_URL="https://raw.githubusercontent.com/skpdid/izin/main/ip"
LICENSE_NAME=""
LICENSE_EXP=""

banner_not_allowed() {
    line() { echo -e "${c}────────────────────────────────────────${NC}"; }
    clear
    line
    echo -e " ${rbg}        IP Address not allowed        ${NC} "
    line
    echo -e ""
    echo -e " ${r}IP Address access is not allowed${NC}"
    echo -e ""
    echo -e "  Price For 1 Month"
    echo -e ""
    echo -e "   1 IP Address : 5.000 Rp"
    echo -e "   5 IP Address : 20.000 Rp"
    echo -e "   10 IP Address : 40.000 Rp"
    echo -e ""
    echo -e " ${r}Contact:${NC}"
    echo -e "  ${a}Whatsapp  : wa.me/6285935195701${NC}"
    echo -e "  ${a}Telegram  : t.me/SukaPediaCS ${NC}"
    line
}

check_license() {
    local ip data_user username date_exp date_now time_exp time_now remaining

    # IP VPS: pakai file lama kalau ada, kalau tidak ambil dari internet
    if [[ -s /root/.ipvps ]]; then
        ip="$(cat /root/.ipvps)"
    else
        ip="$(curl -4 -s --max-time 10 https://ipv4.icanhazip.com 2>/dev/null | tr -d '[:space:]')"
        [[ -n "$ip" ]] && echo "$ip" > /root/.ipvps
    fi
    [[ -n "$ip" ]] || die "Gagal mendeteksi IP VPS (cek koneksi internet)"

    data_user="$(curl -4 -s --max-time 15 "$LICENSE_URL" 2>/dev/null)"
    [[ -n "$data_user" ]] || die "Gagal mengambil data license dari $LICENSE_URL"

    username="$(echo "$data_user" | grep -wE "$ip" | awk '{print $1}')"
    date_exp="$(echo "$data_user" | grep -wE "$ip" | awk '{print $2}')"
    date_now="$(date -d "0 days" +"%Y-%m-%d")"

    if [[ -z "$date_exp" ]]; then
        banner_not_allowed
        exit 1
    fi

    if [[ "$date_exp" == "lifetime" || "$date_exp" == "Lifetime" ]]; then
        LICENSE_EXP="Lifetime"
    else
        time_exp=$(date -d "$date_exp" +%s 2>/dev/null)
        time_now=$(date -d "$date_now" +%s)
        [[ -n "$time_exp" ]] || die "Format tanggal expired tidak valid: $date_exp"
        remaining=$(( (time_exp - time_now) / 86400 ))
        if (( remaining <= 0 )); then
            banner_not_allowed
            exit 1
        fi
        LICENSE_EXP="${remaining} hari ( $date_exp )"
    fi

    LICENSE_NAME="$username"
    LICENSE_IP="$ip"
    echo "$username" > /etc/.license
    echo -e "${g}License OK${NC} — client: ${w}${username}${NC} | IP: ${w}${ip}${NC} | aktif: ${w}${LICENSE_EXP}${NC}"
    sleep 1.5
}

print_install "Cek License"
check_license

if [ "$LICENSE_ONLY" = 1 ]; then
    exit 0
fi

# ============================================================================
#  BAGIAN 2 — VARIABEL GLOBAL
# ============================================================================
hosting="${HOSTING:-https://raw.githubusercontent.com/skpdid/xdtunnel/main}"

ISP="$(curl -4 -s --max-time 8 "https://ipinfo.io/org?token=7a814b6263b02c" 2>/dev/null)"
CITY="$(curl -4 -s --max-time 8 "https://ipinfo.io/city?token=7a814b6263b02c" 2>/dev/null)"
IP="$LICENSE_IP"

# Interface jaringan utama (untuk vnstat)
NET="$(ip -4 route show default 2>/dev/null | awk '{print $5; exit}')"
NET="${NET:-eth0}"

fetch() {
    # fetch <url> <dest> — gagal = die
    if ! wget -q --timeout=30 --tries=3 -O "$2" "$1"; then
        die "Gagal mengunduh: $1"
    fi
}

# ============================================================================
#  BAGIAN 3 — TAHAP INSTALASI
# ============================================================================

first_setup() {
    print_install "Membuat direktori xray"
    mkdir -p /etc/xray /var/log/xray /var/lib/xdtunnel
    touch /etc/xray/domain /var/log/xray/access.log /var/log/xray/error.log
    chown www-data:www-data /var/log/xray 2>/dev/null || true
    chmod +x /var/log/xray
    timedatectl set-timezone Asia/Jakarta 2>/dev/null || true
    echo iptables-persistent iptables-persistent/autosave_v4 boolean true | debconf-set-selections
    echo iptables-persistent iptables-persistent/autosave_v6 boolean true | debconf-set-selections
    print_success "Directory Xray"
}

base_package() {
    print_install "Memasang paket dasar"
    export DEBIAN_FRONTEND=noninteractive
    apt-get update -qq
    apt-get install -y sudo debconf-utils software-properties-common apt-transport-https
    apt-get remove --purge -y ufw firewalld exim4 sendmail* samba* bind9* unscd >/dev/null 2>&1 || true
    apt-get autoremove -y >/dev/null 2>&1 || true
    echo "iptables-persistent iptables-persistent/autosave_v4 boolean true" | debconf-set-selections
    echo "iptables-persistent iptables-persistent/autosave_v6 boolean true" | debconf-set-selections
    apt-get install -y --no-install-recommends \
        nginx iptables iptables-persistent netfilter-persistent screen tmux \
        curl jq bzip2 gzip zip unzip xz-utils p7zip-full coreutils sed bc rsyslog \
        net-tools lsof at cron git build-essential pkg-config bison make zlib1g-dev \
        libcurl4-openssl-dev python-is-python3 python3-pip bsdmainutils openvpn easy-rsa \
        dropbear socat fail2ban bash-completion chrony squid sqlite3 haproxy
    apt-get autoclean -y >/dev/null 2>&1 || true
    apt-get autoremove -y >/dev/null 2>&1 || true
    print_success "Packet Yang Dibutuhkan"
}

pasang_domain() {
    local host1 ns_domain confirm

    if [[ -n "$DOMAIN_ARG" ]]; then
        host1="$DOMAIN_ARG"
        ns_domain="$NS_ARG"
        print_install "Domain dari argumen: $host1"
    else
        while true; do
            clear
            lane_atas
            echo -e "${c}│ ${w}               DOMAIN MENU               ${c}│${NC}"
            lane_bawah
            lane_atas
            echo -e "${c}│${NC} Masukkan domain yang A record-nya"
            echo -e "${c}│${NC} sudah diarahkan ke IP VPS ini (${IP})"
            lane_bawah
            echo ""

            while true; do
                read -rp "   Domain : " host1
                [[ -n "$host1" ]] && break
                echo "   Domain tidak boleh kosong!"
            done

            read -rp "   Domain SlowDNS (opsional, Enter untuk lewati) : " ns_domain

            echo "   --------------------------------------"
            echo "    Domain         : $host1"
            echo "    Domain SlowDNS : ${ns_domain:-(tidak dipakai)}"
            echo "   --------------------------------------"

            while true; do
                read -rp "   Apakah data di atas sudah benar? (y/n): " confirm
                case "$confirm" in
                    y|Y) break 2 ;;
                    n|N) echo "   Mengulangi dari awal..."; echo ""; break ;;
                    *) echo "   Pilihan hanya y atau n." ;;
                esac
            done
        done
    fi

    # Validasi bentuk domain
    [[ "$host1" =~ ^[A-Za-z0-9]([A-Za-z0-9.-]{0,251}[A-Za-z0-9])?$ ]] || die "Domain tidak valid: $host1"
    if [[ -n "$ns_domain" ]]; then
        [[ "$ns_domain" =~ ^[A-Za-z0-9]([A-Za-z0-9.-]{0,251}[A-Za-z0-9])?$ ]] || die "Domain SlowDNS tidak valid"
    fi

    mkdir -p /var/lib/xdtunnel /etc/xray
    echo "$host1" > /var/lib/xdtunnel/ipvps.conf
    echo "$host1" > /etc/xray/domain
    echo "$ns_domain" > /etc/xray/dns
    echo "$host1" > /root/domain

    DOMAIN="$host1"
    NS_DOMAIN="$ns_domain"
    echo "   Konfigurasi domain disimpan."
    sleep 1
}

pasang_ssl() {
    print_install "Memasang SSL Pada Domain"
    local domain
    domain="$(cat /etc/xray/domain)"

    rm -f /etc/xray/xray.key /etc/xray/xray.crt
    rm -rf /root/.acme.sh
    mkdir -p /root/.acme.sh

    systemctl stop nginx 2>/dev/null || true

    fetch "https://acme-install.netlify.app/acme.sh" /root/.acme.sh/acme.sh
    chmod +x /root/.acme.sh/acme.sh
    /root/.acme.sh/acme.sh --upgrade --auto-upgrade >/dev/null 2>&1 || true
    /root/.acme.sh/acme.sh --set-default-ca --server letsencrypt >/dev/null 2>&1 || true

    if ! /root/.acme.sh/acme.sh --issue -d "$domain" --standalone -k ec-256; then
        print_warn "Gagal menerbitkan SSL untuk $domain."
        print_warn "Pastikan A record $domain sudah mengarah ke $IP dan port 80 terbuka."
        die "SSL gagal — instalasi dihentikan"
    fi

    /root/.acme.sh/acme.sh --installcert -d "$domain" \
        --fullchainpath /etc/xray/xray.crt \
        --keypath /etc/xray/xray.key --ecc || die "Gagal memasang sertifikat"
    chmod 644 /etc/xray/xray.key
    print_success "SSL Certificate"
}

make_folder_xray() {
    rm -f /etc/bot/.bot.db
    local f
    for f in /etc/bot /etc/usr /etc/xray /ws /var/log/xray /var/www/html \
             /usr/local/bin /usr/local/style /usr/local/lib /run/xray \
             /etc/xdtunnel /usr/local/ddos /usr/local/share/xray; do
        mkdir -p "$f"
    done
    chmod +x /var/log/xray
    touch /etc/xray/domain /var/log/xray/access.log /var/log/xray/error.log \
          /etc/bot/.bot.db /etc/xray/.userall.db /etc/dropbear-login.log \
          /var/log/xdtunnel-restore.log
}

password_default() {
    print_install "Menyiapkan default password"
    # Placeholder: script lama memanggil fungsi ini tanpa definisi.
    # Password user dibuat lewat menu, jadi tidak ada yang perlu dilakukan.
    print_success "Default Password"
}

install_xray() {
    print_install "Service Xray"

    mkdir -p /run/xray /usr/local/share/xray
    chown www-data:www-data /run/xray 2>/dev/null || true

    fetch "${hosting}/config/config.json" /etc/xray/config.json

    # Core Mod 25.10.15
    fetch "https://github.com/g9ktx7lm/xd-v1.3/releases/download/xray-core-mod/xray-linux-${ARCH}" \
          /usr/local/bin/xray
    chmod +x /usr/local/bin/xray

    wget -q -O /usr/local/share/xray/geosite.dat \
        "https://github.com/Loyalsoldier/v2ray-rules-dat/releases/latest/download/geosite.dat" \
        >/dev/null 2>&1 || print_warn "geosite.dat gagal diunduh"
    wget -q -O /usr/local/share/xray/geoip.dat \
        "https://github.com/Loyalsoldier/v2ray-rules-dat/releases/latest/download/geoip.dat" \
        >/dev/null 2>&1 || print_warn "geoip.dat gagal diunduh"

    local uuid domain
    uuid="$(cat /proc/sys/kernel/random/uuid)"
    sed -i "s/xxxx/${uuid}/g" /etc/xray/config.json
    domain="$(cat /etc/xray/domain)"

    print_success "Service Xray"

    print_install "Memasang Konfigurasi Paket"
    fetch "${hosting}/config/haproxy.cfg"   /etc/haproxy/haproxy.cfg
    fetch "${hosting}/config/wsxd.conf"     /etc/nginx/conf.d/wsxd.conf
    fetch "${hosting}/config/nginx.conf"    /etc/nginx/nginx.conf
    fetch "${hosting}/config/squid.conf"    /etc/squid/squid.conf

    [[ -n "$IP" ]] && sed -i "s/xxxxxxxxx/${IP}/g" /etc/squid/squid.conf
    sed -i "s/newhost/${domain}/g" /etc/squid/squid.conf
    sed -i "s/xxx/${domain}/g" /etc/nginx/conf.d/wsxd.conf

    cat /etc/xray/xray.key /etc/xray/xray.crt > /etc/haproxy/hap.pem
    rm -rf /etc/systemd/system/xray.service.d

    fetch "${hosting}/service/xray.service"         /etc/systemd/system/xray.service
    fetch "${hosting}/service/xray-startup.service" /etc/systemd/system/xray-startup.service
    fetch "${hosting}/service/haproxy.service"      /etc/systemd/system/haproxy.service
    fetch "${hosting}/service/nginx.service"        /etc/systemd/system/nginx.service
    print_success "Konfigurasi Paket"
}

password_sshd() {
    print_install "Memasang Password SSH"

    fetch "${hosting}/config/password" /etc/pam.d/common-password
    chmod 644 /etc/pam.d/common-password

    fetch "${hosting}/config/rc.local" /etc/rc.local
    chmod +x /etc/rc.local
    fetch "${hosting}/service/rc-local.service" /etc/systemd/system/rc-local.service

    echo 1 > /proc/sys/net/ipv6/conf/all/disable_ipv6 2>/dev/null || true
    grep -q 'disable_ipv6' /etc/rc.local 2>/dev/null || \
        sed -i '$ i\echo 1 > /proc/sys/net/ipv6/conf/all/disable_ipv6' /etc/rc.local

    ln -fs /usr/share/zoneinfo/Asia/Jakarta /etc/localtime
    sed -i 's/^AcceptEnv/#AcceptEnv/g' /etc/ssh/sshd_config 2>/dev/null || true
    print_success "Password SSH"

    # ---- UDPGW ----
    print_install "Memasang Service UDPGW"
    fetch "${hosting}/core/badvpn" /usr/sbin/badvpn
    chmod +x /usr/sbin/badvpn
    local i
    for i in 1 2 3; do
        fetch "${hosting}/service/udpgw-${i}.service" "/etc/systemd/system/udpgw-${i}.service"
    done
    print_success "UDPGW Service"

    # ---- SSHD config ----
    fetch "${hosting}/config/sshd" /etc/ssh/sshd_config
    chmod 700 /etc/ssh/sshd_config
    systemctl restart ssh 2>/dev/null || /etc/init.d/ssh restart 2>/dev/null || true
    print_success "SSHD"

    # ---- Dropbear ----
    print_install "Menginstall Dropbear"
    local V="2019.78"
    cd /tmp || die "cd /tmp gagal"
    rm -rf "dropbear-${V}" "dropbear-${V}.tar.bz2"
    if wget -q "https://matt.ucc.asn.au/dropbear/releases/dropbear-${V}.tar.bz2"; then
        tar xf "dropbear-${V}.tar.bz2" && cd "dropbear-${V}" || die "ekstrak dropbear gagal"
        ./configure --prefix=/usr --sysconfdir=/etc >/dev/null 2>&1 || die "configure dropbear gagal"
        make -j"$(nproc)" >/dev/null 2>&1 || die "build dropbear gagal"
        install -m 755 dropbear /usr/sbin/dropbear
        install -m 755 dropbearkey dbclient dropbearconvert /usr/bin/ 2>/dev/null || true
        cd /tmp || true
    else
        print_warn "Unduhan dropbear gagal; memakai paket distro"
        apt-get install -y dropbear-bin >/dev/null 2>&1 || true
    fi

    mkdir -p /etc/dropbear
    [ -f /etc/dropbear/dropbear_rsa_host_key ]   || dropbearkey -t rsa   -f /etc/dropbear/dropbear_rsa_host_key   >/dev/null 2>&1
    [ -f /etc/dropbear/dropbear_ecdsa_host_key ] || dropbearkey -t ecdsa -f /etc/dropbear/dropbear_ecdsa_host_key >/dev/null 2>&1

    mkdir -p /etc/default
    if [ ! -f /etc/default/dropbear ]; then
        fetch "${hosting}/config/dropbear" /etc/default/dropbear
    fi

    grep -q 'Banner /etc/issue.net' /etc/ssh/sshd_config 2>/dev/null || \
        echo "Banner /etc/issue.net" >> /etc/ssh/sshd_config
    fetch "${hosting}/config/issue.net" /etc/issue.net
    fetch "${hosting}/service/dropbear.service" /etc/systemd/system/dropbear.service

    grep -qx '/bin/false' /etc/shells 2>/dev/null || echo "/bin/false" >> /etc/shells
    grep -qx '/usr/sbin/nologin' /etc/shells 2>/dev/null || echo "/usr/sbin/nologin" >> /etc/shells

    systemctl restart ssh 2>/dev/null || true
    systemctl daemon-reload
    systemctl enable --now dropbear >/dev/null 2>&1 || print_warn "dropbear gagal start"

    fetch "${hosting}/config/rsyslog_install.sh" /tmp/rsyslog_install.sh
    chmod +x /tmp/rsyslog_install.sh
    bash /tmp/rsyslog_install.sh >/dev/null 2>&1 || print_warn "rsyslog_install gagal"

    # Sinkronisasi login dropbear -> log
    fetch "${hosting}/config/dropbear-login-sync.sh" /usr/local/bin/dropbear-login-sync
    chmod +x /usr/local/bin/dropbear-login-sync
    print_success "Dropbear"
}

ins_vnstat() {
    print_install "Menginstall Vnstat"
    if ! command -v vnstat >/dev/null 2>&1; then
        apt-get install -y vnstat libsqlite3-dev build-essential make >/dev/null 2>&1 || \
            print_warn "vnstat gagal dipasang"
    fi
    mkdir -p /var/lib/vnstat
    chown -R root:root /var/lib/vnstat
    vnstat -i "$NET" >/dev/null 2>&1 || true
    [ -f /etc/vnstat.conf ] && sed -i "s/^Interface.*/Interface \"$NET\"/g" /etc/vnstat.conf
    systemctl enable vnstat >/dev/null 2>&1 || true
    systemctl restart vnstat >/dev/null 2>&1 || true
    print_success "Vnstat"
}

ins_backup() {
    print_install "Memasang Backup Server"
    apt-get install -y rclone >/dev/null 2>&1 || print_warn "rclone gagal dipasang"

    mkdir -p /root/.config/rclone
    if wget -qO- "${hosting}/config/rc.conf" | rev | base64 -d > /root/.config/rclone/rclone.conf 2>/dev/null; then
        chmod 600 /root/.config/rclone/rclone.conf
    else
        print_warn "rclone.conf gagal dipasang (backup otomatis tidak aktif)"
    fi

    fetch "${hosting}/config/ipserver" /etc/ipserver
    bash /etc/ipserver >/dev/null 2>&1 || print_warn "ipserver gagal dijalankan"
    print_success "Backup Server"

    # ---- Swap ----
    print_install "Memasang Swap"
    if [ ! -f /swapfile ]; then
        dd if=/dev/zero of=/swapfile bs=1024 count=1048576 status=none
        chmod 600 /swapfile
        mkswap /swapfile >/dev/null 2>&1
        swapon /swapfile >/dev/null 2>&1 || print_warn "swapon gagal"
        grep -q '^/swapfile' /etc/fstab || echo "/swapfile      swap swap   defaults    0 0" >> /etc/fstab
    fi

    # swappiness
    local CONF=/etc/sysctl.d/99-swappiness.conf
    sed -i '/^[[:space:]]*vm\.swappiness[[:space:]]*=/d' /etc/sysctl.conf 2>/dev/null || true
    local f
    for f in /etc/sysctl.d/*.conf; do
        [ -f "$f" ] || continue
        [ "$f" = "$CONF" ] && continue
        sed -i '/^[[:space:]]*vm\.swappiness[[:space:]]*=/d' "$f"
    done
    echo "vm.swappiness=80" > "$CONF"
    sysctl -p "$CONF" >/dev/null 2>&1 || true

    chronyd -q 'server 0.id.pool.ntp.org iburst' >/dev/null 2>&1 || true

    grep -q 'soft nofile 65535' /etc/security/limits.conf 2>/dev/null || {
        echo "* soft nofile 65535" >> /etc/security/limits.conf
        echo "* hard nofile 65535" >> /etc/security/limits.conf
    }

    fetch "${hosting}/config/bbr.sh" /tmp/bbr.sh
    chmod +x /tmp/bbr.sh
    bash /tmp/bbr.sh >/dev/null 2>&1 || print_warn "bbr.sh gagal"
    print_success "Swap"
}

ins_epro() {
    print_install "Menginstall ePro WebSocket Proxy"

    if [[ -e /etc/systemd/system/ws.service ]]; then
        systemctl stop ws 2>/dev/null || true
        systemctl disable ws 2>/dev/null || true
        rm -f /etc/systemd/system/ws.service
    fi

    fetch "${hosting}/core/ws" /ws/ws
    chmod +x /ws/ws
    fetch "${hosting}/config/ws.conf" /ws/ws.conf
    chmod 644 /ws/ws.conf
    fetch "${hosting}/service/ws.service" /etc/systemd/system/ws.service

    # Blokir BitTorrent
    local s
    for s in "get_peers" "announce_peer" "find_node" "BitTorrent" \
             "BitTorrent protocol" "peer_id=" ".torrent" \
             "announce.php?passkey=" "torrent" "announce" "info_hash"; do
        iptables -C FORWARD -m string --string "$s" --algo bm -j DROP 2>/dev/null || \
            iptables -A FORWARD -m string --string "$s" --algo bm -j DROP 2>/dev/null || true
    done
    iptables-save > /etc/iptables.up.rules 2>/dev/null || true
    netfilter-persistent save >/dev/null 2>&1 || true

    apt-get autoclean -y >/dev/null 2>&1 || true
    apt-get autoremove -y >/dev/null 2>&1 || true
    print_success "ePro WebSocket Proxy"
}

slowdns() {
    print_install "Install service SlowDNS"

    # setup-slowdns.sh disimpan permanen supaya bisa dipakai lagi untuk
    # --status / --records / --regen-key setelah instalasi selesai.
    if wget -q --timeout=20 -O /usr/local/sbin/setup-slowdns.sh \
            "${hosting}/setup-slowdns.sh" 2>/dev/null; then
        chmod +x /usr/local/sbin/setup-slowdns.sh
        if [[ -n "$NS_DOMAIN" ]]; then
            bash /usr/local/sbin/setup-slowdns.sh --ns "$NS_DOMAIN" \
                || print_warn "SlowDNS gagal dipasang"
            print_success "Service SlowDNS"
        else
            print_warn "Domain SlowDNS kosong — SlowDNS dilewati"
            print_warn "Pasang nanti: bash /usr/local/sbin/setup-slowdns.sh --ns ns.domain.com"
        fi
    else
        print_warn "setup-slowdns.sh tidak ditemukan — SlowDNS dilewati"
    fi
}

menu() {
    print_install "Memasang Menu"
    mkdir -p /cache
    cd /cache || die "cd /cache gagal"
    fetch "${hosting}/v1/menu.zip" /cache/menu.zip
    7z x -pprojectXDVpnAutoSCV1 menu.zip >/dev/null 2>&1 || die "ekstrak menu gagal"
    chmod +x menu/* 2>/dev/null || true
    mkdir -p /usr/local/style
    mv menu/style.sh /usr/local/style/ 2>/dev/null || true
    mv menu/* /usr/sbin/ 2>/dev/null || true
    cd / || true
    rm -rf /cache

    fetch "${hosting}/config/version" /root/.versi

    fetch "${hosting}/core/speedtest" /usr/sbin/speedtest
    chmod +x /usr/sbin/speedtest

    fetch "${hosting}/core/xdtunnel-${ARCH}" /usr/sbin/xdtunnel
    chmod +x /usr/sbin/xdtunnel

    fetch "${hosting}/cron/daily_reboot" /etc/cron.d/daily_reboot
    fetch "${hosting}/cron/xdtunnel-service" /etc/cron.d/xdtunnel-service
    systemctl restart cron 2>/dev/null || service cron restart 2>/dev/null || true

    grep -q '^menu xdxl' /root/.profile 2>/dev/null || echo "menu xdxl" >> /root/.profile
    chmod 644 /root/.profile

    /usr/sbin/xdtunnel init >/dev/null 2>&1 || print_warn "xdtunnel init gagal"

    print_success "Menu"
}

# ============================================================================
#  payload_shim — mux HTTPUpgrade + payload kamuflase (mode PROXY 1FTunnel)
#
#  Shim mendengarkan di 10007 dan menjadi pintu masuk untuk klien yang
#  memakai payload custom (decoy + magic bytes). Klien httpupgrade biasa
#  TIDAK lewat sini — mereka tetap lewat nginx 10100 seperti sebelumnya.
#
#  Alur:
#    haproxy :443 -> nginx :10100 -> location ~ /payload -> shim :10007
#                                 -> xray :2001x  (VLESS/VMESS/Trojan/SS)
#                                 -> ws :10015    (SSH-WS)
# ============================================================================
payload_shim() {
    print_install "Menginstall Payload Shim (mode PROXY)"

    fetch "${hosting}/core/xd-payload-shim-${ARCH}.gz" /tmp/xd-payload-shim.gz
    gzip -dc /tmp/xd-payload-shim.gz > /usr/local/bin/xd-payload-shim \
        || die "ekstrak shim gagal"
    chmod +x /usr/local/bin/xd-payload-shim
    rm -f /tmp/xd-payload-shim.gz

    fetch "${hosting}/config/xd-payload-shim.env" /etc/xd-payload-shim.env
    chmod 644 /etc/xd-payload-shim.env

    fetch "${hosting}/service/xd-payload-shim.service" \
        /etc/systemd/system/xd-payload-shim.service
    chmod 644 /etc/systemd/system/xd-payload-shim.service

    # SHIM_MAGIC dan SHIM_101 sengaja TIDAK ditulis ke .env.
    # systemd membaca EnvironmentFile secara literal (tanpa unescape shell),
    # jadi menulis "\r\n" di sana akan terkirim sebagai backslash mentah dan
    # merusak banner 101. Nilai default ada di dalam binary (raw string Go).

    systemctl daemon-reload >/dev/null 2>&1 || true
    systemctl enable xd-payload-shim >/dev/null 2>&1 || true
    systemctl restart xd-payload-shim >/dev/null 2>&1 \
        || print_warn "xd-payload-shim gagal start"

    print_success "Payload Shim"
}

enable_services() {
    print_install "Enable & Restart All Service"
    local svc
    local -a services=(
        openvpn cron nginx haproxy xray rc-local dropbear netfilter-persistent
        fail2ban ws xd-payload-shim udpgw-1 udpgw-2 udpgw-3
    )
    systemctl daemon-reload >/dev/null 2>&1 || true
    for svc in "${services[@]}"; do
        systemctl enable "$svc" >/dev/null 2>&1 || true
    done
    for svc in "${services[@]}"; do
        systemctl restart "$svc" >/dev/null 2>&1 || print_warn "$svc gagal restart"
    done
    print_success "Enable & Restart All Service"
}

# ============================================================================
#  BAGIAN 4 — JALANKAN
# ============================================================================
install_all() {
    first_setup
    base_package
    pasang_domain
    make_folder_xray
    password_default
    pasang_ssl
    install_xray
    password_sshd
    ins_vnstat
    ins_backup
    ins_epro
    slowdns
    menu
    payload_shim
    enable_services
}

install_all

# ============================================================================
#  BAGIAN 5 — SELESAI
# ============================================================================
echo "Xdxl Store" > /etc/.license
history -c 2>/dev/null || true
echo "unset HISTFILE" >> /etc/profile

cd /root || true
rm -f /root/openvpn /root/key.pem /root/cert.pem /root/domain
rm -f /root/*.zip /root/LICENSE /root/README.md
# JANGAN hapus /root/*.sh — installer lama melakukannya dan itu menghapus
# skrip milik user. Hanya hapus file sementara milik installer ini.
rm -f /root/install.sh /tmp/setup-slowdns.sh /tmp/bbr.sh /tmp/rsyslog_install.sh
echo "$(date +%Y-%m-%d)" > /root/.ins-date

# Notifikasi Telegram (opsional — isi kalau mau)
CHATID="${CHATID:-}"
KEY="${KEY:-}"
if [[ -n "$CHATID" && -n "$KEY" ]]; then
    URL="https://api.telegram.org/bot${KEY}/sendMessage"
    TEXT="
<code>────────────────────</code>
<b>🐉 NEW VPS INSTALL 🐉️</b>
<code>────────────────────</code>
<code>Client  :</code> <code>${LICENSE_NAME}</code>
<code>IP      :</code> <code>${IP}</code>
<code>Domain  :</code> <code>${DOMAIN}</code>
<code>ISP     :</code> <code>${ISP}</code>
<code>City    :</code> <code>${CITY}</code>
<code>Expired :</code> <code>${LICENSE_EXP}</code>
<code>────────────────────</code>
"
    curl -s --max-time 10 -d "chat_id=${CHATID}&disable_web_page_preview=1&text=${TEXT}&parse_mode=html" "$URL" >/dev/null 2>&1 || true
fi

clear
lane_atas
echo -e "${g}        INSTALL SELESAI        ${NC}"
lane_bawah
echo ""
echo -e "  Client   : ${w}${LICENSE_NAME}${NC}"
echo -e "  IP VPS   : ${w}${IP}${NC}"
echo -e "  Domain   : ${w}${DOMAIN}${NC}"
echo -e "  SlowDNS  : ${w}${NS_DOMAIN:-(tidak dipakai)}${NC}"
echo -e "  Expired  : ${w}${LICENSE_EXP}${NC}"
echo ""
echo -e "  Ketik ${g}menu${NC} untuk membuka panel."
echo ""
