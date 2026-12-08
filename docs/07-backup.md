# Резервное копирование и восстановление

## Стратегия

- Формат: `pg_dump -Fc` (custom) — сжатый дамп, восстанавливается
  через `pg_restore` выборочно и параллельно.
- Частота: ежедневно по расписанию; перед миграциями — внепланово.
- Хранение: каталог `db/backup/dumps` (в репозиторий не попадает),
  рекомендуется правило 3-2-1: три копии, два носителя, одна вне площадки.
- Проверка: восстановление в отдельную базу и сверка контрольных сумм.
  Непроверенная резервная копия резервной копией не считается.

Точка восстановления (RPO) при ежедневном дампе — до 24 часов.
Для сокращения RPO нужна непрерывная архивация WAL, которая в рамках
курсовой работы не настраивалась и вынесена в направления развития.

## Скрипты

| Скрипт | Назначение |
|---|---|
| `db/backup/backup.ps1` | создаёт дамп с отметкой времени в имени файла |
| `db/backup/restore.ps1` | восстанавливает дамп в отдельную базу (по умолчанию `hotel_restore_test`) |
| `db/backup/verify.ps1` | сверяет количество строк и контрольные суммы с источником |

Восстановление в произвольную базу требует явного флага `-Force` — защита
от случайной перезаписи рабочей базы. Целевая база пересоздаётся, поэтому
результат не зависит от предыдущих прогонов.

## Выполненная проверка

```
PS> .\db\backup\backup.ps1
pg_dump:  E:\Programms\PostgreSQL\18\bin\pg_dump.exe
database: hotel_db @ localhost:5432 (user: postgres)
backup:   .\db\backup\dumps\hotel_db-20261208-173848.dump
готово: 1 823 001 байт

PS> .\db\backup\restore.ps1 -DumpFile .\db\backup\dumps\hotel_db-20261208-173848.dump
target db:  hotel_restore_test @ localhost:5432
восстановление завершено

PS> .\db\backup\verify.ps1 -SourceDb hotel_db -TargetDb hotel_restore_test
таблица              hotel_db                       hotel_restore_test
  audit_log            audit_log|10562                audit_log|10562
  booking_rooms        booking_rooms|10263|61697133.00 booking_rooms|10263|61697133.00
  booking_services     booking_services|3079|6157     booking_services|3079|6157
  bookings             bookings|10263|184818333.00    bookings|10263|184818333.00
  clients              clients|201                    clients|201
  rooms                rooms|63                       rooms|63

СВЕРКА ПРОЙДЕНА: состав и суммы совпадают.
```

После проверки временная база удалена; сам дамп остаётся в каталоге
`db/backup/dumps`.

## Восстановление на месте

Для восстановления поверх рабочей базы (аварийный сценарий):

```powershell
# 1. остановить приложение, чтобы не было новых записей
# 2. пересоздать базу
dropdb -w -U postgres hotel_db
createdb -w -U postgres hotel_db
# 3. восстановить дамп
pg_restore -w -U postgres -d hotel_db --no-owner --no-privileges .\db\backup\dumps\<файл>.dump
# 4. заново выдать права ролям, так как они не входят в дамп
psql -w -U postgres -d hotel_db -f .\db\migrations\006_roles.sql
```

Флаг `--no-owner --no-privileges` исключает ошибки владения при переносе
дампа между кластерами, но требует повторной выдачи прав — это осознанный
компромисс, зафиксированный в шаге 4.
