# Q07 — что видно в трафике ГУ

Захват: bridge100, фильтр host 192.168.2.2, начало 2026-10-18 16:19:20.
ГУ: MAC 38:2a:8b:32:20:e3.

## Облако Changan — всё на одном IP 8.154.32.10, TLS 1.2

| SNI | Характер обращений | Вывод |
|---|---|---|
| `tusys2.sda.changan.com.cn` | периодический, парами, каждые 20-45 с | фоновый кипалайв/телеметрия |
| `sds.sda.changan.com.cn` | редкий | служебный |
| `vein2.sda.changan.com.cn` | **только 3 раза, непериодично** | **кандидат: авторизация** |

### Хронология vein2

    t=8.7s    16:19:30
    t=122.7s  16:21:24   <- попытка входа в Staff Login
    t=141.9s  16:21:43   <- повторная попытка

tusys2 для сравнения: 5, 8, 15, 56, 80, 121, 135, 177, 201 — ровный период.
vein2 в этот ритм не укладывается: срабатывает по событию.

Объём обмена у vein2 (10.0-11.0 КБ) не отличается от tusys2 (7.7-10.3 КБ),
то есть по размеру их не различить — различает только характер во времени.

## Прочие хосты

- `license.minieye.tech` — лицензия ADAS-камеры MiniEye
- `autoapi.amap.com` — карты AutoNavi
- `umidiot.aliapp.org` — Alibaba UMID, отпечаток устройства
- `47.99.177.190:18863` — телематика на нестандартном порту
- `114.55.43.106:80` — НЕ http, бинарный хартбит по 4-6 байт
- `8.8.8.8` ICMP — проверка наличия интернета
- `*.qqmusic.qq.com`, `httpdns.kg.qq.com` — QQ Music

## Важное ограничение

**DNS-запросов от ГУ нет вообще.** Все имена уже в кэше. Значит подмена DNS
сработает только после сброса кэша — то есть после перезагрузки ГУ,
уже находясь в нашей сети.

## Статус гипотезы

Корреляция vein2 с попытками входа — на 3 наблюдениях. Это зацепка, НЕ доказательство.
Нужен контрольный опыт: ровно одна попытка в точно зафиксированное время.

## ПОДТВЕРЖДЕНО: vein2 = эндпоинт авторизации

Контрольный опыт 2026-10-18:

    16:24:37 - 16:26:07   90 с полной тишины      -> vein2: 0 обращений
    16:26:55              одна попытка Staff Login -> vein2: 1 обращение
    16:26:55 - 16:28:12   80 с тишины после        -> vein2: 0 новых

Фон при этом шёл (хартбит 114.55.43.106:80, ICMP 8.8.8.8, tusys2 в 16:24:48),
то есть захват был заведомо живой. Одна попытка = ровно одно соединение.

Вывод: проверка Staff Login СЕРВЕРНАЯ. Ломать APK звонилки не нужно.

## Следующий вопрос

Валидирует ли ГУ TLS-сертификат вообще?

- НЕ валидирует -> можно эмулировать vein2 локально, своим сервером.
- Валидирует    -> нужен свой CA в доверенных на ГУ -> нужен root -> нужен ADB -> тупик.

Проверяется прозрачным перехватом: pf rdr заворачивает 443 с ГУ на mitmproxy.
Если ГУ завершит хендшейк с сертификатом mitmproxy - значит не проверяет.

## ПРОРЫВ: сертификаты НЕ валидируются

Прозрачный перехват mitmproxy (pf rdr, 2026-10-18 16:33) прошёл успешно.
ГУ приняло подставной сертификат без единого возражения.

    POST https://vein2.sda.changan.com.cn/tu-apigw/sda-perm...  HTTP/2.0
      << HTTP/2.0 200 OK  260b
    POST https://vein2.sda.changan.com.cn/tu-apigw/sda-perm...  HTTP/2.0
      << HTTP/2.0 200 OK  75b

