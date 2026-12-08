"""Генерация словаря данных из живой схемы PostgreSQL.

Результат: docs/04-data-dictionary.md
Запуск: .\\.venv\\Scripts\\python.exe tools/gen_data_dictionary.py
"""

import os
import sys
from pathlib import Path

import django

sys.path.insert(0, os.getcwd())
os.environ.setdefault('DJANGO_SETTINGS_MODULE', 'hotel_project.settings')
django.setup()

from django.db import connection  # noqa: E402

ROOT = Path(__file__).resolve().parent.parent
OUT = ROOT / 'docs' / '04-data-dictionary.md'

TABLES_SQL = """
select table_name
  from information_schema.tables
 where table_schema = 'public' and table_type = 'BASE TABLE'
 order by table_name
"""

COLUMNS_SQL = """
select c.table_name,
       c.column_name,
       c.data_type,
       c.udt_name,
       c.is_nullable,
       c.character_maximum_length,
       c.numeric_precision,
       c.numeric_scale,
       c.column_default
  from information_schema.columns c
 where c.table_schema = 'public'
 order by c.table_name, c.ordinal_position
"""

KEYS_SQL = """
select con.conrelid::regclass::text as table_name,
       a.attname                     as column_name,
       con.contype                   as kind,
       case when con.contype = 'f'
            then con.confrelid::regclass::text
       end                           as ref_table
  from pg_constraint con
  join lateral unnest(con.conkey) k(attnum) on true
  join pg_attribute a on a.attrelid = con.conrelid and a.attnum = k.attnum
 where con.connamespace = 'public'::regnamespace
   and con.contype in ('p', 'f')
"""


def type_name(row):
    data_type, udt, length, precision, scale = row
    if data_type == 'character varying' and length:
        return f'varchar({length})'
    if data_type == 'numeric' and precision:
        return f'numeric({precision},{scale})'
    return {
        'character varying': 'varchar',
        'timestamp with time zone': 'timestamptz',
        'timestamp without time zone': 'timestamp',
        'double precision': 'float8',
        'integer': 'int',
        'bigint': 'bigint',
        'smallint': 'smallint',
        'boolean': 'boolean',
        'uuid': 'uuid',
        'jsonb': 'jsonb',
        'date': 'date',
        'text': 'text',
    }.get(data_type, udt)


def main():
    with connection.cursor() as cur:
        cur.execute(TABLES_SQL)
        tables = [row[0] for row in cur.fetchall()]

        cur.execute(COLUMNS_SQL)
        columns = cur.fetchall()

        cur.execute(KEYS_SQL)
        keys = {(table, column): (kind, ref)
                for table, column, kind, ref in cur.fetchall()}

    by_table = {}
    for row in columns:
        by_table.setdefault(row[0], []).append(row)

    lines = [
        '# Словарь данных',
        '',
        'Документ сгенерирован из живой схемы PostgreSQL скриптом',
        '`tools/gen_data_dictionary.py` (данные `information_schema` и `pg_constraint`),',
        'поэтому он всегда соответствует фактической базе.',
        '',
        f'Таблиц: **{len(tables)}**, всего столбцов: **{sum(len(v) for v in by_table.values())}**.',
        '',
    ]

    for table in tables:
        rows = by_table.get(table, [])
        lines.append(f'## `{table}`')
        lines.append('')
        lines.append('| Столбец | Тип | NULL | По умолчанию | Ключ |')
        lines.append('|---|---|---|---|---|')

        for row in rows:
            _, column, *_ = row
            kind, ref = keys.get((table, column), (None, None))
            key = ''
            if kind == 'p':
                key = 'PK'
            elif kind == 'f':
                key = f'FK → {ref}'
            default = row[8]
            if default is not None:
                default = str(default).replace('|', '\\|')
                if len(default) > 40:
                    default = default[:37] + '...'
            else:
                default = '—'
            lines.append(
                f'| `{column}` | {type_name(row[2:4] + row[5:8])} | '
                f'{"да" if row[4] == "YES" else "нет"} | {default} | {key} |'
            )
        lines.append('')

    OUT.write_text('\n'.join(lines) + '\n', encoding='utf-8')
    print(f'written: {OUT} ({len(tables)} tables)')


if __name__ == '__main__':
    main()
