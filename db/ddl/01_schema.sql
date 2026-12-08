--
-- PostgreSQL database dump
--

\restrict 1c2VUPbcopT58WWrybXmWtim6A3idqO9J75KmB0l8Be8jpMqWYBeqM3Gydyf00z

-- Dumped from database version 18.6
-- Dumped by pg_dump version 18.6

SET statement_timeout = 0;
SET lock_timeout = 0;
SET idle_in_transaction_session_timeout = 0;
SET transaction_timeout = 0;
SET client_encoding = 'UTF8';
SET standard_conforming_strings = on;
SELECT pg_catalog.set_config('search_path', '', false);
SET check_function_bodies = false;
SET xmloption = content;
SET client_min_messages = warning;
SET row_security = off;

--
-- Name: audit_row(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.audit_row() RETURNS trigger
    LANGUAGE plpgsql
    AS $$
declare
    v_record_id text;
    v_actor     text;
begin
    if tg_op = 'DELETE' then
        v_record_id := old.id::text;
    else
        v_record_id := new.id::text;
    end if;

    v_actor := coalesce(
        nullif(current_setting('app.current_user', true), ''),
        current_user
    );

    insert into audit_log (
        table_name, record_id, operation, old_data, new_data,
        changed_by, transaction_id, changed_at
    )
    values (
        tg_table_name,
        v_record_id,
        tg_op,
        case when tg_op in ('UPDATE', 'DELETE') then to_jsonb(old) end,
        case when tg_op in ('INSERT', 'UPDATE') then to_jsonb(new) end,
        v_actor,
        txid_current(),
        now()
    );

    if tg_op = 'DELETE' then
        return old;
    end if;
    return new;
end;
$$;


--
-- Name: fn_booking_gross(uuid); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.fn_booking_gross(p_booking_id uuid) RETURNS numeric
    LANGUAGE sql STABLE
    AS $$
    select fn_booking_room_total(p_booking_id) + fn_booking_services_total(p_booking_id);
$$;


--
-- Name: fn_booking_room_total(uuid); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.fn_booking_room_total(p_booking_id uuid) RETURNS numeric
    LANGUAGE sql STABLE
    AS $$
    with nights as (
        select greatest((b.check_out::date - b.check_in::date), 0) as n
          from bookings b
         where b.id = p_booking_id
    )
    select coalesce((
               select sum(br.price_at_booking)
                 from booking_rooms br
                where br.booking_id = p_booking_id
           ), 0) * (select n from nights);
$$;


--
-- Name: fn_booking_services_total(uuid); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.fn_booking_services_total(p_booking_id uuid) RETURNS numeric
    LANGUAGE sql STABLE
    AS $$
    select coalesce((
        select sum(s.price * bs.quantity)
          from booking_services bs
          join services s on s.id = bs.service_id
         where bs.booking_id = p_booking_id
    ), 0);
$$;


--
-- Name: fn_booking_total(uuid); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.fn_booking_total(p_booking_id uuid) RETURNS numeric
    LANGUAGE sql STABLE
    AS $$
    with info as (
        select (b.check_out::date - b.check_in::date) as nights,
               coalesce(c.loyalty_points, 0)          as points
          from bookings b
          left join clients c on c.id = b.client_id
         where b.id = p_booking_id
    )
    select round(
               fn_booking_room_total(p_booking_id)
                   * (1 - fn_discount_percent(info.nights, info.points) / 100.0)
               + fn_booking_services_total(p_booking_id),
               2
           )
      from info;
$$;


--
-- Name: fn_discount_percent(integer, integer); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.fn_discount_percent(p_nights integer, p_loyalty_points integer) RETURNS numeric
    LANGUAGE sql IMMUTABLE
    AS $$
    select least(
        20.0,
        (case when coalesce(p_nights, 0) >= 7 then 10.0
              when coalesce(p_nights, 0) >= 3 then 5.0
              else 0.0 end)
        + least(10.0, floor(coalesce(p_loyalty_points, 0) / 100.0))
    );
$$;


--
-- Name: fn_occupancy(date, date); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.fn_occupancy(p_from date, p_to date) RETURNS numeric
    LANGUAGE sql STABLE
    AS $$
    with nights as (
        select d::date as night
          from generate_series(p_from::timestamp, p_to::timestamp - interval '1 day',
                               interval '1 day') as d
    ),
    rooms_total as (
        select count(*)::numeric as total from rooms
    ),
    occupied as (
        select count(*)::numeric as cnt
          from nights n
          join bookings b
            on b.status in ('pending', 'confirmed')
           and n.night >= b.check_in::date
           and n.night <  b.check_out::date
          join booking_rooms br on br.booking_id = b.id
    )
    select case
               when rt.total = 0 then 0
               when (select count(*) from nights) = 0 then 0
               else round(100.0 * o.cnt
                          / (rt.total * (select count(*) from nights)), 2)
           end
      from rooms_total rt, occupied o;
$$;


--
-- Name: fn_room_available(uuid, tstzrange); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.fn_room_available(p_room_id uuid, p_period tstzrange) RETURNS boolean
    LANGUAGE sql STABLE
    AS $$
    select not exists (
        select 1
          from booking_rooms br
          join bookings b on b.id = br.booking_id
         where br.room_id = p_room_id
           and b.status in ('pending', 'confirmed')
           and tstzrange(b.check_in, b.check_out, '[)') && p_period
    );
$$;


--
-- Name: fn_room_type_tree(uuid); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.fn_room_type_tree(p_root uuid DEFAULT NULL::uuid) RETURNS TABLE(id uuid, name character varying, parent_type_id uuid, depth integer, path text)
    LANGUAGE sql STABLE
    AS $$
    with recursive tree as (
        select rt.id, rt.name, rt.parent_type_id, 0 as depth, rt.name::text as path
          from room_types rt
         where rt.id = p_root
            or (p_root is null and rt.parent_type_id is null)
        union all
        select child.id, child.name, child.parent_type_id,
               t.depth + 1,
               t.path || ' / ' || child.name
          from room_types child
          join tree t on child.parent_type_id = t.id
    )
    select id, name, parent_type_id, depth, path
      from tree
     order by path;
$$;


--
-- Name: fn_transition_allowed(character varying, character varying, boolean); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.fn_transition_allowed(p_from character varying, p_to character varying, p_is_staff boolean) RETURNS boolean
    LANGUAGE sql IMMUTABLE
    AS $$
    select case
        when p_from = p_to then true
        when p_to = 'cancelled' then
            coalesce(p_is_staff, false) or p_from = 'pending'
        when p_to = 'confirmed' then
            coalesce(p_is_staff, false) and p_from in ('draft', 'pending')
        when p_to = 'completed' then
            coalesce(p_is_staff, false) and p_from = 'confirmed'
        else false
    end;
$$;


--
-- Name: prevent_overbooking(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.prevent_overbooking() RETURNS trigger
    LANGUAGE plpgsql
    AS $$
declare
    v_check_in  timestamptz;
    v_check_out timestamptz;
    v_status    varchar(20);
    v_conflict  uuid;
begin
    select b.check_in, b.check_out, b.status
      into v_check_in, v_check_out, v_status
      from bookings b
     where b.id = new.booking_id;

    -- Черновики и отменённые брони не занимают номер.
    if v_status is null
       or v_status not in ('pending', 'confirmed') then
        return new;
    end if;

    -- Сериализуем конкурирующие транзакции по конкретному номеру.
    perform pg_advisory_xact_lock(hashtextextended(new.room_id::text, 0));

    select b.id
      into v_conflict
      from booking_rooms br
      join bookings b on b.id = br.booking_id
     where br.room_id = new.room_id
       and br.id is distinct from new.id
       and b.status in ('pending', 'confirmed')
       and tstzrange(b.check_in, b.check_out, '[)')
           && tstzrange(v_check_in, v_check_out, '[)')
     limit 1;

    if v_conflict is not null then
        raise exception
            'room % is already booked for the requested period (booking %)',
            new.room_id, v_conflict
            using errcode = '23P01',
                  constraint = 'prevent_overbooking';
    end if;

    return new;
end;
$$;


--
-- Name: prevent_overbooking_dates(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.prevent_overbooking_dates() RETURNS trigger
    LANGUAGE plpgsql
    AS $$
declare
    v_conflict uuid;
begin
    if new.status not in ('pending', 'confirmed') then
        return new;
    end if;

    -- Даты и статус не менялись — пересечения не изменились.
    if tg_op = 'UPDATE'
       and new.status = old.status
       and new.check_in = old.check_in
       and new.check_out = old.check_out then
        return new;
    end if;

    -- Блокировки берутся в детерминированном порядке: без этого возможна
    -- взаимная блокировка двух транзакций.
    perform pg_advisory_xact_lock(hashtextextended(r.room_id::text, 0))
       from (select distinct br.room_id
               from booking_rooms br
              where br.booking_id = new.id
              order by 1) r;

    select other.booking_id
      into v_conflict
      from booking_rooms mine
      join booking_rooms other
        on other.room_id = mine.room_id
       and other.booking_id <> new.id
      join bookings ob on ob.id = other.booking_id
     where mine.booking_id = new.id
       and ob.status in ('pending', 'confirmed')
       and tstzrange(ob.check_in, ob.check_out, '[)')
           && tstzrange(new.check_in, new.check_out, '[)')
     limit 1;

    if v_conflict is not null then
        raise exception
            'booking % overlaps with booking % for the same room',
            new.id, v_conflict
            using errcode = '23P01',
                  constraint = 'prevent_overbooking';
    end if;

    return new;
end;
$$;


--
-- Name: sp_change_booking_status(uuid, character varying, boolean); Type: PROCEDURE; Schema: public; Owner: -
--

CREATE PROCEDURE public.sp_change_booking_status(IN p_booking_id uuid, IN p_to character varying, IN p_is_staff boolean)
    LANGUAGE plpgsql
    AS $$
declare
    v_from varchar(20);
begin
    select status into v_from
      from bookings
     where id = p_booking_id
       for update;

    if not found then
        raise exception 'booking % not found', p_booking_id
            using errcode = 'P0002';
    end if;

    if v_from = p_to then
        return;
    end if;

    if not fn_transition_allowed(v_from, p_to, p_is_staff) then
        raise exception 'transition % -> % is not allowed', v_from, p_to
            using errcode = 'P0001';
    end if;

    update bookings set status = p_to where id = p_booking_id;
end;
$$;


SET default_tablespace = '';

SET default_table_access_method = heap;

--
-- Name: amenities; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.amenities (
    id uuid NOT NULL,
    name character varying(100) NOT NULL,
    category character varying(50) NOT NULL,
    is_active boolean NOT NULL
);


--
-- Name: audit_log; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.audit_log (
    id bigint NOT NULL,
    table_name character varying(63) NOT NULL,
    record_id character varying(64) NOT NULL,
    operation character varying(10) NOT NULL,
    old_data jsonb,
    new_data jsonb,
    changed_by character varying(100) NOT NULL,
    transaction_id bigint,
    changed_at timestamp with time zone NOT NULL
);


--
-- Name: audit_log_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

ALTER TABLE public.audit_log ALTER COLUMN id ADD GENERATED BY DEFAULT AS IDENTITY (
    SEQUENCE NAME public.audit_log_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);


--
-- Name: auth_group; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.auth_group (
    id integer NOT NULL,
    name character varying(150) NOT NULL
);


--
-- Name: auth_group_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

ALTER TABLE public.auth_group ALTER COLUMN id ADD GENERATED BY DEFAULT AS IDENTITY (
    SEQUENCE NAME public.auth_group_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);


--
-- Name: auth_group_permissions; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.auth_group_permissions (
    id bigint NOT NULL,
    group_id integer NOT NULL,
    permission_id integer NOT NULL
);


--
-- Name: auth_group_permissions_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

ALTER TABLE public.auth_group_permissions ALTER COLUMN id ADD GENERATED BY DEFAULT AS IDENTITY (
    SEQUENCE NAME public.auth_group_permissions_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);


--
-- Name: auth_permission; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.auth_permission (
    id integer NOT NULL,
    name character varying(255) NOT NULL,
    content_type_id integer NOT NULL,
    codename character varying(100) NOT NULL
);


--
-- Name: auth_permission_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

ALTER TABLE public.auth_permission ALTER COLUMN id ADD GENERATED BY DEFAULT AS IDENTITY (
    SEQUENCE NAME public.auth_permission_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);


--
-- Name: booking_rooms; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.booking_rooms (
    id uuid NOT NULL,
    price_at_booking numeric(10,2) NOT NULL,
    booking_id uuid NOT NULL,
    room_id uuid NOT NULL
);


--
-- Name: booking_services; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.booking_services (
    id uuid NOT NULL,
    quantity integer NOT NULL,
    booking_id uuid NOT NULL,
    service_id uuid NOT NULL,
    CONSTRAINT booking_services_quantity_check CHECK ((quantity >= 0))
);


--
-- Name: bookings; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.bookings (
    id uuid NOT NULL,
    check_in timestamp with time zone NOT NULL,
    check_out timestamp with time zone NOT NULL,
    total_amount numeric(12,2) NOT NULL,
    status character varying(20) NOT NULL,
    created_at timestamp with time zone NOT NULL,
    client_id uuid NOT NULL,
    staff_id uuid,
    discount_percent numeric(5,2) NOT NULL,
    discount_amount numeric(12,2) NOT NULL,
    CONSTRAINT valid_booking_dates CHECK ((check_out > check_in))
);


--
-- Name: clients; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.clients (
    id uuid NOT NULL,
    phone character varying(20) NOT NULL,
    loyalty_points integer NOT NULL,
    user_id uuid NOT NULL,
    CONSTRAINT clients_loyalty_points_check CHECK ((loyalty_points >= 0))
);


--
-- Name: django_admin_log; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.django_admin_log (
    id integer NOT NULL,
    action_time timestamp with time zone NOT NULL,
    object_id text,
    object_repr character varying(200) NOT NULL,
    action_flag smallint NOT NULL,
    change_message text NOT NULL,
    content_type_id integer,
    user_id uuid NOT NULL,
    CONSTRAINT django_admin_log_action_flag_check CHECK ((action_flag >= 0))
);


--
-- Name: django_admin_log_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

ALTER TABLE public.django_admin_log ALTER COLUMN id ADD GENERATED BY DEFAULT AS IDENTITY (
    SEQUENCE NAME public.django_admin_log_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);


--
-- Name: django_content_type; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.django_content_type (
    id integer NOT NULL,
    app_label character varying(100) NOT NULL,
    model character varying(100) NOT NULL
);


--
-- Name: django_content_type_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

ALTER TABLE public.django_content_type ALTER COLUMN id ADD GENERATED BY DEFAULT AS IDENTITY (
    SEQUENCE NAME public.django_content_type_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);


--
-- Name: django_migrations; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.django_migrations (
    id bigint NOT NULL,
    app character varying(255) NOT NULL,
    name character varying(255) NOT NULL,
    applied timestamp with time zone NOT NULL
);


--
-- Name: django_migrations_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

ALTER TABLE public.django_migrations ALTER COLUMN id ADD GENERATED BY DEFAULT AS IDENTITY (
    SEQUENCE NAME public.django_migrations_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);


--
-- Name: django_session; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.django_session (
    session_key character varying(40) NOT NULL,
    session_data text NOT NULL,
    expire_date timestamp with time zone NOT NULL
);


--
-- Name: room_amenities; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.room_amenities (
    id uuid NOT NULL,
    amenity_id uuid NOT NULL,
    room_id uuid NOT NULL
);


--
-- Name: room_types; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.room_types (
    id uuid NOT NULL,
    name character varying(100) NOT NULL,
    base_price numeric(10,2) NOT NULL,
    capacity integer NOT NULL,
    parent_type_id uuid,
    CONSTRAINT room_types_capacity_check CHECK ((capacity >= 0))
);


--
-- Name: rooms; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.rooms (
    id uuid NOT NULL,
    room_number character varying(20) NOT NULL,
    floor integer NOT NULL,
    status character varying(20) NOT NULL,
    room_type_id uuid NOT NULL,
    CONSTRAINT rooms_floor_check CHECK ((floor >= 0))
);


--
-- Name: schema_sql_migrations; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.schema_sql_migrations (
    filename text NOT NULL,
    checksum text NOT NULL,
    applied_at timestamp with time zone DEFAULT now() NOT NULL
);


--
-- Name: services; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.services (
    id uuid NOT NULL,
    name character varying(100) NOT NULL,
    price numeric(10,2) NOT NULL,
    is_active boolean NOT NULL
);


--
-- Name: staff; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.staff (
    id uuid NOT NULL,
    "position" character varying(100) NOT NULL,
    hire_date date NOT NULL,
    user_id uuid NOT NULL
);


--
-- Name: users; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.users (
    password character varying(128) NOT NULL,
    last_login timestamp with time zone,
    is_superuser boolean NOT NULL,
    username character varying(150) NOT NULL,
    first_name character varying(150) NOT NULL,
    last_name character varying(150) NOT NULL,
    email character varying(254) NOT NULL,
    is_staff boolean NOT NULL,
    is_active boolean NOT NULL,
    date_joined timestamp with time zone NOT NULL,
    id uuid NOT NULL
);


--
-- Name: users_groups; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.users_groups (
    id bigint NOT NULL,
    user_id uuid NOT NULL,
    group_id integer NOT NULL
);


--
-- Name: users_groups_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

ALTER TABLE public.users_groups ALTER COLUMN id ADD GENERATED BY DEFAULT AS IDENTITY (
    SEQUENCE NAME public.users_groups_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);


--
-- Name: users_user_permissions; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.users_user_permissions (
    id bigint NOT NULL,
    user_id uuid NOT NULL,
    permission_id integer NOT NULL
);


--
-- Name: users_user_permissions_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

ALTER TABLE public.users_user_permissions ALTER COLUMN id ADD GENERATED BY DEFAULT AS IDENTITY (
    SEQUENCE NAME public.users_user_permissions_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);


--
-- Name: v_audit_journal; Type: VIEW; Schema: public; Owner: -
--

CREATE VIEW public.v_audit_journal AS
 SELECT id,
    changed_at,
    table_name,
    operation,
    record_id,
    changed_by,
    (old_data ->> 'status'::text) AS old_status,
    (new_data ->> 'status'::text) AS new_status
   FROM public.audit_log a;


--
-- Name: v_booking_conflicts; Type: VIEW; Schema: public; Owner: -
--

CREATE VIEW public.v_booking_conflicts AS
 SELECT r.room_number,
    b1.id AS booking_a,
    b2.id AS booking_b,
    b1.check_in AS a_check_in,
    b1.check_out AS a_check_out,
    b2.check_in AS b_check_in,
    b2.check_out AS b_check_out
   FROM ((((public.booking_rooms br1
     JOIN public.bookings b1 ON ((b1.id = br1.booking_id)))
     JOIN public.booking_rooms br2 ON (((br2.room_id = br1.room_id) AND (br2.booking_id <> br1.booking_id))))
     JOIN public.bookings b2 ON ((b2.id = br2.booking_id)))
     JOIN public.rooms r ON ((r.id = br1.room_id)))
  WHERE (((b1.status)::text = ANY ((ARRAY['pending'::character varying, 'confirmed'::character varying])::text[])) AND ((b2.status)::text = ANY ((ARRAY['pending'::character varying, 'confirmed'::character varying])::text[])) AND (tstzrange(b1.check_in, b1.check_out, '[)'::text) && tstzrange(b2.check_in, b2.check_out, '[)'::text)));


--
-- Name: v_booking_details; Type: VIEW; Schema: public; Owner: -
--

CREATE VIEW public.v_booking_details AS
 SELECT b.id,
    b.status,
    b.check_in,
    b.check_out,
    ((b.check_out)::date - (b.check_in)::date) AS nights,
    public.fn_booking_gross(b.id) AS gross_amount,
    b.discount_percent,
    b.discount_amount,
    b.total_amount,
    public.fn_booking_total(b.id) AS calculated_total,
    u.username AS client_name,
    c.phone AS client_phone,
    count(DISTINCT br.room_id) AS rooms_count,
    count(DISTINCT bs.service_id) AS services_count
   FROM ((((public.bookings b
     JOIN public.clients c ON ((c.id = b.client_id)))
     JOIN public.users u ON ((u.id = c.user_id)))
     LEFT JOIN public.booking_rooms br ON ((br.booking_id = b.id)))
     LEFT JOIN public.booking_services bs ON ((bs.booking_id = b.id)))
  GROUP BY b.id, b.status, b.check_in, b.check_out, b.discount_percent, b.discount_amount, b.total_amount, u.username, c.phone;


--
-- Name: v_client_loyalty; Type: VIEW; Schema: public; Owner: -
--

CREATE VIEW public.v_client_loyalty AS
 SELECT c.id,
    u.username,
    c.phone,
    c.loyalty_points,
    count(b.id) AS bookings_count,
    COALESCE(sum(b.total_amount) FILTER (WHERE ((b.status)::text = ANY ((ARRAY['confirmed'::character varying, 'completed'::character varying])::text[]))), (0)::numeric) AS spent_total
   FROM ((public.clients c
     JOIN public.users u ON ((u.id = c.user_id)))
     LEFT JOIN public.bookings b ON ((b.client_id = c.id)))
  GROUP BY c.id, u.username, c.phone, c.loyalty_points;


--
-- Name: v_occupancy_daily; Type: VIEW; Schema: public; Owner: -
--

CREATE VIEW public.v_occupancy_daily AS
 SELECT ((b.check_in)::date + gs.n) AS day,
    count(DISTINCT br.room_id) AS rooms_busy,
    ( SELECT count(*) AS count
           FROM public.rooms) AS rooms_total,
    round(((100.0 * (count(DISTINCT br.room_id))::numeric) / (NULLIF(( SELECT count(*) AS count
           FROM public.rooms), 0))::numeric), 2) AS occupancy_pct
   FROM ((public.bookings b
     JOIN public.booking_rooms br ON ((br.booking_id = b.id)))
     CROSS JOIN LATERAL generate_series(0, (((b.check_out)::date - (b.check_in)::date) - 1)) gs(n))
  WHERE ((b.status)::text = ANY ((ARRAY['pending'::character varying, 'confirmed'::character varying])::text[]))
  GROUP BY ((b.check_in)::date + gs.n);


--
-- Name: v_revenue_monthly; Type: VIEW; Schema: public; Owner: -
--

CREATE VIEW public.v_revenue_monthly AS
 SELECT (date_trunc('month'::text, created_at))::date AS month,
    count(*) AS bookings_count,
    sum(total_amount) AS revenue,
    round(avg(total_amount), 2) AS avg_amount
   FROM public.bookings b
  WHERE ((status)::text = ANY ((ARRAY['confirmed'::character varying, 'completed'::character varying])::text[]))
  GROUP BY ((date_trunc('month'::text, created_at))::date);


--
-- Name: v_room_availability; Type: VIEW; Schema: public; Owner: -
--

CREATE VIEW public.v_room_availability AS
 SELECT r.id AS room_id,
    r.room_number,
    rt.name AS room_type,
    r.floor,
    r.status,
    COALESCE(( SELECT min(b.check_out) AS min
           FROM (public.booking_rooms br
             JOIN public.bookings b ON ((b.id = br.booking_id)))
          WHERE ((br.room_id = r.id) AND ((b.status)::text = ANY ((ARRAY['pending'::character varying, 'confirmed'::character varying])::text[])) AND (b.check_out > now()))), now()) AS free_from
   FROM (public.rooms r
     JOIN public.room_types rt ON ((rt.id = r.room_type_id)));


--
-- Name: v_service_usage; Type: VIEW; Schema: public; Owner: -
--

CREATE VIEW public.v_service_usage AS
 SELECT s.id,
    s.name,
    s.price,
    COALESCE(count(bs.id), (0)::bigint) AS times_ordered,
    COALESCE(sum(bs.quantity), (0)::bigint) AS total_quantity,
    COALESCE(sum(((bs.quantity)::numeric * s.price)), (0)::numeric) AS revenue
   FROM (public.services s
     LEFT JOIN public.booking_services bs ON ((bs.service_id = s.id)))
  GROUP BY s.id, s.name, s.price;


--
-- Name: v_staff_workload; Type: VIEW; Schema: public; Owner: -
--

CREATE VIEW public.v_staff_workload AS
 SELECT s.id,
    u.username,
    s."position",
    count(b.id) AS bookings_count,
    count(b.id) FILTER (WHERE ((b.status)::text = 'confirmed'::text)) AS confirmed_count
   FROM ((public.staff s
     JOIN public.users u ON ((u.id = s.user_id)))
     LEFT JOIN public.bookings b ON ((b.staff_id = s.id)))
  GROUP BY s.id, u.username, s."position";


--
-- Name: amenities amenities_name_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.amenities
    ADD CONSTRAINT amenities_name_key UNIQUE (name);


--
-- Name: amenities amenities_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.amenities
    ADD CONSTRAINT amenities_pkey PRIMARY KEY (id);


--
-- Name: audit_log audit_log_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.audit_log
    ADD CONSTRAINT audit_log_pkey PRIMARY KEY (id);


--
-- Name: auth_group auth_group_name_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.auth_group
    ADD CONSTRAINT auth_group_name_key UNIQUE (name);


--
-- Name: auth_group_permissions auth_group_permissions_group_id_permission_id_0cd325b0_uniq; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.auth_group_permissions
    ADD CONSTRAINT auth_group_permissions_group_id_permission_id_0cd325b0_uniq UNIQUE (group_id, permission_id);


--
-- Name: auth_group_permissions auth_group_permissions_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.auth_group_permissions
    ADD CONSTRAINT auth_group_permissions_pkey PRIMARY KEY (id);


--
-- Name: auth_group auth_group_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.auth_group
    ADD CONSTRAINT auth_group_pkey PRIMARY KEY (id);


--
-- Name: auth_permission auth_permission_content_type_id_codename_01ab375a_uniq; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.auth_permission
    ADD CONSTRAINT auth_permission_content_type_id_codename_01ab375a_uniq UNIQUE (content_type_id, codename);


--
-- Name: auth_permission auth_permission_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.auth_permission
    ADD CONSTRAINT auth_permission_pkey PRIMARY KEY (id);


--
-- Name: booking_rooms booking_rooms_booking_id_room_id_48ebeb1b_uniq; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.booking_rooms
    ADD CONSTRAINT booking_rooms_booking_id_room_id_48ebeb1b_uniq UNIQUE (booking_id, room_id);


--
-- Name: booking_rooms booking_rooms_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.booking_rooms
    ADD CONSTRAINT booking_rooms_pkey PRIMARY KEY (id);


--
-- Name: booking_services booking_services_booking_id_service_id_78ddaa70_uniq; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.booking_services
    ADD CONSTRAINT booking_services_booking_id_service_id_78ddaa70_uniq UNIQUE (booking_id, service_id);


--
-- Name: booking_services booking_services_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.booking_services
    ADD CONSTRAINT booking_services_pkey PRIMARY KEY (id);


--
-- Name: bookings bookings_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.bookings
    ADD CONSTRAINT bookings_pkey PRIMARY KEY (id);


--
-- Name: clients clients_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.clients
    ADD CONSTRAINT clients_pkey PRIMARY KEY (id);


--
-- Name: clients clients_user_id_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.clients
    ADD CONSTRAINT clients_user_id_key UNIQUE (user_id);


--
-- Name: django_admin_log django_admin_log_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.django_admin_log
    ADD CONSTRAINT django_admin_log_pkey PRIMARY KEY (id);


--
-- Name: django_content_type django_content_type_app_label_model_76bd3d3b_uniq; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.django_content_type
    ADD CONSTRAINT django_content_type_app_label_model_76bd3d3b_uniq UNIQUE (app_label, model);


--
-- Name: django_content_type django_content_type_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.django_content_type
    ADD CONSTRAINT django_content_type_pkey PRIMARY KEY (id);


--
-- Name: django_migrations django_migrations_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.django_migrations
    ADD CONSTRAINT django_migrations_pkey PRIMARY KEY (id);


--
-- Name: django_session django_session_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.django_session
    ADD CONSTRAINT django_session_pkey PRIMARY KEY (session_key);


--
-- Name: room_amenities room_amenities_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.room_amenities
    ADD CONSTRAINT room_amenities_pkey PRIMARY KEY (id);


--
-- Name: room_amenities room_amenities_room_id_amenity_id_223ce318_uniq; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.room_amenities
    ADD CONSTRAINT room_amenities_room_id_amenity_id_223ce318_uniq UNIQUE (room_id, amenity_id);


--
-- Name: room_types room_types_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.room_types
    ADD CONSTRAINT room_types_pkey PRIMARY KEY (id);


--
-- Name: rooms rooms_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.rooms
    ADD CONSTRAINT rooms_pkey PRIMARY KEY (id);


--
-- Name: rooms rooms_room_number_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.rooms
    ADD CONSTRAINT rooms_room_number_key UNIQUE (room_number);


--
-- Name: schema_sql_migrations schema_sql_migrations_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.schema_sql_migrations
    ADD CONSTRAINT schema_sql_migrations_pkey PRIMARY KEY (filename);


--
-- Name: services services_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.services
    ADD CONSTRAINT services_pkey PRIMARY KEY (id);


--
-- Name: staff staff_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.staff
    ADD CONSTRAINT staff_pkey PRIMARY KEY (id);


--
-- Name: staff staff_user_id_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.staff
    ADD CONSTRAINT staff_user_id_key UNIQUE (user_id);


--
-- Name: users_groups users_groups_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.users_groups
    ADD CONSTRAINT users_groups_pkey PRIMARY KEY (id);


--
-- Name: users_groups users_groups_user_id_group_id_fc7788e8_uniq; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.users_groups
    ADD CONSTRAINT users_groups_user_id_group_id_fc7788e8_uniq UNIQUE (user_id, group_id);


--
-- Name: users users_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.users
    ADD CONSTRAINT users_pkey PRIMARY KEY (id);


--
-- Name: users_user_permissions users_user_permissions_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.users_user_permissions
    ADD CONSTRAINT users_user_permissions_pkey PRIMARY KEY (id);


--
-- Name: users_user_permissions users_user_permissions_user_id_permission_id_3b86cbdf_uniq; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.users_user_permissions
    ADD CONSTRAINT users_user_permissions_user_id_permission_id_3b86cbdf_uniq UNIQUE (user_id, permission_id);


--
-- Name: users users_username_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.users
    ADD CONSTRAINT users_username_key UNIQUE (username);


--
-- Name: amenities_name_f879d0a5_like; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX amenities_name_f879d0a5_like ON public.amenities USING btree (name varchar_pattern_ops);


--
-- Name: audit_log_changed_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX audit_log_changed_idx ON public.audit_log USING btree (changed_at);


--
-- Name: audit_log_record_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX audit_log_record_idx ON public.audit_log USING btree (table_name, record_id);


--
-- Name: auth_group_name_a6ea08ec_like; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX auth_group_name_a6ea08ec_like ON public.auth_group USING btree (name varchar_pattern_ops);


--
-- Name: auth_group_permissions_group_id_b120cbf9; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX auth_group_permissions_group_id_b120cbf9 ON public.auth_group_permissions USING btree (group_id);


--
-- Name: auth_group_permissions_permission_id_84c5c92e; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX auth_group_permissions_permission_id_84c5c92e ON public.auth_group_permissions USING btree (permission_id);


--
-- Name: auth_permission_content_type_id_2f476e4b; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX auth_permission_content_type_id_2f476e4b ON public.auth_permission USING btree (content_type_id);


--
-- Name: booking_rooms_booking_id_83eb9ad1; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX booking_rooms_booking_id_83eb9ad1 ON public.booking_rooms USING btree (booking_id);


--
-- Name: booking_rooms_room_id_183253f7; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX booking_rooms_room_id_183253f7 ON public.booking_rooms USING btree (room_id);


--
-- Name: booking_services_booking_id_f75df9e4; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX booking_services_booking_id_f75df9e4 ON public.booking_services USING btree (booking_id);


--
-- Name: booking_services_service_id_36129da1; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX booking_services_service_id_36129da1 ON public.booking_services USING btree (service_id);


--
-- Name: bookings_client_id_89ca745f; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX bookings_client_id_89ca745f ON public.bookings USING btree (client_id);


--
-- Name: bookings_staff_id_3f66f50c; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX bookings_staff_id_3f66f50c ON public.bookings USING btree (staff_id);


--
-- Name: django_admin_log_content_type_id_c4bce8eb; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX django_admin_log_content_type_id_c4bce8eb ON public.django_admin_log USING btree (content_type_id);


--
-- Name: django_admin_log_user_id_c564eba6; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX django_admin_log_user_id_c564eba6 ON public.django_admin_log USING btree (user_id);


--
-- Name: django_session_expire_date_a5c62663; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX django_session_expire_date_a5c62663 ON public.django_session USING btree (expire_date);


--
-- Name: django_session_session_key_c0390e0f_like; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX django_session_session_key_c0390e0f_like ON public.django_session USING btree (session_key varchar_pattern_ops);


--
-- Name: idx_bookings_active_created; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_bookings_active_created ON public.bookings USING btree (created_at DESC) WHERE ((status)::text = ANY ((ARRAY['pending'::character varying, 'confirmed'::character varying])::text[]));


--
-- Name: idx_bookings_checkin_checkout; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_bookings_checkin_checkout ON public.bookings USING btree (check_in, check_out);


--
-- Name: idx_bookings_client_created; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_bookings_client_created ON public.bookings USING btree (client_id, created_at DESC);


--
-- Name: idx_bookings_period; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_bookings_period ON public.bookings USING gist (tstzrange(check_in, check_out, '[)'::text));


--
-- Name: room_amenities_amenity_id_2ff5d8a7; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX room_amenities_amenity_id_2ff5d8a7 ON public.room_amenities USING btree (amenity_id);


--
-- Name: room_amenities_room_id_01c81192; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX room_amenities_room_id_01c81192 ON public.room_amenities USING btree (room_id);


--
-- Name: room_types_parent_type_id_3501b4fe; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX room_types_parent_type_id_3501b4fe ON public.room_types USING btree (parent_type_id);


--
-- Name: rooms_room_number_f06ed514_like; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX rooms_room_number_f06ed514_like ON public.rooms USING btree (room_number varchar_pattern_ops);


--
-- Name: rooms_room_type_id_c94e486c; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX rooms_room_type_id_c94e486c ON public.rooms USING btree (room_type_id);


--
-- Name: users_groups_group_id_2f3517aa; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX users_groups_group_id_2f3517aa ON public.users_groups USING btree (group_id);


--
-- Name: users_groups_user_id_f500bee5; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX users_groups_user_id_f500bee5 ON public.users_groups USING btree (user_id);


--
-- Name: users_user_permissions_permission_id_6d08dcd2; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX users_user_permissions_permission_id_6d08dcd2 ON public.users_user_permissions USING btree (permission_id);


--
-- Name: users_user_permissions_user_id_92473840; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX users_user_permissions_user_id_92473840 ON public.users_user_permissions USING btree (user_id);


--
-- Name: users_username_e8658fc8_like; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX users_username_e8658fc8_like ON public.users USING btree (username varchar_pattern_ops);


--
-- Name: bookings audit_bookings; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER audit_bookings AFTER INSERT OR DELETE OR UPDATE ON public.bookings FOR EACH ROW EXECUTE FUNCTION public.audit_row();


--
-- Name: rooms audit_rooms; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER audit_rooms AFTER INSERT OR DELETE OR UPDATE ON public.rooms FOR EACH ROW EXECUTE FUNCTION public.audit_row();


--
-- Name: bookings prevent_overbooking_booking; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER prevent_overbooking_booking BEFORE UPDATE OF check_in, check_out, status ON public.bookings FOR EACH ROW EXECUTE FUNCTION public.prevent_overbooking_dates();


--
-- Name: booking_rooms prevent_overbooking_room; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER prevent_overbooking_room BEFORE INSERT OR UPDATE OF room_id, booking_id ON public.booking_rooms FOR EACH ROW EXECUTE FUNCTION public.prevent_overbooking();


--
-- Name: auth_group_permissions auth_group_permissio_permission_id_84c5c92e_fk_auth_perm; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.auth_group_permissions
    ADD CONSTRAINT auth_group_permissio_permission_id_84c5c92e_fk_auth_perm FOREIGN KEY (permission_id) REFERENCES public.auth_permission(id) DEFERRABLE INITIALLY DEFERRED;


--
-- Name: auth_group_permissions auth_group_permissions_group_id_b120cbf9_fk_auth_group_id; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.auth_group_permissions
    ADD CONSTRAINT auth_group_permissions_group_id_b120cbf9_fk_auth_group_id FOREIGN KEY (group_id) REFERENCES public.auth_group(id) DEFERRABLE INITIALLY DEFERRED;


--
-- Name: auth_permission auth_permission_content_type_id_2f476e4b_fk_django_co; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.auth_permission
    ADD CONSTRAINT auth_permission_content_type_id_2f476e4b_fk_django_co FOREIGN KEY (content_type_id) REFERENCES public.django_content_type(id) DEFERRABLE INITIALLY DEFERRED;


--
-- Name: booking_rooms booking_rooms_booking_id_83eb9ad1_fk_bookings_id; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.booking_rooms
    ADD CONSTRAINT booking_rooms_booking_id_83eb9ad1_fk_bookings_id FOREIGN KEY (booking_id) REFERENCES public.bookings(id) DEFERRABLE INITIALLY DEFERRED;


--
-- Name: booking_rooms booking_rooms_room_id_183253f7_fk_rooms_id; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.booking_rooms
    ADD CONSTRAINT booking_rooms_room_id_183253f7_fk_rooms_id FOREIGN KEY (room_id) REFERENCES public.rooms(id) DEFERRABLE INITIALLY DEFERRED;


--
-- Name: booking_services booking_services_booking_id_f75df9e4_fk_bookings_id; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.booking_services
    ADD CONSTRAINT booking_services_booking_id_f75df9e4_fk_bookings_id FOREIGN KEY (booking_id) REFERENCES public.bookings(id) DEFERRABLE INITIALLY DEFERRED;


--
-- Name: booking_services booking_services_service_id_36129da1_fk_services_id; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.booking_services
    ADD CONSTRAINT booking_services_service_id_36129da1_fk_services_id FOREIGN KEY (service_id) REFERENCES public.services(id) DEFERRABLE INITIALLY DEFERRED;


--
-- Name: bookings bookings_client_id_89ca745f_fk_clients_id; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.bookings
    ADD CONSTRAINT bookings_client_id_89ca745f_fk_clients_id FOREIGN KEY (client_id) REFERENCES public.clients(id) DEFERRABLE INITIALLY DEFERRED;


--
-- Name: bookings bookings_staff_id_3f66f50c_fk_staff_id; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.bookings
    ADD CONSTRAINT bookings_staff_id_3f66f50c_fk_staff_id FOREIGN KEY (staff_id) REFERENCES public.staff(id) DEFERRABLE INITIALLY DEFERRED;


--
-- Name: clients clients_user_id_7b027952_fk_users_id; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.clients
    ADD CONSTRAINT clients_user_id_7b027952_fk_users_id FOREIGN KEY (user_id) REFERENCES public.users(id) DEFERRABLE INITIALLY DEFERRED;


--
-- Name: django_admin_log django_admin_log_content_type_id_c4bce8eb_fk_django_co; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.django_admin_log
    ADD CONSTRAINT django_admin_log_content_type_id_c4bce8eb_fk_django_co FOREIGN KEY (content_type_id) REFERENCES public.django_content_type(id) DEFERRABLE INITIALLY DEFERRED;


--
-- Name: django_admin_log django_admin_log_user_id_c564eba6_fk_users_id; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.django_admin_log
    ADD CONSTRAINT django_admin_log_user_id_c564eba6_fk_users_id FOREIGN KEY (user_id) REFERENCES public.users(id) DEFERRABLE INITIALLY DEFERRED;


--
-- Name: room_amenities room_amenities_amenity_id_2ff5d8a7_fk_amenities_id; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.room_amenities
    ADD CONSTRAINT room_amenities_amenity_id_2ff5d8a7_fk_amenities_id FOREIGN KEY (amenity_id) REFERENCES public.amenities(id) DEFERRABLE INITIALLY DEFERRED;


--
-- Name: room_amenities room_amenities_room_id_01c81192_fk_rooms_id; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.room_amenities
    ADD CONSTRAINT room_amenities_room_id_01c81192_fk_rooms_id FOREIGN KEY (room_id) REFERENCES public.rooms(id) DEFERRABLE INITIALLY DEFERRED;


--
-- Name: room_types room_types_parent_type_id_3501b4fe_fk_room_types_id; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.room_types
    ADD CONSTRAINT room_types_parent_type_id_3501b4fe_fk_room_types_id FOREIGN KEY (parent_type_id) REFERENCES public.room_types(id) DEFERRABLE INITIALLY DEFERRED;


--
-- Name: rooms rooms_room_type_id_c94e486c_fk_room_types_id; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.rooms
    ADD CONSTRAINT rooms_room_type_id_c94e486c_fk_room_types_id FOREIGN KEY (room_type_id) REFERENCES public.room_types(id) DEFERRABLE INITIALLY DEFERRED;


--
-- Name: staff staff_user_id_e6242ba6_fk_users_id; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.staff
    ADD CONSTRAINT staff_user_id_e6242ba6_fk_users_id FOREIGN KEY (user_id) REFERENCES public.users(id) DEFERRABLE INITIALLY DEFERRED;


--
-- Name: users_groups users_groups_group_id_2f3517aa_fk_auth_group_id; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.users_groups
    ADD CONSTRAINT users_groups_group_id_2f3517aa_fk_auth_group_id FOREIGN KEY (group_id) REFERENCES public.auth_group(id) DEFERRABLE INITIALLY DEFERRED;


--
-- Name: users_groups users_groups_user_id_f500bee5_fk_users_id; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.users_groups
    ADD CONSTRAINT users_groups_user_id_f500bee5_fk_users_id FOREIGN KEY (user_id) REFERENCES public.users(id) DEFERRABLE INITIALLY DEFERRED;


--
-- Name: users_user_permissions users_user_permissio_permission_id_6d08dcd2_fk_auth_perm; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.users_user_permissions
    ADD CONSTRAINT users_user_permissio_permission_id_6d08dcd2_fk_auth_perm FOREIGN KEY (permission_id) REFERENCES public.auth_permission(id) DEFERRABLE INITIALLY DEFERRED;


--
-- Name: users_user_permissions users_user_permissions_user_id_92473840_fk_users_id; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.users_user_permissions
    ADD CONSTRAINT users_user_permissions_user_id_92473840_fk_users_id FOREIGN KEY (user_id) REFERENCES public.users(id) DEFERRABLE INITIALLY DEFERRED;


--
-- PostgreSQL database dump complete
--

\unrestrict 1c2VUPbcopT58WWrybXmWtim6A3idqO9J75KmB0l8Be8jpMqWYBeqM3Gydyf00z

