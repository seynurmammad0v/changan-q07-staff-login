"""
Подмена ответа авторизации Staff Login.

ГУ не проверяет TLS-сертификат, значит мы контролируем ответ сервера.
Пароль зашифрован публичным ключом сервера и нам недоступен — но он и не нужен:
подменяем не запрос, а ОТВЕТ на /login/in.

Вариант ответа выбирается переменной окружения VARIANT (1..3), по умолчанию 1.
Начинаем с минимального и смотрим, что ГУ запросит следующим — именно это
и покажет, чего клиент ждёт при успешном входе.
"""
import json
import os
import logging

from mitmproxy import http

LOGIN_IN = "/sda-perm-mgt/api/v1/login/in"
PERM_PREFIX = "/sda-perm-mgt/"
VARIANT = os.environ.get("VARIANT", "1")


def _forged_body() -> dict:
    base = {"code": 0, "msg": "", "success": True}

    if VARIANT == "1":
        # Минимум: только флаги успеха, data пустая.
        base["data"] = {}
    elif VARIANT == "2":
        # Правдоподобная сессия с ролью.
        base["data"] = {
            "token": "sda-staff-token-0000",
            "userId": "1",
            "username": "staff",
            "roles": ["ROLE_STAFF", "ROLE_ENGINEER"],
            "permissions": ["*"],
            "expireTime": 86400000,
        }
    else:
        # Широкий набор полей — на случай, если клиент читает что-то конкретное.
        base["data"] = {
            "token": "sda-staff-token-0000",
            "accessToken": "sda-staff-token-0000",
            "refreshToken": "sda-staff-refresh-0000",
            "userId": "1",
            "userName": "staff",
            "username": "staff",
            "nickName": "staff",
            "roleList": ["ROLE_STAFF", "ROLE_ENGINEER", "ROLE_ADMIN"],
            "roles": ["ROLE_STAFF", "ROLE_ENGINEER", "ROLE_ADMIN"],
            "permissionList": ["*"],
            "permissions": ["*"],
            "authorities": ["*"],
            "level": 99,
            "expireTime": 86400000,
        }
    return base


def request(flow: http.HTTPFlow) -> None:
    # Всё, что ГУ шлёт в sda-perm-mgt, пишем целиком — в том числе шаги ПОСЛЕ логина.
    if PERM_PREFIX in flow.request.path:
        logging.info("=== ЗАПРОС %s", flow.request.path)
        body = flow.request.get_text(strict=False) or ""
        if body:
            logging.info("    тело: %s", body[:600])


def response(flow: http.HTTPFlow) -> None:
    if PERM_PREFIX not in flow.request.path:
        return

    original = flow.response.get_text(strict=False) or ""

    if LOGIN_IN in flow.request.path:
        forged = _forged_body()
        logging.info("### ПОДМЕНА ОТВЕТА на /login/in (вариант %s)", VARIANT)
        logging.info("    было : %s", original[:400])
        logging.info("    стало: %s", json.dumps(forged, ensure_ascii=False))

        flow.response.status_code = 200
        flow.response.headers["content-type"] = "application/json;charset=UTF-8"
        flow.response.text = json.dumps(forged, ensure_ascii=False)
    else:
        logging.info("--- ОТВЕТ %s -> %s", flow.request.path, original[:400])
