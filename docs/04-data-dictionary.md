# Словарь данных

Документ сгенерирован из живой схемы PostgreSQL скриптом
`tools/gen_data_dictionary.py` (данные `information_schema` и `pg_constraint`),
поэтому он всегда соответствует фактической базе.

Таблиц: **22**, всего столбцов: **163**.

## `amenities`

| Столбец | Тип | NULL | По умолчанию | Ключ |
|---|---|---|---|---|
| `id` | uuid | нет | — | PK |
| `name` | varchar(100) | нет | — |  |
| `category` | varchar(50) | нет | — |  |
| `is_active` | boolean | нет | — |  |

## `audit_log`

| Столбец | Тип | NULL | По умолчанию | Ключ |
|---|---|---|---|---|
| `id` | bigint | нет | — | PK |
| `table_name` | varchar(63) | нет | — |  |
| `record_id` | varchar(64) | нет | — |  |
| `operation` | varchar(10) | нет | — |  |
| `old_data` | jsonb | да | — |  |
| `new_data` | jsonb | да | — |  |
| `changed_by` | varchar(100) | нет | — |  |
| `transaction_id` | bigint | да | — |  |
| `changed_at` | timestamptz | нет | — |  |

## `auth_group`

| Столбец | Тип | NULL | По умолчанию | Ключ |
|---|---|---|---|---|
| `id` | int | нет | — | PK |
| `name` | varchar(150) | нет | — |  |

## `auth_group_permissions`

| Столбец | Тип | NULL | По умолчанию | Ключ |
|---|---|---|---|---|
| `id` | bigint | нет | — | PK |
| `group_id` | int | нет | — | FK → auth_group |
| `permission_id` | int | нет | — | FK → auth_permission |

## `auth_permission`

| Столбец | Тип | NULL | По умолчанию | Ключ |
|---|---|---|---|---|
| `id` | int | нет | — | PK |
| `name` | varchar(255) | нет | — |  |
| `content_type_id` | int | нет | — | FK → django_content_type |
| `codename` | varchar(100) | нет | — |  |

## `booking_rooms`

| Столбец | Тип | NULL | По умолчанию | Ключ |
|---|---|---|---|---|
| `id` | uuid | нет | — | PK |
| `price_at_booking` | numeric(10,2) | нет | — |  |
| `booking_id` | uuid | нет | — | FK → bookings |
| `room_id` | uuid | нет | — | FK → rooms |

## `booking_services`

| Столбец | Тип | NULL | По умолчанию | Ключ |
|---|---|---|---|---|
| `id` | uuid | нет | — | PK |
| `quantity` | int | нет | — |  |
| `booking_id` | uuid | нет | — | FK → bookings |
| `service_id` | uuid | нет | — | FK → services |

## `bookings`

| Столбец | Тип | NULL | По умолчанию | Ключ |
|---|---|---|---|---|
| `id` | uuid | нет | — | PK |
| `check_in` | timestamptz | нет | — |  |
| `check_out` | timestamptz | нет | — |  |
| `total_amount` | numeric(12,2) | нет | — |  |
| `status` | varchar(20) | нет | — |  |
| `created_at` | timestamptz | нет | — |  |
| `client_id` | uuid | нет | — | FK → clients |
| `staff_id` | uuid | да | — | FK → staff |
| `discount_percent` | numeric(5,2) | нет | — |  |
| `discount_amount` | numeric(12,2) | нет | — |  |

## `clients`

| Столбец | Тип | NULL | По умолчанию | Ключ |
|---|---|---|---|---|
| `id` | uuid | нет | — | PK |
| `phone` | varchar(20) | нет | — |  |
| `loyalty_points` | int | нет | — |  |
| `user_id` | uuid | нет | — | FK → users |

## `django_admin_log`

| Столбец | Тип | NULL | По умолчанию | Ключ |
|---|---|---|---|---|
| `id` | int | нет | — | PK |
| `action_time` | timestamptz | нет | — |  |
| `object_id` | text | да | — |  |
| `object_repr` | varchar(200) | нет | — |  |
| `action_flag` | smallint | нет | — |  |
| `change_message` | text | нет | — |  |
| `content_type_id` | int | да | — | FK → django_content_type |
| `user_id` | uuid | нет | — | FK → users |

