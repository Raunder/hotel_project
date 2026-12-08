"""Миграция 0010: конечный автомат статусов брони.

SQL хранится в db/migrations/008_status.sql. Обратный SQL удаляет процедуру
и функцию; старые sp_confirm_booking/sp_cancel_booking заменены одной
процедурой, чтобы правило существовало в единственном месте.
"""

from pathlib import Path

from django.db import migrations

SQL_DIR = Path(__file__).resolve().parents[3] / 'db' / 'migrations'
SQL_FILE = SQL_DIR / '008_status.sql'

if not SQL_FILE.exists():
    raise RuntimeError(
        f'Не найден SQL-файл миграции: {SQL_FILE}. '
        'Проверьте, что каталог db/migrations присутствует в репозитории.'
    )

STATUS_SQL = SQL_FILE.read_text(encoding='utf-8')

DROP_SQL = """
DROP PROCEDURE IF EXISTS sp_change_booking_status(uuid, varchar, boolean);
DROP FUNCTION IF EXISTS fn_transition_allowed(varchar, varchar, boolean);
"""


class Migration(migrations.Migration):

    dependencies = [
        ('booking', '0009_pricing'),
    ]

    operations = [
        migrations.RunSQL(sql=STATUS_SQL, reverse_sql=DROP_SQL),
    ]