Эндпоинт авторизации: /tu-apigw/sda-perm... (sda-permission), протокол HTTP/2.

Две POST подряд -> похоже на пару "запрос челленджа" + "проверка пароля".

Исключение: 43.135.106.82:443 прошёл сырым TCP, перехват не удался.
Значит pinning у Changan местами есть, но на SDA его НЕТ.

### Что это означает

Авторизацию Staff Login можно эмулировать локально:
подменить vein2 своим сервером и отвечать вместо облака Changan.
Платные сервисы и "калькуляторы по VIN" для этого не нужны.

## ПРОТОКОЛ Staff Login — вскрыт полностью

База: https://vein2.sda.changan.com.cn  (= 8.154.32.10), HTTP/2, клиент okhttp/4.12.0

### Общие заголовки

    authorization:   VCS-HMAC-SHA256 Signature=<64 hex>
    x-vcs-nonce:     <4 символа>
    x-vcs-timestamp: <epoch ms>
    x-vcs-hu-token:  sda-<uuid>        <- токен головного устройства
    cookie:          SESSION=<base64>

### Шаг 1 — запрос ключа шифрования

    POST /tu-apigw/sda-perm-mgt/api/v1/login/getCryptoKey
    {"username": "<логин>"}

    200 {"code":0, "data":"<base64 RSA-1024 public key, DER SPKI>",
         "msg":"", "success":true}

Ключ РАЗНЫЙ при каждом запросе — сервер генерирует пару на сессию.

### Шаг 2 — собственно логин

    POST /tu-apigw/sda-perm-mgt/api/v1/login/in
    {"password":"<base64, 128 байт = RSA-1024 шифротекст>",
     "captcha":"<5 цифр>",
     "username":"<логин>"}

    200 {"code":30000, "msg":"用户名、密码或验证码错误", "success":false}
        (= "неверное имя пользователя, пароль или код проверки")

### Почему это важно

Пароль шифруется публичным ключом сервера — подделать его нельзя.
НО подделывать его и не нужно: ГУ не проверяет TLS-сертификат,
значит мы контролируем ОТВЕТ сервера.

Достаточно вернуть на /login/in ответ вида {"code":0,"success":true,...}
вместо code:30000 — и клиент получит "вход выполнен".

### Что ещё неизвестно

Образца УСПЕШНОГО ответа у нас нет (все попытки были неверными).
Неизвестно, какие поля ГУ ждёт в data при успехе: токен, роли, список прав.
Подбирается итеративно: подставляем ответ, смотрим на поведение ГУ.

## ADB — подключение получено, установка APK заблокирована

Дата: 2026-12-06

### Как поднимается ADB

Порядок строго такой, иначе Mac не видит ГУ:

1. Staff Login (Телефон -> `*#*#888` -> вызов), логин `GCFgchgc`, пароль любой,
   капча любые 5 цифр. Ответ сервера подменяется mitm-аддоном.
2. `CarDebug` -> включить тумблер ADB
3. `CarDebug` -> `USB Mode Switch`, дождаться `Switch to USB mode success`
4. СРАЗУ воткнуть кабель USB-A <-> USB-A (через переходник в USB-C на Mac)

ПОДТВЕРЖДЕНО: `USB Mode Switch` перезагрузку НЕ переживает. После любого
ребута ГУ шаги 1-4 повторять целиком. Тумблер ADB, судя по всему, тоже.

Устройство: `62920db5`, `msmnile_gvmq`, SA8155 (Snapdragon 8155), Android 11.

### Что adbd на ГУ разрешает и что нет

| Операция                       | Статус |
|--------------------------------|--------|
| `adb shell` (команды чтения)   | работает |
| `setprop`                      | работает (но persist-проперти откатываются при ребуте) |
| `logcat`                       | работает, но буферы system/PackageManager отфильтрованы |
| `adb push`                     | ЗАБЛОКИРОВАН (любой файл, даже 13 байт; adbd рвёт соединение с EOF) |
| `adb pull`                     | ЗАБЛОКИРОВАН |
| запись через `adb shell "cat > файл"` | РАБОТАЕТ — обход sync-канала |
| `adb root`                     | нет, production build (`ro.debuggable=0`, `ro.secure=1`) |
| `su`                           | отсутствует |

