"""Миграция 0007: роли СУБД и права доступа.

SQL хранится в db/migrations/006_roles.sql. Роли кластерные и при откате
не удаляются — снимаются только права в текущей базе, чтобы не затронуть
другие базы того же кластера.
"""

from pathlib import Path

from django.db import migrations

SQL_DIR = Path(__file__).resolve().parents[3] / 'db' / 'migrations'
SQL_FILE = SQL_DIR / '006_roles.sql'

if not SQL_FILE.exists():
    raise RuntimeError(
        f'Не найден SQL-файл миграции: {SQL_FILE}. '
        'Проверьте, что каталог db/migrations присутствует в репозитории.'
    )

ROLES_SQL = SQL_FILE.read_text(encoding='utf-8')

REVOKE_SQL = """
DO $$
BEGIN
    IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'hotel_readonly') THEN
        REVOKE ALL ON ALL TABLES IN SCHEMA public FROM hotel_readonly;
        REVOKE ALL ON ALL SEQUENCES IN SCHEMA public FROM hotel_readonly;
        REVOKE ALL ON SCHEMA public FROM hotel_readonly;
    END IF;
    IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'hotel_staff') THEN
        REVOKE ALL ON ALL TABLES IN SCHEMA public FROM hotel_staff;
        REVOKE ALL ON ALL SEQUENCES IN SCHEMA public FROM hotel_staff;
        REVOKE ALL ON SCHEMA public FROM hotel_staff;
    END IF;
    IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'hotel_admin') THEN
        REVOKE ALL ON ALL TABLES IN SCHEMA public FROM hotel_admin;
        REVOKE ALL ON ALL SEQUENCES IN SCHEMA public FROM hotel_admin;
        REVOKE ALL ON SCHEMA public FROM hotel_admin;
    END IF;
END $$;
"""


class Migration(migrations.Migration):

    dependencies = [
        ('booking', '0006_indexes'),
    ]

    operations = [
        migrations.RunSQL(sql=ROLES_SQL, reverse_sql=REVOKE_SQL),
    ]
