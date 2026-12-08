"""Миграция 0009: функции расчёта стоимости и обновлённое представление.

SQL хранится в db/migrations/007_pricing.sql. Откат не выполняется
(reverse_sql = noop): переопределение функций и представления с изменением
набора столбцов нельзя откатить простым DROP, а данные предметной области
от этого не страдают — откат схемы выполняет откат Django-миграции 0008.
"""

from pathlib import Path

from django.db import migrations

SQL_DIR = Path(__file__).resolve().parents[3] / 'db' / 'migrations'
SQL_FILE = SQL_DIR / '007_pricing.sql'

if not SQL_FILE.exists():
    raise RuntimeError(
        f'Не найден SQL-файл миграции: {SQL_FILE}. '
        'Проверьте, что каталог db/migrations присутствует в репозитории.'
    )

PRICING_SQL = SQL_FILE.read_text(encoding='utf-8')


class Migration(migrations.Migration):

    dependencies = [
        ('booking', '0008_booking_discount'),
    ]

    operations = [
        migrations.RunSQL(
            sql=PRICING_SQL,
            reverse_sql=migrations.RunSQL.noop,
        ),
    ]
