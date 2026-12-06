#!/usr/bin/env python3
"""
Поддельный сервер обновлений для Application Manager на ГУ Changan Q07.

Зачем. Все пути установки через `adb`/`pm` заблокированы хуком Vecentek:
он режет вызовы от пользователя shell (uid 2000), причём независимо от APK —
системный APK самого Changan тоже не ставится. А вот приложение инженерного
меню `com.incall.apps.intelligenthmi` работает под android.uid.system (uid 1000)
и его вкладка Application Manager берёт обновления с ПРОИЗВОЛЬНОГО сервера
по обычному HTTP — без TLS и без подписи (пункт Custom).

Протокол снят с декомпилированных классов `UpgradeNet` / `UpgradeNetApi`
(jadx, IntelligentHMI.apk), а не угадан:

    GET {serverUrl}/api/check/getSoftPackList?vinCode=..&packageName=..
        -> BaseResponse<List<ApplicationVersionStatus>>
           {"code":0,"msg":"","success":true,
            "data":[{"versionCode":"..","url":"..","packageStatus":"1"}]}
           packageStatus "1" = Effective Version, иначе Test version.

    GET {serverUrl}/api/check/getSoftPackInfo?vinCode=..&packageName=..&versionCode=..
        -> СЫРЫЕ БАЙТЫ APK (@Streaming), сохраняются в
           /fota/ota/Android@{packageName}@{versionCode}.apk

Поле `url` из списка в этом режиме (serverType=0) не используется: файл тянут
с getSoftPackInfo. Оно нужно только облачному режиму.

Дальше ГУ сама зовёт нативный upgradeApp(packageName, version, path, 0) из
libota_check_lib.so — уже под uid 1000, мимо нашей блокировки.

Запуск:   python3 scripts/06-appserver.py <путь-к-apk> [порт]
На ГУ:    Application Manager -> Custom -> http://192.168.2.1:8088 -> Confirm
          -> переключить радиокнопку приложения (иначе selectApplication
             не вызовется и запроса не будет) -> выбрать версию -> Upgrade now
"""

import datetime
import hashlib
import json
import os
import sys
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import urlparse, parse_qs

if len(sys.argv) < 2:
    sys.exit("укажите путь к APK: python3 06-appserver.py /path/to/app.apk [порт]")

APK_PATH = os.path.abspath(sys.argv[1])
PORT = int(sys.argv[2]) if len(sys.argv) > 2 else 8088
HOST_IP = os.environ.get("HOST_IP", "192.168.2.1")

if not os.path.isfile(APK_PATH):
    sys.exit(f"нет такого файла: {APK_PATH}")

APK_SIZE = os.path.getsize(APK_PATH)
with open(APK_PATH, "rb") as fh:
    APK_MD5 = hashlib.md5(fh.read()).hexdigest()

# Версия должна быть строкой: ГУ подставит её в имя файла
# /fota/ota/Android@{packageName}@{VERSION}.apk и сравнит versionCode пакета.
VERSION = "99.9.9"

LOGDIR = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "captures")
LOGFILE = os.path.join(
    LOGDIR, "appserver-" + datetime.datetime.now().strftime("%H%M%S") + ".log"
)


def log(text):
    print(text, flush=True)
    try:
        with open(LOGFILE, "a", encoding="utf-8") as fh:
            fh.write(text + "\n")
    except OSError:
        pass


def envelope(data):
    """BaseResponse: code 0 = успех, всё остальное уходит в msgTip на экране."""
    return {"code": 0, "msg": "", "success": True, "data": data}


class Handler(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def _dump(self, method, body):
        stamp = datetime.datetime.now().strftime("%H:%M:%S.%f")[:-3]
        lines = ["", "=" * 70, f"[{stamp}] {method} {self.path}",
                 f"от: {self.client_address[0]}", "-" * 70]
        for key, value in self.headers.items():
            lines.append(f"  {key}: {value}")
        if body:
            lines.append("-" * 70)
            try:
                lines.append("  тело: " + body.decode("utf-8"))
            except UnicodeDecodeError:
                lines.append(f"  тело: {len(body)} байт двоичных данных")
        lines.append("=" * 70)
        log("\n".join(lines))

    def _json(self, payload):
        data = json.dumps(envelope(payload), ensure_ascii=False).encode("utf-8")
        self.send_response(200)
        self.send_header("content-type", "application/json;charset=UTF-8")
        self.send_header("content-length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)
        log("  -> ответ: " + data.decode("utf-8")[:400])

    def _apk(self):
        self.send_response(200)
        self.send_header("content-type", "application/octet-stream")
        self.send_header("content-length", str(APK_SIZE))
        self.end_headers()
        with open(APK_PATH, "rb") as fh:
            while True:
                chunk = fh.read(65536)
                if not chunk:
                    break
                self.wfile.write(chunk)
        log(f"  -> ОТДАН APK, {APK_SIZE} байт. ГУ кладёт его в /fota/ota/.")

    def _route(self, method):
        length = int(self.headers.get("content-length") or 0)
        body = self.rfile.read(length) if length else b""
        self._dump(method, body)

        parsed = urlparse(self.path)
        query = parse_qs(parsed.query)
        package = (query.get("packageName") or [""])[0]

        if parsed.path.endswith("/api/check/getSoftPackList"):
            # packageStatus "1" -> колонка Effective Version.
            # url в режиме serverType=0 не используется, но пусть будет не null.
            self._json([{
                "versionCode": VERSION,
                "url": f"http://{HOST_IP}:{PORT}/payload.apk",
                "packageStatus": "1",
            }])
        elif parsed.path.endswith("/api/check/getSoftPackInfo"):
            log(f"  -> качают {package} версии "
                f"{(query.get('versionCode') or [''])[0]}")
            self._apk()
        elif parsed.path.endswith(".apk"):
            self._apk()
        else:
            # Неизвестный путь: отдаём пустой успех и смотрим в лог, что это было.
            self._json([])

    def do_GET(self):
        self._route("GET")

    def do_POST(self):
        self._route("POST")

    def do_PUT(self):
        self._route("PUT")

    def do_HEAD(self):
        self._route("HEAD")

    def log_message(self, fmt, *args):
        pass


def main():
    os.makedirs(LOGDIR, exist_ok=True)
    log(f">> APK:    {APK_PATH}")
    log(f">> размер: {APK_SIZE} байт, md5 {APK_MD5}")
    log(f">> версия, которую покажем ГУ: {VERSION}")
    log(f">> слушаю 0.0.0.0:{PORT}")
    log(f">> на ГУ в поле Custom:  http://{HOST_IP}:{PORT}")
    log(f">> лог: {LOGFILE}")
    log(">> остановить: Ctrl+C")
    ThreadingHTTPServer(("0.0.0.0", PORT), Handler).serve_forever()


if __name__ == "__main__":
    main()
