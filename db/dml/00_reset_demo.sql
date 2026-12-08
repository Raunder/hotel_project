-- Удаление демонстрационных данных, созданных 01_generate_data.sql.
--
-- Порядок важен из-за политик удаления: брони ссылаются на клиентов через
-- RESTRICT, поэтому сначала удаляются брони (связи уходят каскадом),
-- и только затем клиенты и справочники.

delete from bookings
 where client_id in (
       select c.id
         from clients c
         join users u on u.id = c.user_id
        where u.username like 'demo_client_%'
 );

delete from clients
 where user_id in (select id from users where username like 'demo_client_%');

delete from users where username like 'demo_client_%';

delete from rooms where room_number like 'D%';
delete from room_types where name like 'Демо %';
delete from services where name like 'Демо услуга %';