Фальшивый успех: заблокированный `push` печатает `1 file pushed` и скорость
вида `548 MB/s`. Данные при этом не передаются. Проверять только `ls`/`md5sum`.

Передача APK на ГУ в обход блокировки:

    base64 -i DiPlay-0.2.21.apk | adb shell "base64 -d > /sdcard/DiPlay.apk"

Контрольная сумма сошлась байт в байт. Файл лежит на `/sdcard/DiPlay.apk`.

### Блокирует установку верификатор Vecentek

Все пути установки падают одинаково:

    INSTALL_FAILED_INVALID_APK: Vecentek failed to verify APK result

Перепробовано: `adb install`, `adb install -t`, `adb install -i com.android.vending`,
`pm install` с локального пути, `pm install-create` + `install-write` + `install-commit`.

ВАЖНО: передача данных НЕ является проблемой. Сессионная установка честно
отдаёт `Success: streamed 18704470 bytes`, падает только финальный коммит.
Единственное препятствие — проверка подписи.

Служба: `vecentekseservice` (Vecentek Secure Element), пакет
`com.vecentek.decoreapp` в `/system/app/DeCoreApp/DeCoreApp.apk`.
Управляется пропертей `persist.sys.hw.vecentekse`.

Попытка отключения ПРОВАЛИЛАСЬ:
- `setprop persist.sys.hw.vecentekse 0` проходит, значение меняется
- но служба уже запущена, а остановить её без root нельзя (`Must be root`)
- после перезагрузки проперти САМА ОТКАТЫВАЕТСЯ в `1`

Системного установщика APK на экране нет: интент `VIEW` на
`application/vnd.android.package-archive` не разрешается (Android 11 не
принимает `file://`), запуск `com.android.packageinstaller/.InstallStart`
напрямую стартует и молча закрывается без окна.

### Что осталось непроверенным

1. `Application Manager` в инженерном меню — вендорский установщик, возможно
   идёт привилегированным путём мимо проверки. APK уже лежит на `/sdcard/`.
2. `com.changan.appmarket` — вендорский магазин, скорее всего только whitelist.
3. Root ГУ — не пробовали. `ro.boot.verifiedbootstate=orange` (загрузчик
   разблокирован), то есть теоретически возможно.

### Инженерное меню: установщика APK в нём нет

Меню рисует `com.incall.apps.softmanager/.MainActivity` (работает под uid 1000,
system). Иконки в лаунчере нет, запускается только так:

    adb shell am start --display 0 -n com.incall.apps.softmanager/.MainActivity

Разделы: Version number, LOG, USB switching, App navigation, Partition
information, Scene reconstruction, Offline configuration, EDC diagnosis,
Screen diagnostics, Full inspection, Navigation debugging, Language switch.

`USB switching` -> кнопки `SWITCH TO USB FLASH DRIVE MODE` и `SWITCH TO ADB MODE`.
Это и есть тот самый USB Mode Switch.

`App navigation` — НЕ менеджер приложений, а набор отладочных кнопок: нативные
настройки, диагностика TBOX, высота пневмоподвески, настройки журнала,
переключение production/pre-production, логи QQ Music, калибровка.

Установщика APK в меню нет НИ В ОДНОМ разделе. Системного установщика
(`com.android.packageinstaller`) на экране тоже нет — активность стартует и
молча закрывается.

### Проверка Vecentek — локальная, не серверная

Установка падает за 1 секунду (01:22:13 -> 01:22:14). Обращений к сети в этот
момент нет: соединения с `8.154.32.10:443` идут фоном каждые ~30 с и к
установке отношения не имеют (проверено по логу mitmproxy).

Значит подменой ответа сервера, как со Staff Login, проверку НЕ обойти.
Остаётся только root.

