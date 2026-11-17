-- =====================================================================
-- PARCHE 06 · Edición del directorio por todo el equipo
-- Ya está incluido en 01_esquema.sql. Ejecútalo SOLO si ya habías corrido
-- 01_esquema.sql antes de este cambio. No borra datos y se puede repetir.
--
--  · Administrador y editores pueden EDITAR los datos de una persona y AGREGAR personas.
--  · Quitar personas e importar varias a la vez (una sola operación) sigue siendo del administrador del evento.
--  · El registro anota quién editó y el valor anterior de cada campo.
-- =====================================================================
create or replace function public.trg_people_bu() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if new.id <> old.id or new.event_id <> old.event_id then
    raise exception 'No se puede cambiar el identificador de una persona' using errcode = '42501';
  end if;

  -- auth.uid() nulo = operación de confianza (SQL Editor / service_role): sin restricciones.
  -- Los datos de la persona (nombre, congregación, teléfono, correo) los puede editar todo el equipo
  -- (administrador y editores). Solo «sin participación» tiene una regla fina para el editor:
  if auth.uid() is not null and not public.is_admin(new.event_id) then
    if new.no is distinct from old.no then
      if public.member_role(new.event_id) is distinct from 'editor' then
        raise exception 'No tienes permiso para marcar «sin participación»' using errcode = '42501';
      end if;
      -- a libres y a quienes estén en su área (no a quien tenga una asignación fuera de ella)
      if exists (select 1 from public.assignments a
                 where a.event_id = old.event_id and a.person_id = old.id
                   and not public.can_edit_slot(a.event_id, a.slot)) then
        raise exception 'La persona tiene una asignación fuera de tu área' using errcode = '42501';
      end if;
    end if;
  end if;

  -- Marcar «sin participación» quita todas sus asignaciones (cada una queda en el registro)
  if new.no and not old.no then
    delete from public.assignments a where a.event_id = new.event_id and a.person_id = new.id;
  end if;
  return new;
end $$;

create or replace function public.trg_people_log_ins() returns trigger
language plpgsql security definer set search_path = '' as $$
declare g record; one text;
begin
  for g in select event_id, count(*) as n from new_rows group by event_id loop
    -- varias personas en una sola operación = importación: solo el administrador del evento
    if g.n > 1 and auth.uid() is not null and not public.is_admin(g.event_id) then
      raise exception 'Solo el administrador del evento puede agregar varias personas a la vez (importar)' using errcode = '42501';
    end if;
    if g.n = 1 then
      select r.nombre into one from new_rows r where r.event_id = g.event_id;
      perform public.app_log(g.event_id, 'Agregó a ' || one || ' al directorio');
    else
      perform public.app_log(g.event_id, 'Importó ' || g.n || ' personas');
    end if;
  end loop;
  return null;
end $$;

create or replace function public.trg_people_log_data() returns trigger
language plpgsql security definer set search_path = '' as $$
declare ch text[] := '{}';
begin
  if old.nombre is distinct from new.nombre then
    ch := ch || ('nombre «' || coalesce(nullif(old.nombre, ''), '(vacío)') || '» → «' || coalesce(nullif(new.nombre, ''), '(vacío)') || '»'); end if;
  if old.cong is distinct from new.cong then
    ch := ch || ('congregación «' || coalesce(nullif(old.cong, ''), '(vacío)') || '» → «' || coalesce(nullif(new.cong, ''), '(vacío)') || '»'); end if;
  if old.tel is distinct from new.tel then
    ch := ch || ('teléfono «' || coalesce(nullif(old.tel, ''), '(vacío)') || '» → «' || coalesce(nullif(new.tel, ''), '(vacío)') || '»'); end if;
  if old.correo is distinct from new.correo then
    ch := ch || ('correo «' || coalesce(nullif(old.correo, ''), '(vacío)') || '» → «' || coalesce(nullif(new.correo, ''), '(vacío)') || '»'); end if;
  if array_length(ch, 1) > 0 then
    perform public.app_log(new.event_id, 'Editó a ' || old.nombre || ': ' || array_to_string(ch, '; '));
  end if;
  return null;
end $$;

drop trigger if exists people_log_data on public.people;
create trigger people_log_data after update of nombre, cong, tel, correo on public.people
  for each row when (old.nombre is distinct from new.nombre or old.cong is distinct from new.cong
                  or old.tel is distinct from new.tel or old.correo is distinct from new.correo)
  execute function public.trg_people_log_data();

drop policy if exists people_ins on public.people;
create policy people_ins on public.people for insert to authenticated
  with check (public.member_role(event_id) in ('admin', 'editor'));
