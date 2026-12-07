-- =====================================================================
-- HU9 E4 (AI-103): datos del incidente en el reporte de robo o extravío.
--
-- El formulario del Figma captura el tipo de incidente, la fecha, la hora
-- (opcional) y el lugar, además de la declaración del trabajador. Antes solo se
-- guardaba la declaración; ahora cada dato va en su columna para poder consultarlo.
--
-- Las columnas nuevas admiten null: los reportes anteriores no las tienen y los
-- clientes que solo mandan la declaración siguen funcionando. Cuando llegan, la
-- función las valida:
--   * tipo: ROBO o EXTRAVIO.
--   * fecha: no futura ni anterior al día del préstamo (hora de Hermosillo).
--   * hora: solo con fecha; el momento no puede ser futuro ni anterior al préstamo.
--   * lugar: de 1 a 100 caracteres.
-- La declaración sigue siendo obligatoria y de hasta 255 caracteres.
-- =====================================================================

alter table public.reportes_robo_extravio
  add column tipo            text,
  add column fecha_incidente date,
  add column hora_incidente  time,
  add column lugar           text,
  add constraint reportes_robo_extravio_tipo_ck
    check (tipo is null or tipo in ('ROBO', 'EXTRAVIO')),
  add constraint reportes_robo_extravio_lugar_ck
    check (lugar is null or (btrim(lugar) <> '' and char_length(btrim(lugar)) <= 100)),
  add constraint reportes_robo_extravio_hora_ck
    check (hora_incidente is null or fecha_incidente is not null);

comment on column public.reportes_robo_extravio.tipo is
  'ROBO o EXTRAVIO. Null en reportes anteriores a AI-103.';
comment on column public.reportes_robo_extravio.fecha_incidente is
  'Día en que ocurrió el robo o extravío (hora de Hermosillo).';
comment on column public.reportes_robo_extravio.hora_incidente is
  'Hora del incidente, si se conoce. Solo con fecha_incidente.';
comment on column public.reportes_robo_extravio.lugar is
  'Dónde ocurrió el robo o extravío.';

drop function public.reportar_robo_extravio(bigint, text);

create function public.reportar_robo_extravio(
  p_prestamo_id      bigint,
  p_declaracion      text,
  p_tipo             text default null,  -- 'ROBO' | 'EXTRAVIO'
  p_fecha_incidente  date default null,
  p_hora_incidente   time default null,
  p_lugar            text default null)
returns text
language plpgsql security definer set search_path = public, privado as $$
declare
  v_pre     prestamos%rowtype;
  v_campus  bigint;
  v_folio   text;
  v_hoy     date := (now() at time zone 'America/Hermosillo')::date;
  v_momento timestamptz;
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
  if nullif(btrim(p_declaracion), '') is null then
    raise exception 'DECLARACION_REQUERIDA: Captura la declaración del trabajador.';
  end if;
  if p_tipo is not null and p_tipo not in ('ROBO', 'EXTRAVIO') then
    raise exception 'TIPO_INCIDENTE_INVALIDO: Indica si fue robo o extravío.';
  end if;
  if p_lugar is not null and char_length(btrim(p_lugar)) > 100 then
    raise exception 'LUGAR_INVALIDO: El lugar no puede pasar de 100 caracteres.';
  end if;
  if p_hora_incidente is not null and p_fecha_incidente is null then
    raise exception 'FECHA_INCIDENTE_INVALIDA: Indica la fecha del incidente.';
  end if;
  if p_fecha_incidente is not null then
    if p_fecha_incidente > v_hoy then
      raise exception 'FECHA_INCIDENTE_INVALIDA: La fecha del incidente no puede ser futura.';
    end if;
    if p_fecha_incidente < (v_pre.prestado_en at time zone 'America/Hermosillo')::date then
      raise exception 'FECHA_INCIDENTE_INVALIDA: La fecha del incidente no puede ser anterior al préstamo.';
    end if;
    if p_hora_incidente is not null then
      v_momento := (p_fecha_incidente + p_hora_incidente) at time zone 'America/Hermosillo';
      if v_momento > now() + interval '1 minute' then
        raise exception 'FECHA_INCIDENTE_INVALIDA: La fecha del incidente no puede ser futura.';
      end if;
      if v_momento < v_pre.prestado_en then
        raise exception 'FECHA_INCIDENTE_INVALIDA: La fecha del incidente no puede ser anterior al préstamo.';
      end if;
    end if;
  end if;

  v_folio := siguiente_folio('ROB');
  insert into reportes_robo_extravio (folio, prestamo_id, declaracion, tipo,
                                      fecha_incidente, hora_incidente, lugar)
  values (v_folio, v_pre.id, btrim(p_declaracion), p_tipo,
          p_fecha_incidente, p_hora_incidente, nullif(btrim(p_lugar), ''));
  update prestamos set estado = 'ROBO_EXTRAVIO' where id = v_pre.id;
  perform registrar_cambio_estado_activo(v_pre.activo_id, 'ROBO_EXTRAVIO',
    case p_tipo when 'ROBO' then 'Reporte de robo'
                when 'EXTRAVIO' then 'Reporte de extravío'
                else 'Reporte de robo o extravío' end,
    v_folio);
  return v_folio;
end $$;

comment on function public.reportar_robo_extravio(bigint, text, text, date, time, text) is
  'HU9 E4: cierra el préstamo como ROBO_EXTRAVIO con la declaración del trabajador y, '
  'opcionales, el tipo de incidente (ROBO/EXTRAVIO), la fecha, la hora y el lugar. '
  'Devuelve el folio ROB-.';

revoke execute on function
  public.reportar_robo_extravio(bigint, text, text, date, time, text)
  from public, anon;
grant execute on function
  public.reportar_robo_extravio(bigint, text, text, date, time, text)
  to authenticated;