### Полезное: ГУ управляется через ADB

Скриншот:  `adb exec-out screencap -p > gu.png`
Нажатие:   `adb shell input tap X Y`

Разрешение экрана 2560x1600.

## Application Manager — путь в обход верификатора

Найден во ВТОРОМ инженерном меню (не в `softmanager`, а в CarDebug):

    com.incall.apps.intelligenthmi/.module.cardebug.mvvm.v.activity.CarDebugActivity

Заголовок окна: `Engineering Mode`. Вкладки: Vehicle Copy, File Verification,
Debug Switch, Speed Test, Same Version Upgrade, **Application Manager**,
USB Mode Switch.

Свой лог пишет под тегом `[CaEngineeringMode]` (скобки входят в имя тега,
поэтому `adb logcat -s` его НЕ берёт — фильтровать через grep).

### Что умеет вкладка Application Manager

| Поле | Значение |
|---|---|
| Server | 4 заводских сервера Changan + **Custom** |
| Select application | `com.changan.acscenter`, `ACSRUN`, `ACSRuntime` |
| Поля версий | Effective Version / Test version |
| Кнопки | Upgrade now, Uninstall |

`Custom` принимает произвольный адрес сервера. Подтверждено логом:

    [ApplicationUpgradeFragment] confirmCustomServer customServer = http://192.168.2.1:8088

Порядок работы: ГУ забирает с сервера список версий -> заполняет два поля ->
пользователь выбирает версию -> Upgrade now качает и ставит. Без выбранной
версии кнопка выдаёт toast `Please select the upgrade version`.

Установщик здесь заводской, привилегированный — это и есть кандидат на обход
проверки Vecentek, которая рубит все пути через `pm install`.

### Где упёрлись

Поля версий остаются пустыми. При выборе приложения появляется `Processing..`,
но за списком версий ГУ к нашему серверу НЕ ОБРАЩАЕТСЯ: 0 запросов на 8088,
0 SYN-пакетов на 192.168.2.1 по tcpdump, в mitmproxy за это время только
фоновый трафик к Tencent.

Непроверенная гипотеза: список версий тянется не с ГУ по Wi-Fi, а через
телематический модуль (TBOX) по его собственной сотовой связи. Тогда адрес
из нашей локальной сети до него недостижим и Custom бесполезен.

Проверяется широким tcpdump: уходит ли от ГУ хоть одно соединение во время
`Processing..`.

### Инструмент

`scripts/05-fakeserver.py` — логирующий HTTP-сервер, пишет метод, путь,
заголовки и тело каждого запроса в `captures/appmgr-*.log`.

### Проверено: ГУ к своему серверу по Wi-Fi не ходит

Широкий tcpdump по всем адресам за цикл `Processing..` (01:33:07-01:33:49).
Соединений к `192.168.2.1` — НИ ОДНОГО. ГУ ходила только по фоновым адресам:

    8.8.8.8:7              проверка связи, повторяется
    8.154.32.10:443        Changan
    121.196.47.107:443     Changan
    43.159.233.91:443      Tencent
    8.154.42.234:18863     неопознанный сервис

Вывод: `Processing..` — локальный запрос версии УСТАНОВЛЕННОГО пакета (поэтому
`--`: `com.changan.acscenter` на ГУ не стоит). За списком доступных версий
приложение по Wi-Fi не обращается вообще.

Следующий шаг — не гадать, а прочитать. APK инженерного приложения вытащен
с ГУ (`adb exec-out` работает, в отличие от `adb pull`):

    adb exec-out "cat /system/app/IntelligentHMI/IntelligentHMI.apk" > IntelligentHMI.apk

Лежит в `captures/IntelligentHMI.apk`, 159 МБ (captures/ в .gitignore).
Разобрать `ApplicationUpgradeFragment` и найти, какой URL и порт он собирает
из customServer и когда шлёт запрос.

## Vecentek режет по вызывающему, а не по APK

