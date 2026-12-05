#!/bin/bash
# Шаг 4. Прозрачный перехват TLS с ГУ: проверяем, валидирует ли оно сертификаты.
# Запуск: sudo ./04-mitm.sh
# Остановка: Ctrl+C (правила pf снимаются автоматически)
set -u

[ "$(id -u)" -eq 0 ] || { echo "Нужен sudo: sudo $0"; exit 1; }

CAR_IP="${CAR_IP:-192.168.2.2}"
IFACE=bridge100
PORT="${PORT:-8082}"
REAL_USER="${SUDO_USER:-$(stat -f%Su /dev/console)}"
CONF=/tmp/q07-pf.conf

cleanup() {
  echo
  echo ">> Снимаю правила pf…"
  pfctl -F all -f /etc/pf.conf >/dev/null 2>&1
  pfctl -d >/dev/null 2>&1
  [ -n "${REAL_USER:-}" ] && chown -R "$REAL_USER" "/Users/$REAL_USER/.mitmproxy" 2>/dev/null
  echo ">> Готово. Сеть вернулась в обычный режим."
}
trap cleanup EXIT INT TERM

echo ">> Сохраняю текущие правила pf"
pfctl -s rules > /tmp/q07-pf-backup.txt 2>/dev/null

cat > "$CONF" <<RULES
rdr pass on $IFACE inet proto tcp from $CAR_IP to any port 443 -> 127.0.0.1 port $PORT
RULES

echo ">> Заворачиваю 443 с $CAR_IP на mitmproxy:$PORT"
pfctl -f "$CONF" 2>&1 | grep -v "^$"
pfctl -e 2>&1 | grep -v "^$"
sysctl -w net.inet.ip.forwarding=1 >/dev/null

echo ">> Запускаю mitmdump от пользователя $REAL_USER"
echo ">> Смотрим в вывод: какие хосты ПРОШЛИ хендшейк, а какие оборвались."
echo

# Прозрачный режим на macOS читает состояние pf через /dev/pf -> нужен root.
# Конфиг и CA держим в домашнем каталоге пользователя, не в /var/root.
CONFDIR="/Users/$REAL_USER/.mitmproxy"
FLOWS="$(cd "$(dirname "$0")/.." && pwd)/captures/flows-$(date +%H%M%S).mitm"
mkdir -p "$(dirname "$FLOWS")"
echo ">> Потоки пишутся в: $FLOWS"
mkdir -p "$CONFDIR"
ADDON="${ADDON:-}"
ADDON_ARGS=""
if [ -n "$ADDON" ]; then
  echo ">> Аддон подмены: $ADDON (вариант ответа: ${VARIANT:-1})"
  ADDON_ARGS="-s $ADDON"
fi

# Перехватываем ТОЛЬКО эндпоинт авторизации. Остальные хосты Changan
# (mutsys, huapp2, vboss2) сертификат ПРОВЕРЯЮТ: если лезть и к ним,
# у них валится хендшейк и ГУ начинает циклиться на переподключениях.
ALLOW="${ALLOW:-vein2\.sda\.changan\.com\.cn}"
echo ">> Перехватываем только: $ALLOW  (остальное проходит насквозь)"

VARIANT="${VARIANT:-1}" MENU="${MENU:-empty}" mitmdump $ADDON_ARGS \
  --allow-hosts "$ALLOW" \
  --set confdir="$CONFDIR" \
  --mode "transparent@$PORT" \
  --showhost \
  --ssl-insecure \
  --set termlog_verbosity=info \
  --set flow_detail=3 \
  -w "$FLOWS"
