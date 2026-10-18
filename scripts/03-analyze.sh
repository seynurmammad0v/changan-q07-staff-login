#!/bin/bash
# Шаг 3. Разбор pcap: куда ходило ГУ, какие домены, какие эндпоинты.
# Запуск: ./03-analyze.sh ../captures/session-XXXX.pcap
set -eu

PCAP="${1:-}"
[ -n "$PCAP" ] && [ -f "$PCAP" ] || { echo "Использование: $0 <файл.pcap>"; exit 1; }

HAVE_TSHARK=0; command -v tshark >/dev/null && HAVE_TSHARK=1

echo "############ 1. Кто с кем разговаривал ############"
if [ "$HAVE_TSHARK" = 1 ]; then
  tshark -r "$PCAP" -q -z conv,tcp 2>/dev/null | head -30
else
  tcpdump -nr "$PCAP" 2>/dev/null | awk '{print $3" -> "$5}' | sed 's/\.[0-9]*:*$//' | sort | uniq -c | sort -rn | head -30
fi

echo
echo "############ 2. DNS-запросы (что именно резолвило ГУ) ############"
if [ "$HAVE_TSHARK" = 1 ]; then
  tshark -r "$PCAP" -Y 'dns.flags.response==0' -T fields -e dns.qry.name 2>/dev/null \
    | sort | uniq -c | sort -rn | head -60
else
  tcpdump -nr "$PCAP" -s0 'udp port 53' 2>/dev/null | grep -oE 'A\? [a-zA-Z0-9._-]+' | awk '{print $2}' | sort | uniq -c | sort -rn | head -60
fi

echo
echo "############ 3. TLS SNI — домены за HTTPS (без расшифровки) ############"
if [ "$HAVE_TSHARK" = 1 ]; then
  tshark -r "$PCAP" -Y 'tls.handshake.type==1' -T fields \
    -e ip.dst -e tls.handshake.extensions_server_name 2>/dev/null \
    | sort -u | grep -v '^\s*$' | head -60
else
  echo "  (нужен tshark: brew install wireshark)"
fi

echo
echo "############ 4. Открытый HTTP — тут самое интересное ############"
if [ "$HAVE_TSHARK" = 1 ]; then
  tshark -r "$PCAP" -Y 'http.request' -T fields \
    -e http.request.method -e http.host -e http.request.uri 2>/dev/null | head -60
  echo "--- тела POST-запросов ---"
  tshark -r "$PCAP" -Y 'http.request.method=="POST"' -T fields -e http.file_data 2>/dev/null | head -20
fi

echo
echo "############ 5. Ищем следы авторизации / VIN в открытом виде ############"
strings "$PCAP" | grep -iE 'vin|auth|token|verify|activate|engineer|factory|staff|login|password|sign' \
  | sort -u | head -60
