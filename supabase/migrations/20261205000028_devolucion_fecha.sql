-- =====================================================================
-- HU9 (AI-104): registrar_devolucion devuelve la fecha y hora de la devolución.
--
-- HU9 E1: la fecha y hora de devolución se registran automáticamente con la hora
-- del servidor (now()) al confirmar; no se pueden capturar ni cambiar, así no se
-- pueden registrar devoluciones con fecha anterior para quitar días de retraso
-- (E3). La función ahora también devuelve devuelto_en, para que la app muestre en
-- el resumen la fecha y hora con que quedó registrada.
--
-- Cambia el tipo de retorno, así que se borra la anterior y se crea de nuevo con
-- los mismos parámetros.
-- =====================================================================

drop function public.registrar_devolucion(bigint, text, text, text, text, text);

create function public.registrar_devolucion(
  p_prestamo_id       bigint,
  p_condicion         text,      -- 'BUEN_ESTADO' | 'DANADO'
  p_firma_entrega     text,      -- firma del trabajador que regresa el equipo
  p_firma_recibe      text,      -- firma del almacenista
  p_descripcion_dano  text default null,
  p_observaciones     text default null)
returns table (devolucion_id bigint, folio text, dias_retraso int, estado_activo text,
               devuelto_en timestamptz)
language plpgsql security definer set search_path = public, privado as $$
declare
  v_pre      prestamos%rowtype;
  v_campus   bigint;
  v_folio    text;
  v_retraso  int;
  v_estado   text;
  v_id       bigint;
  v_devuelto timestamptz := now();  -- HU9 E1: automática, la del servidor
begin
  select * into v_pre from prestamos where id = p_prestamo_id for update;
  if v_pre.id is null then
    raise exception 'PRESTAMO_NO_EXISTE: El préstamo no existe.';
  end if;
  select al.campus_id into v_campus from activos a
    join ubicaciones u on u.id = a.ubicacion_id join almacenes al on al.id = u.almacen_id
   where a.id = v_pre.activo_id;
  perform campus_de_operacion(v_campus);
  if v_pre.estado <> 'ACTIVO' then
    raise exception 'PRESTAMO_CERRADO: El préstamo ya está cerrado (%).', lower(v_pre.estado);
  end if;
  if p_condicion not in ('BUEN_ESTADO', 'DANADO') then
    raise exception 'CONDICION_INVALIDA: Indica si el equipo regresó en buen estado o dañado.';
  end if;
  if p_condicion = 'DANADO' and nullif(btrim(p_descripcion_dano), '') is null then
    raise exception 'DESCRIPCION_REQUERIDA: Describe el daño o la falla.';
  end if;
  if nullif(btrim(p_firma_entrega), '') is null or nullif(btrim(p_firma_recibe), '') is null then
    raise exception 'FIRMAS_REQUERIDAS: Deben firmar el trabajador y el almacenista.';
  end if;

  -- HU9 E3: días naturales de retraso, en hora de Sonora
  v_retraso := greatest(0, (v_devuelto at time zone 'America/Hermosillo')::date
                         - (v_pre.fecha_prevista at time zone 'America/Hermosillo')::date);
  v_folio := siguiente_folio('DEV');
  insert into devoluciones (folio, prestamo_id, devuelto_en, condicion, descripcion_dano,
                              dias_retraso, firma_entrega_path, firma_recibe_path, observaciones)
  values (v_folio, v_pre.id, v_devuelto, p_condicion, nullif(btrim(p_descripcion_dano), ''),
          v_retraso, btrim(p_firma_entrega), btrim(p_firma_recibe),
          nullif(btrim(p_observaciones), ''))
  returning id into v_id;
  update prestamos set estado = 'DEVUELTO' where id = v_pre.id;

  v_estado := case when p_condicion = 'DANADO' then 'EN_REPARACION' else 'DISPONIBLE' end;
  perform registrar_cambio_estado_activo(v_pre.activo_id, v_estado,
    case when p_condicion = 'DANADO'
         then left('Devuelto dañado: ' || btrim(p_descripcion_dano), 255)
         else 'Devolución' end,
    v_folio);
  return query select v_id, v_folio, v_retraso, v_estado, v_devuelto;
end $$;

comment on function public.registrar_devolucion(bigint, text, text, text, text, text) is
  'HU9: registra la devolución con dictamen y firmas, cierra el préstamo y cambia el estado '
  'del activo. La fecha y hora de devolución es la del servidor al confirmar (no se captura). '
  'Devuelve el folio DEV-, los días de retraso, el nuevo estado del activo y la fecha y hora '
  'de la devolución.';

revoke execute on function
  public.registrar_devolucion(bigint, text, text, text, text, text)
  from public, anon;
grant execute on function
  public.registrar_devolucion(bigint, text, text, text, text, text)
  to authenticated;