РЕШАЮЩИЙ ЭКСПЕРИМЕНТ: системный APK, подписанный самим Changan
(`/system/app/HTMLViewer/HTMLViewer.apk`, вытащен с этой же ГУ), при попытке
поставить обратно даёт ТУ ЖЕ ошибку:

    INSTALL_FAILED_INVALID_APK: Vecentek failed to verify APK result

Значит это НЕ проверка подписи и не белый список приложений. Блокируется сам
вызов от пользователя `shell` (uid 2000).

Перепробованы все кодовые пути установки Android 11 — результат одинаковый:

    adb install                      -> Vecentek
    adb install -t                   -> Vecentek
    adb install -i <любой пакет>     -> Vecentek
    adb install --incremental        -> Vecentek
    adb install --no-streaming       -> push заблокирован
    pm install /sdcard/...           -> Vecentek
    pm install-create/write/commit   -> Vecentek
    --install-reason                 -> Vecentek

Имя установщика (`-i`) роли не играет: пробовали com.changan.appmarket,
com.incall.apps.softmanager, com.vecentek.decoreapp, com.incall.apps.intelligenthmi.

### Кто ставить МОЖЕТ

Оба под `android.uid.system` (uid 1000) с `INSTALL_PACKAGES`:

    com.changan.appmarket              /system/app/AppMarket/AppMarket.apk     45 МБ
    com.incall.apps.softmanager        /system/app/IncallFota/IncallFota.apk   37 МБ

Магазин ставит через ту же `android.content.pm.PackageInstaller`, что и мы
(подтверждено строками в dex). Разница только в uid вызывающего.

Сервер магазина: `huapp.sda.changan.com.cn` (в коде также pre-huapp и
z1-pre-huapp). При запуске стучится на 146.103.89.54 и 183.66.200.209.

### Путь через флешку — закрыт

`IncallFota` умеет брать задания с USB: папка `/IncallUpgrade/`, архивы с
`config.json` и `version.json`. Но рядом `usbEncryptType.txt` — пакеты
шифруются. Это путь прошивки, он подписан, для APK не годится.
Ручной `am broadcast MEDIA_MOUNTED` система отбивает: protected broadcast.

### Что осталось

Подменить ответ сервера магазина `huapp.sda.changan.com.cn`: отдать ему
карточку приложения со ссылкой на наш APK. Тогда установку запустит сам
магазин под uid 1000, и проверка Vecentek не сработает.

Открытый вопрос: закреплён ли сертификат на huapp. Для vein2 закрепления НЕТ
(доказано), для huapp2/mutsys/vboss2 ЕСТЬ. Проверяется запуском mitmproxy
с `--allow-hosts` на huapp.

---

# РЕШЕНО: установка произвольных APK на ГУ

Проверка Vecentek обойдена, `pm install` работает. Проверено установкой
`DiPlay-0.2.21.apk` (`com.shihab.diplay`) — пакет лёг в `/data/app/`.

## Две команды

```
adb shell setprop vecentek.model 1
adb shell setprop debug.ro.debuggable 1
adb install -r -g /путь/к/app.apk
```

Обе проперти НЕ персистентные: после перезагрузки ГУ их надо выставить
заново (ADB после перезагрузки тоже надо включать заново — см. выше).

## Почему это работает

Проверка живёт не в приложении, а в прошивке: `/system/framework/services.jar`,
патченный `com.android.server.pm.PackageInstallerSession`. Поэтому удаление
`com.vecentek.decoreapp` (совет с XDA) ничего не даёт — это другой компонент.

Условие целиком:

```java
boolean isDebug = verityUtil.isDebug();
int model = SystemProperties.getInt("vecentek.model", 0);
if (isDebug && model == 1) {
    // проверка пропускается полностью
} else if (verityUtil.isWhiteListApp(mPackageName)) {
    // белый список
} else if (!verityUtil.verity(mPackageName, apkPath)) {
    throw new PackageManagerException(-2, "Vecentek failed to verify APK result");
}
```

