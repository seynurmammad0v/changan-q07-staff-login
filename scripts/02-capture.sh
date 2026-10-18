#!/bin/bash
# Шаг 2. Пишем весь трафик головного устройства в pcap.
# Запуск:  sudo ./02-capture.sh [имя_сессии]
# Остановка: Ctrl+C
set -eu

[ "$(id -u)" -eq 0 ] || { echo "Нужен sudo: sudo $0 $*"; exit 1; }

IFACE=bridge100
NAME="${1:-session}"
DIR="$(cd "$(dirname "$0")/../captures" && pwd)"
STAMP=$(date +%Y%m%d-%H%M%S)
OUT="$DIR/${NAME}-${STAMP}.pcap"

ifconfig "$IFACE" >/dev/null 2>&1 || { echo "Нет $IFACE — Internet Sharing не включён (см. 01-hotspot.sh)"; exit 1; }

CAR_IP="${CAR_IP:-}"
if [ -n "$CAR_IP" ]; then
  FILTER="host $CAR_IP"
  echo ">> Фильтр только по ГУ: $CAR_IP"
else
  # Весь трафик клиентов раздачи, кроме болтовни самого Mac
  FILTER="not arp and not (port 5353 or port 5355)"
  echo ">> Пишем всех клиентов раздачи (CAR_IP не задан)"
fi

echo ">> Интерфейс : $IFACE"
echo ">> Файл      : $OUT"
echo ">> Фильтр    : $FILTER"
echo ">> Ctrl+C чтобы остановить."
echo

# -s0 полный пакет, -U построчный сброс на диск (чтобы не потерять при Ctrl+C)
exec tcpdump -i "$IFACE" -s 0 -U -w "$OUT" $FILTER
