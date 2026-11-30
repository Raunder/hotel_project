"""Миграция 0004: удобства номеров и журнал аудита.

Триггер журнала аудита вынесен в канонический файл db/migrations/002_audit.sql
и применяется этой миграцией, чтобы тестовая база получала те же объекты,
что и эксплуатационная.
"""

import uuid
from pathlib import Path

import django.db.models.deletion
from django.db import migrations, models

SQL_DIR = Path(__file__).resolve().parents[3] / 'db' / 'migrations'
SQL_FILE = SQL_DIR / '002_audit.sql'

if not SQL_FILE.exists():
    raise RuntimeError(
        f'Не найден SQL-файл миграции: {SQL_FILE}. '
        'Проверьте, что каталог db/migrations присутствует в репозитории.'
    )

AUDIT_SQL = SQL_FILE.read_text(encoding='utf-8')

DROP_AUDIT_SQL = """
DROP TRIGGER IF EXISTS audit_bookings ON bookings;
DROP TRIGGER IF EXISTS audit_rooms ON rooms;
DROP FUNCTION IF EXISTS audit_row();
"""


class Migration(migrations.Migration):

    dependencies = [
        ('booking', '0003_prevent_overbooking'),
    ]

    operations = [
        migrations.CreateModel(
            name='Amenity',
            fields=[
                ('id', models.UUIDField(default=uuid.uuid4, editable=False, primary_key=True, serialize=False)),
                ('name', models.CharField(max_length=100, unique=True, verbose_name='Название')),
                ('category', models.CharField(blank=True, max_length=50, verbose_name='Категория')),
                ('is_active', models.BooleanField(default=True, verbose_name='Активно')),
            ],
            options={
                'verbose_name': 'Удобство',
                'verbose_name_plural': 'Удобства',
                'db_table': 'amenities',
                'ordering': ['name'],
            },
        ),
        migrations.CreateModel(
            name='AuditLog',
            fields=[
                ('id', models.BigAutoField(primary_key=True, serialize=False)),
                ('table_name', models.CharField(max_length=63, verbose_name='Таблица')),
                ('record_id', models.CharField(max_length=64, verbose_name='Идентификатор записи')),
                ('operation', models.CharField(choices=[('INSERT', 'Создание'), ('UPDATE', 'Изменение'), ('DELETE', 'Удаление')], max_length=10, verbose_name='Операция')),
                ('old_data', models.JSONField(blank=True, null=True, verbose_name='Было')),
                ('new_data', models.JSONField(blank=True, null=True, verbose_name='Стало')),
                ('changed_by', models.CharField(max_length=100, verbose_name='Кто изменил')),
                ('transaction_id', models.BigIntegerField(blank=True, null=True, verbose_name='Номер транзакции')),
                ('changed_at', models.DateTimeField(auto_now_add=True, verbose_name='Когда')),
            ],
            options={
                'verbose_name': 'Запись журнала аудита',
                'verbose_name_plural': 'Журнал аудита',
                'db_table': 'audit_log',
                'ordering': ['-changed_at'],
                'indexes': [models.Index(fields=['table_name', 'record_id'], name='audit_log_record_idx'), models.Index(fields=['changed_at'], name='audit_log_changed_idx')],
            },
        ),
        migrations.CreateModel(
            name='RoomAmenity',
            fields=[
                ('id', models.UUIDField(default=uuid.uuid4, editable=False, primary_key=True, serialize=False)),
                ('amenity', models.ForeignKey(on_delete=django.db.models.deletion.CASCADE, related_name='rooms', to='booking.amenity', verbose_name='Удобство')),
                ('room', models.ForeignKey(on_delete=django.db.models.deletion.CASCADE, related_name='amenities', to='booking.room', verbose_name='Номер')),
            ],
            options={
                'verbose_name': 'Удобство номера',
                'verbose_name_plural': 'Удобства номеров',
                'db_table': 'room_amenities',
                'unique_together': {('room', 'amenity')},
            },
        ),
        migrations.RunSQL(
            sql=AUDIT_SQL,
            reverse_sql=DROP_AUDIT_SQL,
        ),
    ]
