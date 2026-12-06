#!/bin/bash
# Шаг 7. Восстановление обхода Vecentek после перезагрузки машины.
#
# Зачем. Оба свойства, которыми снимается проверка подписи APK
# (см. FINDINGS.md, «РЕШЕНО: установка произвольных APK на ГУ»), —
# НЕ persist.*, init их при старте не восстанавливает, а на user-билде
# /data/local.prop не читается. Значит после каждого выключения машины
# их надо проставить заново, иначе любая установка снова упрётся в
# "Vecentek failed to verify APK result".
#
# Права на установку (AppOps REQUEST_INSTALL_PACKAGES и
# MANAGE_EXTERNAL_STORAGE) перезагрузку переживают — они в настройках
# системы. Скрипт всё равно проставляет их повторно: это идемпотентно и
# спасает, если приложение переустановили (при переустановке AppOps
# сбрасываются в дефолт).
#
# ВАЖНО: сам ADB тоже выключается при перезагрузке. Сначала включи его
# через инженерное меню, иначе скрипту не с чем работать.
#
# Запуск:  ./scripts/07-restore.sh
set -u

# Приложения, которым разрешаем ставить APK. Добавляй сюда новые.
INSTALLERS=(
  com.shihab.diplay            # DiPlay (CarPlay), умеет обновлять сам себя
  me.zhanghai.android.files    # Material Files, ставит APK с флешки
)
# Кому нужен полный доступ к хранилищу, чтобы видеть флешку целиком.
STORAGE=(
  me.zhanghai.android.files
)

echo "=== ГУ на связи? ==="
if ! adb get-state >/dev/null 2>&1; then
  echo "  ADB не видит устройство."
  echo "  Включи ADB в инженерном меню ГУ, потом запусти скрипт снова."
  exit 1
fi
adb devices -l | sed -n '2p' | sed 's/^/  /'

echo
echo "=== Сколько ГУ не перезагружалась ==="
# Если здесь мало времени, а свойства пустые — значит машина была выключена.
adb shell 'cat /proc/uptime' 2>/dev/null | cut -d. -f1 \
  | awk '{printf "  %d ч %d мин\n", $1/3600, ($1%3600)/60}'

echo
echo "=== Свойства обхода ==="
# ro.build.tags менять не нужно и нельзя: прошивка и так подписана
# тестовыми ключами, на этом обход и держится. Просто проверяем.
TAGS=$(adb shell getprop ro.build.tags 2>/dev/null | tr -d '\r')
echo "  ro.build.tags       = ${TAGS:-?}"
case "$TAGS" in
  *test-keys*) ;;
  *) echo "  !! Без test-keys обход не сработает: APKVerityUtil.isDebug() вернёт false."
     echo "     Прошивку, видимо, обновили. Перечитай FINDINGS.md."
     exit 1 ;;
esac

adb shell setprop vecentek.model 1
adb shell setprop debug.ro.debuggable 1

VM=$(adb shell getprop vecentek.model 2>/dev/null | tr -d '\r')
DBG=$(adb shell getprop debug.ro.debuggable 2>/dev/null | tr -d '\r')
echo "  vecentek.model      = ${VM:-пусто}"
echo "  debug.ro.debuggable = ${DBG:-пусто}"

if [ "$VM" != "1" ] || [ "$DBG" != "1" ]; then
  echo "  !! Свойства не проставились. Без них установка APK работать не будет."
  exit 1
fi
echo "  -> обход активен"

echo
echo "=== Право ставить APK ==="
for p in "${INSTALLERS[@]}"; do
  if ! adb shell "pm list packages $p" 2>/dev/null | grep -q "package:$p"; then
    echo "  $p — не установлен, пропускаю"
    continue
  fi
  adb shell "appops set $p REQUEST_INSTALL_PACKAGES allow" >/dev/null 2>&1
  R=$(adb shell "appops get $p REQUEST_INSTALL_PACKAGES" 2>/dev/null | tr -d '\r')
  echo "  $p -> ${R:-нет данных}"
done

echo
echo "=== Полный доступ к хранилищу (видеть флешку) ==="
for p in "${STORAGE[@]}"; do
  if ! adb shell "pm list packages $p" 2>/dev/null | grep -q "package:$p"; then
    echo "  $p — не установлен, пропускаю"
    continue
  fi
  adb shell "appops set $p MANAGE_EXTERNAL_STORAGE allow" >/dev/null 2>&1
  R=$(adb shell "appops get $p MANAGE_EXTERNAL_STORAGE" 2>/dev/null | tr -d '\r')
  echo "  $p -> ${R:-нет данных}"
done

echo
echo "=== Съёмные носители ==="
# Флешка появляется отдельным томом; если её нет, список будет коротким.
adb shell 'sm list-volumes all' 2>/dev/null | sed 's/^/  /'

echo
echo "Готово. Теперь APK ставятся: adb install -r -g app.apk,"
echo "или тапом по .apk в Files прямо на ГУ."