## `django_content_type`

| Столбец | Тип | NULL | По умолчанию | Ключ |
|---|---|---|---|---|
| `id` | int | нет | — | PK |
| `app_label` | varchar(100) | нет | — |  |
| `model` | varchar(100) | нет | — |  |

## `django_migrations`

| Столбец | Тип | NULL | По умолчанию | Ключ |
|---|---|---|---|---|
| `id` | bigint | нет | — | PK |
| `app` | varchar(255) | нет | — |  |
| `name` | varchar(255) | нет | — |  |
| `applied` | timestamptz | нет | — |  |

## `django_session`

| Столбец | Тип | NULL | По умолчанию | Ключ |
|---|---|---|---|---|
| `session_key` | varchar(40) | нет | — | PK |
| `session_data` | text | нет | — |  |
| `expire_date` | timestamptz | нет | — |  |

## `room_amenities`

| Столбец | Тип | NULL | По умолчанию | Ключ |
|---|---|---|---|---|
| `id` | uuid | нет | — | PK |
| `amenity_id` | uuid | нет | — | FK → amenities |
| `room_id` | uuid | нет | — | FK → rooms |

## `room_types`

| Столбец | Тип | NULL | По умолчанию | Ключ |
|---|---|---|---|---|
| `id` | uuid | нет | — | PK |
| `name` | varchar(100) | нет | — |  |
| `base_price` | numeric(10,2) | нет | — |  |
| `capacity` | int | нет | — |  |
| `parent_type_id` | uuid | да | — | FK → room_types |

## `rooms`

| Столбец | Тип | NULL | По умолчанию | Ключ |
|---|---|---|---|---|
| `id` | uuid | нет | — | PK |
| `room_number` | varchar(20) | нет | — |  |
| `floor` | int | нет | — |  |
| `status` | varchar(20) | нет | — |  |
| `room_type_id` | uuid | нет | — | FK → room_types |

## `schema_sql_migrations`

| Столбец | Тип | NULL | По умолчанию | Ключ |
|---|---|---|---|---|
| `filename` | text | нет | — | PK |
| `checksum` | text | нет | — |  |
| `applied_at` | timestamptz | нет | now() |  |

## `services`

| Столбец | Тип | NULL | По умолчанию | Ключ |
|---|---|---|---|---|
| `id` | uuid | нет | — | PK |
| `name` | varchar(100) | нет | — |  |
| `price` | numeric(10,2) | нет | — |  |
| `is_active` | boolean | нет | — |  |

## `staff`

| Столбец | Тип | NULL | По умолчанию | Ключ |
|---|---|---|---|---|
| `id` | uuid | нет | — | PK |
| `position` | varchar(100) | нет | — |  |
| `hire_date` | date | нет | — |  |
| `user_id` | uuid | нет | — | FK → users |

## `users`

| Столбец | Тип | NULL | По умолчанию | Ключ |
|---|---|---|---|---|
| `password` | varchar(128) | нет | — |  |
| `last_login` | timestamptz | да | — |  |
| `is_superuser` | boolean | нет | — |  |
| `username` | varchar(150) | нет | — |  |
| `first_name` | varchar(150) | нет | — |  |
| `last_name` | varchar(150) | нет | — |  |
| `email` | varchar(254) | нет | — |  |
| `is_staff` | boolean | нет | — |  |
| `is_active` | boolean | нет | — |  |
| `date_joined` | timestamptz | нет | — |  |
| `id` | uuid | нет | — | PK |

## `users_groups`

| Столбец | Тип | NULL | По умолчанию | Ключ |
|---|---|---|---|---|
| `id` | bigint | нет | — | PK |
| `user_id` | uuid | нет | — | FK → users |
| `group_id` | int | нет | — | FK → auth_group |

## `users_user_permissions`

| Столбец | Тип | NULL | По умолчанию | Ключ |
|---|---|---|---|---|
| `id` | bigint | нет | — | PK |
| `user_id` | uuid | нет | — | FK → users |
| `permission_id` | int | нет | — | FK → auth_permission |

