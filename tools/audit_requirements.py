"""Аудит текущей БД под требования курсовой."""

import json
import os
import sys

import django

sys.path.insert(0, os.getcwd())
os.environ.setdefault('DJANGO_SETTINGS_MODULE', 'hotel_project.settings')
django.setup()

from django.apps import apps  # noqa: E402
from django.db import connection  # noqa: E402

models = [m for m in apps.get_models() if m._meta.app_label == 'booking']
print(f'entities (models): {len(models)}')
for m in models:
    print('  ', m.__name__, m._meta.db_table)

with connection.cursor() as cur:
    cur.execute("""
        select contype, count(*) from pg_constraint
        where connamespace = 'public'::regnamespace
        group by contype order by contype
    """)
    print('constraints by type:', dict(cur.fetchall()))

    cur.execute("""
        select count(*) from pg_constraint
        where connamespace = 'public'::regnamespace and contype = 'f'
    """)
    print('foreign keys:', cur.fetchone()[0])

    cur.execute("select count(*) from information_schema.views where table_schema='public'")
    print('views:', cur.fetchone()[0])

    cur.execute("select count(*) from information_schema.tables where table_schema='public'")
    print('tables (incl. views):', cur.fetchone()[0])

    cur.execute("""
        select n.nspname, count(*) from pg_proc p
        join pg_namespace n on n.oid = p.pronamespace
        where n.nspname = 'public' group by 1
    """)
    print('user functions in public:', cur.fetchall())

    cur.execute("select tgname from pg_trigger where not tgisinternal order by 1")
    print('triggers:', [r[0] for r in cur.fetchall()])

    cur.execute("select count(*) from pg_indexes where schemaname='public'")
    print('indexes:', cur.fetchone()[0])

    cur.execute("select rolname from pg_roles where rolname like 'app_%' or rolname like 'hotel%'")
    print('app db roles:', [r[0] for r in cur.fetchall()])

for m in models:
    print(f'  rows {m._meta.db_table}:', m.objects.count())

# m2m / through
print('through tables:', [m._meta.db_table for m in models if m._meta.auto_created is False and m._meta.proxy is False])
