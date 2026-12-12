-- =====================================================================
-- PARCHE 08 · Auxiliares del presidente de la asamblea
-- Ya está incluido en 01_esquema.sql. Ejecútalo SOLO si ya habías corrido
-- 01_esquema.sql antes de este cambio. No borra datos y se puede repetir.
--
-- Puestos PR:1 .. PR:99 (sin límite práctico). Solo los edita el administrador del
-- evento (igual que el presidente y los jefes de área). No generan carta:
-- letter_status solo admite puestos de departamento.
-- =====================================================================
create or replace function public.slot_valid(p_slot text) returns boolean
language sql stable security definer set search_path = '' as $$
  select p_slot = 'PR'
      or p_slot ~ '^PR:[1-9][0-9]?$'          -- auxiliares del presidente (sin límite práctico)
      or public.slot_area(p_slot) is not null
$$;

create or replace function public.slot_label(p_slot text) returns text
language sql stable security definer set search_path = '' as $$
  select case
    when p_slot = 'PR' then 'Presidente de la asamblea'
    when p_slot ~ '^PR:[1-9][0-9]?$' then 'Auxiliar del presidente de la asamblea'
    when p_slot ~ '^A[CPA]:[hx]$' then
      (select case when right(p_slot, 1) = 'h' then a.name else 'Auxiliar de ' || a.name end
         from public.areas a where a.id = left(p_slot, 2))
    -- bloque «Tecnología informática y técnicos»: se muestra dentro de Audio y Video
    when p_slot ~ '^tinf:(0|[1-9][0-9]?)$' then
      case when split_part(p_slot, ':', 2) = '0' then 'Superintendente de Tecnología informática' else 'Técnico de Audio y Video' end
    when p_slot ~ '^[a-z]+:(0|[1-9][0-9]?)$' then
      (select (case
                 when split_part(p_slot, ':', 2) = '0' then (case when d.coordinator then 'Coordinador' else 'Superintendente' end)
                 -- Audio y Video: los 3 primeros auxiliares tienen su área; del 4.º en adelante, «Auxiliar» (sin límite)
                 when d.av then coalesce((array['Auxiliar Audio', 'Auxiliar Video', 'Auxiliar Plataforma'])[split_part(p_slot, ':', 2)::int], 'Auxiliar')
                 else 'Auxiliar'
               end) || ' · ' || d.name
         from public.departments d where d.id = split_part(p_slot, ':', 1))
    else '—'
  end
$$;
