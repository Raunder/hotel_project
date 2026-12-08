# ПО для поддержки процессов бронирования в индустрии гостеприимства

Курсовой проект: клиент-серверное приложение для управления бронированиями
номерного фонда с многоуровневой защитой от овербукинга. Окончательная гарантия
целостности обеспечивается средствами PostgreSQL, а не прикладным кодом.

**Ключевая особенность.** Пересечение интервалов проживания — межтабличное
правило (интервал в `bookings`, связь «бронь — номер» в `booking_rooms`), поэтому
декларативное ограничение `EXCLUDE` неприменимо. Правило реализовано триггерной
функцией `prevent_overbooking`, которая к тому же берёт рекомендательную
блокировку по номеру и тем самым устраняет состояние гонки при `READ COMMITTED`.
Подробное обоснование — в анализе работы ([analysis.docx](analysis.docx)).

## Стек

| Слой | Технологии |
|---|---|
| СУБД | PostgreSQL 18.6 |
| Бэкенд | Python 3.14, Django 6.1, Django REST Framework 3.18, SimpleJWT |
| Фронтенд | Vue 3.5, Vite 8, Pinia, vue-router, axios |
| Тесты | Django TestCase (интеграционные, на реальной СУБД) |

## Структура репозитория

```
hotel_project/            Django-проект и клиентское приложение
  booking/                приложение: модели, API, тесты, миграции
    migrations/           миграции схемы (Django) + объекты БД
  hotel_project/          настройки проекта
  hotel-frontend/         SPA на Vue 3
db/                       SQL-слой: миграции объектов БД, запросы, данные
  migrations/             функции, триггеры, представления, роли
  queries/                аналитические и OLTP-запросы
  dml/                    справочники и генератор тестовых данных
  security/               роли, права, гранты
  backup/                 резервное копирование и восстановление
docs/                     документация проекта
scripts/                  служебные скрипты (применение миграций)
tools/                    сборка пояснительной записки (.docx)
analysis.docx             анализ работы по курсовой
requirements.txt          зависимости бэкенда
```

## Быстрый старт

### 1. База данных

```powershell
createdb -U postgres hotel_db
```

Параметры подключения заданы в `hotel_project/hotel_project/settings.py`
(`NAME=hotel_db`, `USER=postgres`, `HOST=localhost`, `PORT=5432`).

### 2. Бэкенд

```powershell
py -3.14 -m venv .venv
.\.venv\Scripts\python.exe -m pip install -r requirements.txt

cd hotel_project
..\.venv\Scripts\python.exe manage.py migrate
..\.venv\Scripts\python.exe manage.py createsuperuser
..\.venv\Scripts\python.exe manage.py runserver
```

API доступно по адресу `http://127.0.0.1:8000/api/`, админка — `/admin/`.
Токен выдаётся по `POST /api/token/`.

### 3. Фронтенд

```powershell
cd hotel_project\hotel-frontend
npm install
npm run dev
```

Приложение откроется на `http://localhost:5173`. Адрес API — переменная
`VITE_API_BASE_URL` (по умолчанию `http://127.0.0.1:8000/api`).

### 4. Запуск через Docker Compose (опционально)

```powershell
Copy-Item .env.example .env     # при необходимости измените пароль и ключ
docker compose up --build
```

Поднимаются три сервиса: `db` (PostgreSQL 18 с томом), `backend`
(Django, применяет миграции при старте) и `frontend` (Vite dev server).
API — `http://localhost:8000`, приложение — `http://localhost:5173`.

Настройки читаются из окружения (`DB_*`, `DJANGO_*`, `CORS_ALLOWED_ORIGINS`),
поэтому без `.env` проект работает с локальными значениями по умолчанию.

## Тесты

```powershell
cd hotel_project
..\.venv\Scripts\python.exe manage.py test booking
```

21 интеграционный тест: защита от овербукинга на уровне СУБД, предварительная
проверка доступности, разграничение прав доступа, создание брони, часовые пояса.
Подробнее — [docs/09-tests.md](docs/09-tests.md).

## Сборка пояснительной записки

```powershell
py -3.14 -m venv .docx-tools
.\.docx-tools\Scripts\python.exe -m pip install python-docx pypdf
.\.docx-tools\Scripts\python.exe .\tools\build_docx.py .\tools\toc.json
```

Оглавление содержит реальные номера страниц, поэтому сборка двухпроходная:
текст правится в `tools/content.py`, номер страницы подставляется из `tools/toc.json`.

## Документация

| Документ | Содержание |
|---|---|
| [docs/02-er.md](docs/02-er.md) | ER-диаграмма (Mermaid) |
| [docs/09-tests.md](docs/09-tests.md) | Состав и результаты тестов |
| [db/README.md](db/README.md) | Соглашение о гибридных миграциях |

План развития и статус соответствия требованиям — [docs/README.md](docs/README.md).

## Лицензия

MIT, см. [LICENSE](LICENSE).
