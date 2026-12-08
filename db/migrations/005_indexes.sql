-- 005: индексы под конкретные запросы.
--
-- Каждый индекс обоснован запросом из db/queries; сценарии сравнения планов
-- приведены в docs/06-performance.md.
--
-- Откат: см. обратный SQL в django-миграции 0006.

-- 1. Проверка доступности номера на период (оператор && по диапазону).
--    GiST-индекс по выражению совпадает с выражением в запросе и триггере.
create index if not exists idx_bookings_period
    on bookings using gist (tstzrange(check_in, check_out, '[)'));

-- 2. Список активных броней с сортировкой по дате создания:
--    частичный индекс дешевле полного, потому что отменённые и завершённые
--    брони в этот список не попадают.
create index if not exists idx_bookings_active_created
    on bookings (created_at desc)
    where status in ('pending', 'confirmed');

-- 3. История броней клиента (личный кабинет, проверка прав).
create index if not exists idx_bookings_client_created
    on bookings (client_id, created_at desc);

-- 4. Пересечение по обычным сравнениям дат (альтернатива диапазонному
--    индексу для запросов вида check_in < :to and check_out > :from).
create index if not exists idx_bookings_checkin_checkout
    on bookings (check_in, check_out);
