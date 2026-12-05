#!/usr/bin/env python3
"""
Логирующий HTTP-сервер для разбора протокола Application Manager на ГУ Changan Q07.

Вкладка Application Manager в инженерном меню умеет брать обновления с
произвольного сервера (пункт Custom). Мы подставляем свой адрес и смотрим,
какой именно запрос ГУ шлёт: путь, заголовки, тело. Дальше по этому протоколу
можно отдать свой APK.

Запуск:   python3 scripts/05-fakeserver.py [порт]
Адрес для поля Custom на ГУ:   http://192.168.2.1:8088

Ответы отдаём намеренно пустые и валидные — цель этого шага только разведка
протокола, не установка. Все запросы пишутся и на экран, и в captures/.
"""

import datetime
import json
import os
import sys
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

PORT = int(sys.argv[1]) if len(sys.argv) > 1 else 8088
LOGDIR = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "captures")
LOGFILE = os.path.join(
    LOGDIR, "appmgr-" + datetime.datetime.now().strftime("%H%M%S") + ".log"
)


def log(text):
    print(text, flush=True)
    try:
        with open(LOGFILE, "a", encoding="utf-8") as fh:
            fh.write(text + "\n")
    except OSError:
        pass  # разведка важнее, чем запись лога


class Handler(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def _dump(self, method):
        stamp = datetime.datetime.now().strftime("%H:%M:%S.%f")[:-3]
        length = int(self.headers.get("content-length") or 0)
        body = self.rfile.read(length) if length else b""

        lines = [
            "",
            "=" * 70,
            f"[{stamp}] {method} {self.path}",
            f"от: {self.client_address[0]}",
            "-" * 70,
        ]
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

    def _reply(self):
        # Пустой, но синтаксически корректный ответ: нам важно, что ГУ
        # спросит дальше, а не то, что она получит сейчас.
        payload = json.dumps(
            {"code": 0, "msg": "", "success": True, "data": {}}
        ).encode("utf-8")
        self.send_response(200)
        self.send_header("content-type", "application/json;charset=UTF-8")
        self.send_header("content-length", str(len(payload)))
        self.end_headers()
        self.wfile.write(payload)

    def do_GET(self):
        self._dump("GET")
        self._reply()

    def do_POST(self):
        self._dump("POST")
        self._reply()

    def do_PUT(self):
        self._dump("PUT")
        self._reply()

    def do_HEAD(self):
        self._dump("HEAD")
        self._reply()

    def log_message(self, fmt, *args):
        pass  # свой формат вывода, стандартный только мешает


def main():
    os.makedirs(LOGDIR, exist_ok=True)
    log(f">> Слушаю 0.0.0.0:{PORT}")
    log(f">> В поле Custom на ГУ впишите:  http://192.168.2.1:{PORT}")
    log(f">> Лог пишется в: {LOGFILE}")
    log(">> Остановить: Ctrl+C")
    ThreadingHTTPServer(("0.0.0.0", PORT), Handler).serve_forever()


if __name__ == "__main__":
    main()
