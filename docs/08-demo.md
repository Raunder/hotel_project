# Сценарий демонстрации на защите

Общее время — около 10 минут. Каждый шаг показывает отдельное требование
и даёт наблюдаемый результат.

## 1. Запуск и состояние базы (1 мин)

```powershell
cd hotel_project
..\.venv\Scripts\python.exe manage.py migrate
..\.venv\Scripts\python.exe manage.py runserver
```

Показать: `Applying booking.0007_roles... OK` — миграции применяются
по порядку, включая объекты БД из `db/migrations`.

## 2. Тесты (1 мин)

```powershell
..\.venv\Scripts\python.exe manage.py test booking
```

Ожидаемо: `Ran 26 tests ... OK`. Обратить внимание, что тесты идут
на реальном PostgreSQL, а не на SQLite.

## 3. Двойное бронирование: отказ на уровне СУБД (2 мин)

Обойти приложение и вставить пересекающуюся бронь прямым SQL:

```sql
-- период заведомо пересекается с существующей бронью номера D05
insert into bookings (id, client_id, check_in, check_out, total_amount, status, created_at)
select gen_random_uuid(), client_id, '2026-03-01 14:00+03', '2026-03-03 12:00+03', 1000, 'confirmed', now()
  from bookings limit 1;

insert into booking_rooms (id, booking_id, room_id, price_at_booking)
select gen_random_uuid(), id, (select id from rooms where room_number = 'D05'), 1000
  from bookings order by created_at desc limit 1;
```

Ожидаемо: `ERROR: room ... is already booked for the requested period`
с кодом `23P01`. Это и есть второй уровень защиты: ORM обойдён.

## 4. Запросы и отчёты (1 мин)

```powershell
psql -U postgres -d hotel_db -f db/queries/02_analytics.sql
```

Показать загрузку по месяцам, выручку, ADR и RevPAR. Упомянуть, что
представления и функции лежат в базе, а не в коде приложения.

## 5. Производительность (1 мин)

```powershell
psql -U postgres -d hotel_db -f db/queries/03_explain.sql
```

Показать разницу планов: `Seq Scan` против `Index Scan` по
`idx_bookings_active_created`, ускорение ≈ 60× на списке активных броней.

## 6. Конкурентный доступ (2 мин)

```powershell
.\.venv\Scripts\python.exe tools\concurrency_demo.py
```

Ожидаемо: в каждом из двух сценариев одна транзакция успешна, вторая
получает `23P01`; время ожидания второй ≈ 1,5 с — ровно столько первая
держала рекомендательную блокировку. Это ответ на вопрос «почему триггера
недостаточно».

## 7. Права доступа (1 мин)

```powershell
psql -U hotel_readonly -d hotel_db -c "select count(*) from audit_log"
psql -U hotel_readonly -d hotel_db -c "select count(*) from bookings"
```

Ожидаемо: первая команда — `permission denied`, вторая — успешно.
Показать матрицу прав в `docs/05-security.md`.

## 8. Резервное копирование (1 мин)

```powershell
.\db\backup\backup.ps1
.\db\backup\restore.ps1 -DumpFile <путь к дампу>
.\db\backup\verify.ps1
```

Ожидаемо: `СВЕРКА ПРОЙДЕНА: состав и суммы совпадают`.

## Возможные вопросы и короткие ответы

| Вопрос | Ответ |
|---|---|
| Почему не `EXCLUDE`-ограничение? | Интервал в `bookings`, связь с номером в `booking_rooms` — ограничение межтабличное, `EXCLUDE` так не умеет (документация PostgreSQL, 5.5.1) |
| Зачем advisory-блокировка? | Триггер при `READ COMMITTED` не видит незафиксированные строки: без блокировки две транзакции прошли бы проверку |
| Почему журнал без внешних ключей? | Запись должна переживать удаление объекта |
| Почему каскад делает ORM? | Django не создаёт `ON DELETE CASCADE` в DDL; при SQL-удалении дочерние строки удаляются явно (см. `db/README.md`) |