`APKVerityUtil` лежит в `/system/framework/ext.jar`,
пакет `com.vecentek.storeverity`:

```java
public boolean isDebug() {
    String tags = Build.TAGS;
    return tags != null && tags.contains("test-keys") && checkForDangerousProps();
}
```

Две дыры:

1. **`ro.build.tags` на этой машине уже `test-keys`** — серийная прошивка
   подписана тестовыми ключами, первая половина условия выполнена с завода.

2. `checkForDangerousProps()` не читает проперть, а запускает `getprop`
   и ищет ПОДСТРОКУ:

   ```java
   map.put("ro.debuggable", "1");
   for (String line : propsReader())          // вывод `getprop`, разбитый по \n
       for (String key : map.keySet())
           if (line.contains(key) && line.contains("[" + map.get(key) + "]"))
               z = true;
   ```

   Настоящий `ro.debuggable` равен 0 и read-only. Но подходит ЛЮБАЯ строка,
   в которой есть и `ro.debuggable`, и `[1]`. Проперти с префиксом `debug.`
   shell выставлять разрешено, поэтому `debug.ro.debuggable=1` даёт строку
   `[debug.ro.debuggable]: [1]` — и проверка считает систему отладочной.

`vecentek.model` оказалась доступна shell на запись напрямую.

## Белый список

```java
static String[] whiteListPackages = {
    "com.changan.acscenter",
    "com.incall.apps.intelligenthmi",
    "com.incall.apps.softmanager"
};
```

Проверяется по имени пакета, без подписи. То есть APK с
`package="com.changan.acscenter"` ставится вообще без всяких пропертей —
запасной путь, если setprop где-то не сработает.

## Третий путь: подделка подписи

На случай, если первые два закроют. `verity()` ищет каталог с именем пакета
в одном из пяти мест:

```
/data/data/com.changan.appmarket/files/download/
/data/user/0/com.incall.apps.sdalauncher/app_apks/
/data/user/0/com.changan.auto.devicemanagement/files/download/
/fota/subMaster/
/storage/emulated/0/Download/apps/        <- доступен shell на запись
```

Внутри ждёт два файла: `signed` (base64 подписи) и `appchangan.crt`.
Сертификат должен быть выдан зашитым CA `CHANGAN Services CA` — подделать
нельзя. Но привязки сертификата к имени пакета НЕТ: подойдёт любой
настоящий `appchangan.crt`.

А сама проверка подписи сломана:

```java
byte[] dec = VerifyByEDC.decryptWithPublicKey(sign, cert.getPublicKey());
byte[] hash = getHash(hashHexBytes);
return HexUtil.toHexString(dec).lastIndexOf(HexUtil.toHexString(hash)) != -1;
```

Это «сырая» RSA без разбора PKCS#1-паддинга, и результат ищется ПОДСТРОКОЙ.
При открытой экспоненте e=3 это классическая подделка Блайхенбахера.
Не проверялось: настоящий `appchangan.crt` в руки не попал, все пять
каталогов shell'у читать запрещено.

## Что это значит для безопасности

Серийная прошивка подписана тестовыми ключами, а «проверка подписи
приложений» снимается двумя `setprop` из обычного adb shell без root.
Это дыра производителя, а не нашa находка; описано здесь как есть.

## Приложения из сплитов (app bundle)

Waze и прочее из Google Play раздаётся бандлом, одиночного APK нет.
APKMirror отдаёт `.apkm` — это обычный zip. Распаковать и поставить нужные
части одной командой, `adb` их стримит, `adb push` для этого не нужен:

```
unzip com.waze_*.apkm -d waze
adb install-multiple -r -g waze/base.apk \
  waze/split_config.arm64_v8a.apk waze/split_config.xxhdpi.apk \
  waze/split_config.en.apk waze/split_config.ru.apk
```

Экран ГУ — 2560x1600 при **160 dpi**, но в бандле Waze только xxhdpi и
xxxhdpi. Берём xxhdpi, Android масштабирует. Из 27 сплитов нужны пять;
остальные 22 — другие языки.

