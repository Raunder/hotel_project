"""Миграция 0006: индексы под запросы приложения и отчётности.

SQL хранится в db/migrations/005_indexes.sql.
"""

from pathlib import Path

from django.db import migrations

SQL_DIR = Path(__file__).resolve().parents[3] / 'db' / 'migrations'
SQL_FILE = SQL_DIR / '005_indexes.sql'

if not SQL_FILE.exists():
    raise RuntimeError(
        f'Не найден SQL-файл миграции: {SQL_FILE}. '
        'Проверьте, что каталог db/migrations присутствует в репозитории.'
    )

INDEXES_SQL = SQL_FILE.read_text(encoding='utf-8')

DROP_SQL = """
DROP INDEX IF EXISTS idx_bookings_checkin_checkout;
DROP INDEX IF EXISTS idx_bookings_client_created;
DROP INDEX IF EXISTS idx_bookings_active_created;
DROP INDEX IF EXISTS idx_bookings_period;
"""


class Migration(migrations.Migration):

    dependencies = [
        ('booking', '0005_functions_views'),
    ]

    operations = [
        migrations.RunSQL(sql=INDEXES_SQL, reverse_sql=DROP_SQL),
    ]
