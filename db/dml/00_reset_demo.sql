-- Удаление демонстрационных данных, созданных 01_generate_data.sql.
--
-- Порядок важен: Django не создаёт ON DELETE CASCADE в базе (каскад выполняет
-- ORM), поэтому дочерние строки удаляются явно, а клиенты — после броней
-- (у связи «клиент — бронь» политика RESTRICT).
--
-- Демо-бронь определяется по двум признакам: клиент с префиксом demo_client_
-- или номер с префиксом D. Второй признак нужен, чтобы убрать «осиротевшие»
-- связи, оставшиеся от прерванных прогонов.

create temporary table demo_booking_ids as
select b.id
  from bookings b
 where b.client_id in (
           select c.id
             from clients c
             join users u on u.id = c.user_id
            where u.username like 'demo_client_%'
       )
    or b.id in (
           select br.booking_id
             from booking_rooms br
             join rooms r on r.id = br.room_id
            where r.room_number like 'D%'
       );

delete from booking_services where booking_id in (select id from demo_booking_ids);
delete from booking_rooms    where booking_id in (select id from demo_booking_ids);
delete from bookings         where id          in (select id from demo_booking_ids);

drop table demo_booking_ids;

delete from clients
 where user_id in (select id from users where username like 'demo_client_%');

delete from users where username like 'demo_client_%';

delete from room_amenities
 where room_id in (select id from rooms where room_number like 'D%');

delete from rooms where room_number like 'D%';
delete from room_types where name like 'Демо %';
delete from services where name like 'Демо услуга %';