Вариант под Android 12L+ не подходит: на ГУ Android 11 (SDK 30). Нужен
вариант «Android 10+», он же arm64-v8a.

Проверено: Waze 5.29.0.0 установился и запускается (`com.waze/.FreeMapAppActivity`).

## Осторожно: перехват отнимает у машины интернет

`scripts/04-mitm.sh` подменяет набор правил pf целиком, и NAT, который
ставит Internet Sharing, при этом пропадает. Пока mitmproxy работает, у ГУ
нет интернета вообще — не пингуется даже 8.8.8.8. Приложениям, которым нужна
сеть, это ломает вход. После работы перехват надо гасить (Ctrl+C, сработает
trap), а раздачу интернета на Mac, возможно, выключить и включить заново.

Для установки APK перехват больше не нужен вовсе: Staff Login требовался
только ради инженерного меню, а обход Vecentek работает из голого adb.

## Обход слетает при перезагрузке: `scripts/07-restore.sh`

Оба свойства — не `persist.*`. Init их при старте не восстанавливает, а
`/data/local.prop` на user-билде не читается вовсе. Сделать обход
постоянным без root нельзя: `init.rc` не переписать.

Значит после каждого выключения машины цикл такой:

1. Включить ADB через инженерное меню (он тоже выключается).
2. `./scripts/07-restore.sh` — проставит свойства и перевыдаст права.

Скрипт заодно показывает uptime ГУ: если времени мало, а свойства пустые,
значит машину выключали.

### Права на установку перезагрузку переживают

AppOps хранятся в настройках системы, а не в свойствах, поэтому
`REQUEST_INSTALL_PACKAGES` и `MANAGE_EXTERNAL_STORAGE` после перезагрузки
остаются. Скрипт выдаёт их повторно только потому, что это идемпотентно и
спасает при переустановке приложения — тогда AppOps сбрасываются в дефолт.

## Установка APK прямо на ГУ, без Mac

Диалог «For your security, your phone is not allowed to install unknown
apps from this source» — это обычный Android, не Vecentek. Снимается:

```
adb shell appops set <пакет> REQUEST_INSTALL_PACKAGES allow
```

Проверка Vecentek живёт в `PackageInstallerSession` внутри system_server и
смотрит только на свойства, а не на то, кто вызвал установку. Поэтому при
активном обходе ставить APK может любое приложение, не только `adb`.

### Файловый менеджер

Своего на ГУ нет: в `pm list packages` по file/explorer только системные
`com.android.externalstorage` и `com.android.sharedstoragebackup`.

Поставлен **Material Files 1.7.5** с F-Droid (открытый исходник, прямая
ссылка без Cloudflare — в отличие от APKMirror, который отдаёт 403 на curl):

```
curl -sL -o mf.apk https://f-droid.org/repo/me.zhanghai.android.files_40.apk
adb install -r -g mf.apk
adb shell appops set me.zhanghai.android.files REQUEST_INSTALL_PACKAGES allow
adb shell appops set me.zhanghai.android.files MANAGE_EXTERNAL_STORAGE allow
```

`MANAGE_EXTERNAL_STORAGE` нужен, чтобы менеджер видел всю файловую систему,
а не песочницу: после выдачи в нём появляются и `Root` (8.32 GB), и
`Internal shared storage` (43.42 GB). Флешка подхватывается отдельным томом
сама, настраивать ничего не нужно — но учти, что один USB-порт занят
ADB-кабелем.

### DiPlay обновляется сам

У DiPlay включено «Check for updates in the background»: он раз в сутки
смотрит релизы на GitHub и кладёт APK в `Download/DiPlay/`. Качать с Mac не
нужно, ставится с диска ГУ:

```
adb shell pm install -r -g /storage/emulated/0/Download/DiPlay/DiPlay-0.2.22.apk
```

Так обновили 0.2.21 -> 0.2.22 (versionCode 40 -> 41).
