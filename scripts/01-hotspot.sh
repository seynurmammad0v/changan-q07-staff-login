#!/bin/bash
# Шаг 1. Проверка, что раздача Wi-Fi с Mac поднялась и ГУ может к ней подключиться.
set -u

echo "=== Источник интернета (должен быть iPhone USB / en7) ==="
route -n get default 2>/dev/null | awk '/interface|gateway/{print "  " $0}'
SRC=$(route -n get default 2>/dev/null | awk '/interface:/{print $2}')
echo "  -> аплинк: ${SRC:-НЕТ}"
[ "${SRC:-}" = "en7" ] || echo "  !! ожидали en7 (iPhone USB). Проверь кабель и Режим модема."

echo
echo "=== Интерфейс раздачи (bridge100 создаётся Internet Sharing) ==="
if ifconfig bridge100 >/dev/null 2>&1; then
  ifconfig bridge100 | awk '/inet |status|member/{print "  " $0}'
  GW=$(ifconfig bridge100 | awk '/inet /{print $2}')
  echo "  -> шлюз для ГУ: ${GW:-?}  (ГУ получит адрес в этой же /24)"
else
  echo "  bridge100 НЕТ -> Internet Sharing выключен."
  echo "  Включи: System Settings -> General -> Sharing -> Internet Sharing"
  echo "    Share from: iPhone USB"
  echo "    To computers using: Wi-Fi   (Wi-Fi Options: имя сети + WPA2 пароль)"
  exit 1
fi

echo
echo "=== Имя раздаваемой сети ==="
defaults read /Library/Preferences/SystemConfiguration/com.apple.nat 2>/dev/null \
  | grep -E "NetworkName|Enabled|Device" | sed 's/^/  /' || echo "  (nat.plist недоступен без sudo)"

echo
echo "=== Кто уже подключён к раздаче ==="
arp -i bridge100 -a 2>/dev/null | sed 's/^/  /' || echo "  пока никого"
echo
echo "Подключи ГУ машины к этой Wi-Fi сети и запусти скрипт ещё раз — клиент появится в списке."
