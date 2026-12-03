-- =====================================================================
-- Sistema de Almacenes ITSON - Migración 26: búsqueda de préstamos
-- Módulo: 3 Préstamos y Herramientas.
-- HU10 E5 (AI-107): el panel y el historial buscan préstamos por código,
-- equipo o solicitante sin distinguir mayúsculas ni acentos, y los filtran por
-- seguimiento y por custodio.
--
-- buscar_prestamos devuelve la página pedida, del préstamo más reciente al más
-- antiguo, y en cada fila el total que cumple los filtros (igual que
-- buscar_boletas). Es security invoker sobre vista_seguimiento_prestamos: la
-- RLS limita el resultado a los campus del usuario.
--
-- p_seguimientos: VIGENTE, PROXIMO_A_VENCER, VENCIDO, DEVUELTO, ROBO_EXTRAVIO.
-- Null o vacío no filtra.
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
language sql stable security invoker set search_path = public as $$
  select v.prestamo_id, v.folio, v.codigo, v.herramienta, v.modelo,
         v.numero_serie, v.trabajador_id, v.custodio,
         v.prestado_en, v.fecha_prevista, v.devuelto_en,
         v.seguimiento, v.dias_restantes, v.dias_retraso, v.condicion,
         count(*) over ()
    from vista_seguimiento_prestamos v
         -- El seguimiento se calcula; el estado está guardado. Vigente, próximo y
         -- vencido siempre son préstamos ACTIVO: se descartan antes los cerrados.
   where v.estado = any (array(
           select case when s in ('VIGENTE', 'PROXIMO_A_VENCER', 'VENCIDO') then 'ACTIVO' else s end
             from unnest(coalesce(nullif(p_seguimientos, '{}'),
                                  array['VIGENTE', 'DEVUELTO', 'ROBO_EXTRAVIO'])) s))
     and (coalesce(cardinality(p_seguimientos), 0) = 0 or v.seguimiento = any (p_seguimientos))
     and (p_trabajador_id is null or v.trabajador_id = p_trabajador_id)
     and (nullif(btrim(p_texto), '') is null
          or sin_acentos(v.codigo) like '%' || sin_acentos(btrim(p_texto)) || '%'
          or sin_acentos(v.herramienta) like '%' || sin_acentos(btrim(p_texto)) || '%'
          or sin_acentos(v.custodio) like '%' || sin_acentos(btrim(p_texto)) || '%')
   order by v.prestado_en desc, v.prestamo_id desc
   limit p_limite offset p_desplazar
$$;

comment on function public.buscar_prestamos(text, text[], bigint, int, int) is
  'HU10: préstamos paginados; busca por código, equipo o solicitante y filtra por seguimiento y custodio.';

revoke execute on function public.buscar_prestamos(text, text[], bigint, int, int) from public, anon;
grant execute on function public.buscar_prestamos(text, text[], bigint, int, int) to authenticated;
