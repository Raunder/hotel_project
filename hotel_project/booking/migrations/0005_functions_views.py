"""Миграция 0005: функции, процедуры и представления предметной области.

SQL хранится в канонических файлах db/migrations/003_functions.sql и
004_views.sql; миграция выполняет их, чтобы тестовая база и установка с нуля
получали те же объекты, что и эксплуатационная база.
"""

from pathlib import Path

from django.db import migrations

SQL_DIR = Path(__file__).resolve().parents[3] / 'db' / 'migrations'
FUNCTIONS_FILE = SQL_DIR / '003_functions.sql'
VIEWS_FILE = SQL_DIR / '004_views.sql'

for _file in (FUNCTIONS_FILE, VIEWS_FILE):
    if not _file.exists():
        raise RuntimeError(
            f'Не найден SQL-файл миграции: {_file}. '
            'Проверьте, что каталог db/migrations присутствует в репозитории.'
        )

FUNCTIONS_SQL = FUNCTIONS_FILE.read_text(encoding='utf-8')
VIEWS_SQL = VIEWS_FILE.read_text(encoding='utf-8')

DROP_SQL = """
DROP VIEW IF EXISTS v_booking_conflicts;
DROP VIEW IF EXISTS v_audit_journal;
DROP VIEW IF EXISTS v_service_usage;
DROP VIEW IF EXISTS v_staff_workload;
DROP VIEW IF EXISTS v_client_loyalty;
DROP VIEW IF EXISTS v_revenue_monthly;
DROP VIEW IF EXISTS v_occupancy_daily;
DROP VIEW IF EXISTS v_booking_details;
DROP VIEW IF EXISTS v_room_availability;
DROP PROCEDURE IF EXISTS sp_cancel_booking(uuid);
DROP PROCEDURE IF EXISTS sp_confirm_booking(uuid);
DROP FUNCTION IF EXISTS fn_room_type_tree(uuid);
DROP FUNCTION IF EXISTS fn_occupancy(date, date);
DROP FUNCTION IF EXISTS fn_booking_total(uuid);
DROP FUNCTION IF EXISTS fn_room_available(uuid, tstzrange);
"""


class Migration(migrations.Migration):

    dependencies = [
        ('booking', '0004_amenity_auditlog_roomamenity'),
    ]

    operations = [
        migrations.RunSQL(sql=FUNCTIONS_SQL, reverse_sql=migrations.RunSQL.noop),
        migrations.RunSQL(sql=VIEWS_SQL, reverse_sql=DROP_SQL),
    ]
