import os
import sys

import django

sys.path.insert(0, os.getcwd())
os.environ.setdefault('DJANGO_SETTINGS_MODULE', 'hotel_project.settings')
django.setup()

from django.apps import apps
from django.db import connection

models = [m._meta.db_table for m in apps.get_models() if m._meta.app_label == 'booking']
print('booking models:', len(models))
print(sorted(models))

with connection.cursor() as cur:
    cur.execute("select table_name from information_schema.tables "
                "where table_schema = 'public' order by 1")
    tables = [row[0] for row in cur.fetchall()]
print('total public tables:', len(tables))
print(tables)

with connection.cursor() as cur:
    cur.execute("select tgname, tgrelid::regclass::text from pg_trigger where not tgisinternal")
    print('non-internal triggers:', cur.fetchall())

with connection.cursor() as cur:
    cur.execute("select conname, contype from pg_constraint "
                "where connamespace = 'public'::regnamespace order by contype, conname")
    rows = cur.fetchall()
print('constraints:', len(rows))
for name, ctype in rows:
    print(' ', ctype, name)
