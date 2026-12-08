-- 006: роли СУБД и права доступа.
--
-- Роли кластерные, поэтому создание идемпотентно (DO-блок). Права выдаются
-- в текущей базе, а GRANT CONNECT строится от current_database(), чтобы
-- скрипт работал и на тестовой базе.
--
-- Пароли ролям не задаются: в локальной конфигурации используется доверенная
-- аутентификация. В эксплуатации пароль задаётся отдельно:
--   ALTER ROLE hotel_staff PASSWORD '...';
--
-- Откат: см. обратный SQL в django-миграции 0007 (права снимаются,
-- сами роли не удаляются, чтобы не затронуть другие базы кластера).

do $$
begin
    if not exists (select 1 from pg_roles where rolname = 'hotel_readonly') then
        create role hotel_readonly login;
    end if;
    if not exists (select 1 from pg_roles where rolname = 'hotel_staff') then
        create role hotel_staff login;
    end if;
    if not exists (select 1 from pg_roles where rolname = 'hotel_admin') then
        create role hotel_admin login;
    end if;
end $$;

do $$
begin
    execute format(
        'grant connect on database %I to hotel_readonly, hotel_staff, hotel_admin',
        current_database()
    );
end $$;

grant usage on schema public to hotel_readonly, hotel_staff, hotel_admin;

-- 1. Чтение: справочники и отчёты. Журнал аудита закрыт.
grant select on all tables in schema public to hotel_readonly;
revoke insert, update, delete, truncate on all tables in schema public
    from hotel_readonly;
revoke select on audit_log from hotel_readonly;
revoke select on v_audit_journal from hotel_readonly;
grant execute on all functions in schema public to hotel_readonly;

-- 2. Сотрудник: чтение всего и запись операционных таблиц.
grant select on all tables in schema public to hotel_staff;
grant insert, update on
    bookings, booking_rooms, booking_services, rooms, audit_log
    to hotel_staff;
grant usage on all sequences in schema public to hotel_staff;
grant execute on all functions in schema public to hotel_staff;
grant execute on all procedures in schema public to hotel_staff;

-- 3. Администратор: полный доступ к объектам базы.
grant all privileges on all tables in schema public to hotel_admin;
grant all privileges on all sequences in schema public to hotel_admin;
grant execute on all functions in schema public to hotel_admin;
grant execute on all procedures in schema public to hotel_admin;

-- Права на объекты, созданные в будущем.
alter default privileges in schema public grant select on tables to hotel_readonly;
alter default privileges in schema public grant select on tables to hotel_staff;
alter default privileges in schema public grant all on tables to hotel_admin;
alter default privileges in schema public grant all on sequences to hotel_admin;
