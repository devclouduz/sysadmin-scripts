# =============================================================
# MikroTik RouterOS — ikki provayder (dual ISP) + avtomatik failover
# =============================================================
# Sxema:
#   ether1 — ISP-A (asosiy)
#   ether2 — ISP-B (zaxira)
#   bridge-lan — ichki tarmoq
#
# Ish prinsipi: rekursiv marshrutlash orqali har bir provayder
# alohida tekshiriladi. ISP-A yiqilsa, trafik avtomatik ISP-B ga o'tadi
# va ISP-A tiklanganda o'zi qaytadi.
#
# DIQQAT: quyidagi qiymatlarni o'z tarmog'ingizga moslang:
#   1.1.1.1 / 8.8.8.8   — tekshiruv uchun ping manzillari
#   192.0.2.1           — ISP-A shlyuzi
#   198.51.100.1        — ISP-B shlyuzi
#   192.168.10.0/24     — ichki tarmoq
#
# Muallif: Akbarov Mustafo | devstack.uz
# =============================================================

# ---------- 1. Interfeys ro'yxati ----------
/interface list
add name=WAN
add name=LAN

/interface list member
add interface=ether1 list=WAN comment="ISP-A"
add interface=ether2 list=WAN comment="ISP-B"
add interface=bridge-lan list=LAN

# ---------- 2. IP manzillar ----------
/ip address
add address=192.0.2.10/30    interface=ether1     comment="ISP-A"
add address=198.51.100.10/30 interface=ether2     comment="ISP-B"
add address=192.168.10.1/24  interface=bridge-lan comment="LAN"

# ---------- 3. Tekshiruv manzillariga statik marshrut ----------
# Har bir provayder o'z ping manzili orqali kuzatiladi
/ip route
add dst-address=1.1.1.1/32 gateway=192.0.2.1    scope=10 comment="ISP-A check"
add dst-address=8.8.8.8/32 gateway=198.51.100.1 scope=10 comment="ISP-B check"

# ---------- 4. Asosiy marshrutlar (rekursiv) ----------
# distance=1 — asosiy kanal, distance=2 — zaxira
add dst-address=0.0.0.0/0 gateway=1.1.1.1 distance=1 \
    check-gateway=ping target-scope=11 comment="default via ISP-A"
add dst-address=0.0.0.0/0 gateway=8.8.8.8 distance=2 \
    check-gateway=ping target-scope=11 comment="default via ISP-B (backup)"

# ---------- 5. NAT ----------
/ip firewall nat
add chain=srcnat out-interface-list=WAN action=masquerade comment="LAN -> Internet"

# ---------- 6. Firewall (minimal xavfsiz to'plam) ----------
/ip firewall filter
add chain=input action=accept connection-state=established,related comment="established"
add chain=input action=accept protocol=icmp comment="ping"
add chain=input action=accept in-interface-list=LAN comment="LAN -> router"
add chain=input action=drop in-interface-list=WAN comment="WAN dan kirishni bloklash"

add chain=forward action=accept connection-state=established,related
add chain=forward action=drop connection-state=invalid
add chain=forward action=accept in-interface-list=LAN out-interface-list=WAN
add chain=forward action=drop comment="qolgan hammasini bloklash"

# ---------- 7. DNS ----------
/ip dns
set servers=1.1.1.1,8.8.8.8 allow-remote-requests=yes

/ip firewall filter
add chain=input protocol=udp dst-port=53 in-interface-list=WAN action=drop \
    comment="tashqaridan DNS so'rovlarini bloklash"
add chain=input protocol=tcp dst-port=53 in-interface-list=WAN action=drop

# ---------- 8. Netwatch — kanal almashganda log ----------
/tool netwatch
add host=1.1.1.1 interval=30s \
    up-script=":log info \"ISP-A tiklandi\"" \
    down-script=":log warning \"ISP-A yiqildi — ISP-B ga o'tildi\""

# ---------- 9. Tekshirish ----------
# /ip route print detail        — qaysi marshrut faol
# /tool netwatch print          — kanallar holati
# /log print where topics~"info" — hodisalar tarixi
