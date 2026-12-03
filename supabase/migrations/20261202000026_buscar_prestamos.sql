-- =====================================================================
-- Sistema de Almacenes ITSON - Migración 26: búsqueda de préstamos
-- Módulo: 3 Préstamos y Herramientas.
-- HU10 E5 (AI-107): el panel y el historial buscan préstamos por código,
-- equipo o solicitante sin distinguir mayúsculas ni acentos, y los filtran por
-- seguimiento y por custodio.
--
-- buscar_prestamos devuelve la página pedida, del préstamo más reciente al más
-- antiguo, y en cada fila el total que cumple los filtros (igual que
-- buscar_boletas).
--
-- Es security definer y filtra explícitamente por mis_campus(), igual que
-- obtener_notificaciones. Con security invoker la RLS de activos revisa la
-- ubicación préstamo por préstamo, y el total (count(*) over ()) obliga a
-- revisarlos todos: con 20,000 préstamos el historial tardaba 45 s; así tarda
-- menos de medio segundo y devuelve las mismas filas. crear_boleta solo presta
-- activos del campus de la boleta; aun así se exige también el campus de la
-- boleta (lo que pedía la RLS de boletas), por si algún día un equipo cambia de
-- campus: el campus nuevo no debe ver los préstamos anteriores.
--
-- p_seguimientos: VIGENTE, PROXIMO_A_VENCER, VENCIDO, DEVUELTO, ROBO_EXTRAVIO.
-- Null o vacío no filtra.
--
-- p_texto se busca literal: % y _ no son comodines. p_limite va de 1 a 1000
-- (null = 50) y p_desplazar no baja de 0, para que un valor raro no devuelva
-- todo el campus ni un error.
--
--   select * from buscar_prestamos('taladro', '{VENCIDO}', null, 20, 0)
-- =====================================================================

create function public.buscar_prestamos(
  p_texto         text   default null,
  p_seguimientos  text[] default null,
  p_trabajador_id bigint default null,
  p_limite        int    default 50,
  p_desplazar     int    default 0)
returns table (
  prestamo_id bigint, folio text, codigo text, herramienta text, modelo text,
  numero_serie text, trabajador_id bigint, custodio text,
  prestado_en timestamptz, fecha_prevista timestamptz, devuelto_en timestamptz,
  seguimiento text, dias_restantes int, dias_retraso int, condicion text,
  total_resultados bigint)
language sql stable security definer set search_path = public, privado as $$
  select v.prestamo_id, v.folio, v.codigo, v.herramienta, v.modelo,
         v.numero_serie, v.trabajador_id, v.custodio,
         v.prestado_en, v.fecha_prevista, v.devuelto_en,
         v.seguimiento, v.dias_restantes, v.dias_retraso, v.condicion,
         count(*) over ()
    from vista_seguimiento_prestamos v
         -- Texto con \ % _ escapados para el like.
         cross join (select '%' || replace(replace(replace(sin_acentos(btrim(p_texto)),
                       '\', '\\'), '%', '\%'), '_', '\_') || '%' as patron) t
   where v.campus_id in (select mis_campus())
     and exists (select 1 from prestamos p
                   join boletas_herramientas bh on bh.id = p.boleta_herramienta_id
                   join boletas b on b.id = bh.boleta_id
                  where p.id = v.prestamo_id and b.campus_id in (select mis_campus()))
         -- El seguimiento se calcula; el estado está guardado. Vigente, próximo y
         -- vencido siempre son préstamos ACTIVO: se descartan antes los cerrados.
     and v.estado = any (array(
           select case when s in ('VIGENTE', 'PROXIMO_A_VENCER', 'VENCIDO') then 'ACTIVO' else s end
             from unnest(coalesce(nullif(p_seguimientos, '{}'),
                                  array['VIGENTE', 'DEVUELTO', 'ROBO_EXTRAVIO'])) s))
     and (coalesce(cardinality(p_seguimientos), 0) = 0 or v.seguimiento = any (p_seguimientos))
     and (p_trabajador_id is null or v.trabajador_id = p_trabajador_id)
     and (nullif(btrim(p_texto), '') is null
          or sin_acentos(v.codigo) like t.patron escape '\'
          or sin_acentos(v.herramienta) like t.patron escape '\'
          or sin_acentos(v.custodio) like t.patron escape '\')
   order by v.prestado_en desc, v.prestamo_id desc
   limit least(greatest(coalesce(p_limite, 50), 1), 1000)
  offset greatest(coalesce(p_desplazar, 0), 0)
$$;

comment on function public.buscar_prestamos(text, text[], bigint, int, int) is
  'HU10: préstamos paginados; busca por código, equipo o solicitante y filtra por seguimiento y custodio.';

revoke execute on function public.buscar_prestamos(text, text[], bigint, int, int) from public, anon;
grant execute on function public.buscar_prestamos(text, text[], bigint, int, int) to authenticated;
