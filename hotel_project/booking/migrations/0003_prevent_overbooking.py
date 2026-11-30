"""Миграция 0003: объекты БД для защиты от овербукинга.

SQL вынесен в канонический файл db/migrations/001_overbooking.sql: его же
применяет scripts/apply_sql_migrations.ps1 при развёртывании базы без Django.
Миграция лишь выполняет этот файл, поэтому тестовая база и установка с нуля
получают те же объекты, что и эксплуатационная база, — дублирования SQL нет.
"""

from pathlib import Path

from django.db import migrations

SQL_DIR = Path(__file__).resolve().parents[3] / 'db' / 'migrations'
SQL_FILE = SQL_DIR / '001_overbooking.sql'

if not SQL_FILE.exists():
    raise RuntimeError(
        f'Не найден SQL-файл миграции: {SQL_FILE}. '
        'Проверьте, что каталог db/migrations присутствует в репозитории.'
    )

PREVENT_OVERBOOKING_SQL = SQL_FILE.read_text(encoding='utf-8')

DROP_PREVENT_OVERBOOKING_SQL = """
DROP TRIGGER IF EXISTS prevent_overbooking_booking ON bookings;
DROP TRIGGER IF EXISTS prevent_overbooking_room ON booking_rooms;
DROP FUNCTION IF EXISTS prevent_overbooking_dates();
DROP FUNCTION IF EXISTS prevent_overbooking();
"""


class Migration(migrations.Migration):

    dependencies = [
        ('booking', '0002_alter_booking_options_booking_staff_and_more'),
    ]

    operations = [
        migrations.RunSQL(
            sql=PREVENT_OVERBOOKING_SQL,
            reverse_sql=DROP_PREVENT_OVERBOOKING_SQL,
        ),
    ]
