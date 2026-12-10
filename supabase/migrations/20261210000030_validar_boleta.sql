-- =====================================================================
-- Sistema de Almacenes ITSON - Migración 30: validar la boleta sin guardarla
-- HU6 (AI-122): la app sube las firmas antes de llamar a crear_boleta. Si la
-- boleta se rechazaba, las firmas ya estaban en Storage y quedaban sueltas.
--
-- validar_boleta aplica las mismas reglas que crear_boleta (migración 19),
-- con los mismos códigos y mensajes, pero no guarda nada. No revisa las
-- firmas, porque todavía no existen. crear_boleta vuelve a validar todo: lo
-- que cambie entre las dos llamadas se sigue rechazando ahí.
--
-- IMPORTANTE: si cambia una regla en crear_boleta, hay que cambiarla también
-- aquí.
-- =====================================================================

create or replace function public.validar_boleta(
  p_materiales          jsonb  default '[]'::jsonb,
  p_herramientas        jsonb  default '[]'::jsonb,
  p_trabajador_id       bigint default null,
  p_solicitante_nombre  text   default null,
  p_solicitante_unidad  text   default null,
  p_zona_id             bigint default null,
  p_campus_id           bigint default null)
returns void
language plpgsql stable security definer set search_path = public, privado as $$
declare
  v_campus     bigint;
  v_zona       bigint := p_zona_id;
  v_item       jsonb;
  v_prod       productos%rowtype;
  v_base       numeric;
  v_eval       record;
  v_act        record;
  v_dias       int;
  v_custodio   text;
  v_prevista   timestamptz;
begin
  v_campus := campus_de_operacion(p_campus_id);

  if jsonb_array_length(coalesce(p_materiales, '[]')) + jsonb_array_length(coalesce(p_herramientas, '[]')) = 0 then
    raise exception 'BOLETA_VACIA: Agrega al menos un material o una herramienta.';
  end if;

  if p_trabajador_id is not null then
    if not exists (select 1 from trabajadores where id = p_trabajador_id and activo) then
      raise exception 'SOLICITANTE_NO_EXISTE: El solicitante no está en el registro de personal.';
    end if;
    v_zona := zona_de_entrega(p_trabajador_id, p_zona_id);
  else
    if nullif(btrim(p_solicitante_nombre), '') is null or nullif(btrim(p_solicitante_unidad), '') is null then
      raise exception 'SOLICITANTE_REQUERIDO: Captura nombre y unidad o campus del solicitante no registrado.';
    end if;
    if jsonb_array_length(coalesce(p_herramientas, '[]')) > 0 then
      raise exception 'HERRAMIENTA_SIN_SOLICITANTE: Las herramientas solo se prestan a personal registrado.';
    end if;
  end if;

  for v_item in select * from jsonb_array_elements(coalesce(p_materiales, '[]')) loop
    select * into v_prod from productos where id = (v_item->>'producto_id')::bigint and activo;
    if v_prod.id is null then
      raise exception 'PRODUCTO_NO_REGISTRADO: Producto no registrado.';
    end if;
    v_base := convertir_a_unidad_base(v_prod.id, (v_item->>'presentacion_id')::bigint, (v_item->>'cantidad')::numeric);
    select * into v_eval from evaluar_material(v_campus, p_trabajador_id, v_zona, v_prod.id, v_base);

    if not v_eval.stock_suficiente then
      raise exception 'STOCK_INSUFICIENTE: % — solicitado %, disponible % en el campus.',
        v_prod.nombre_estandar, v_base, v_eval.disponible;
    end if;

    if (v_eval.excede_periodicidad or v_eval.excede_limite)
       and nullif(btrim(v_item->>'motivo_excepcion'), '') is null then
      raise exception 'MOTIVO_EXCEPCION_REQUERIDO: % excede % ; captura el motivo de la excepción (se sugiere solicitar autorización).',
        v_prod.nombre_estandar,
        concat_ws(' y ',
          case when v_eval.excede_periodicidad then 'la periodicidad (última entrega ' ||
            to_char(v_eval.ultima_entrega at time zone 'America/Hermosillo', 'DD/MM/YYYY') ||
            ', faltan ' || v_eval.dias_faltantes || ' días)' end,
          case when v_eval.excede_limite then 'el límite de la zona (límite ' || v_eval.limite_cantidad ||
            ', entregado ' || v_eval.entregado_periodo || ', solicitado ' || v_base || ')' end);
    end if;
  end loop;

  for v_item in select * from jsonb_array_elements(coalesce(p_herramientas, '[]')) loop
    select a.id, a.codigo, a.estado, al.campus_id into v_act
      from activos a join ubicaciones u on u.id = a.ubicacion_id join almacenes al on al.id = u.almacen_id
     where a.id = (v_item->>'activo_id')::bigint;
    if v_act.id is null or v_act.campus_id <> v_campus then
      raise exception 'ACTIVO_NO_ENCONTRADO: Activo no encontrado.';
    end if;
    if v_act.estado = 'EN_PRESTAMO' then
      select b.solicitante_nombre, p.fecha_prevista into v_custodio, v_prevista
        from prestamos p join boletas_herramientas bh on bh.id = p.boleta_herramienta_id
        join boletas b on b.id = bh.boleta_id
       where p.activo_id = v_act.id and p.estado = 'ACTIVO';
      raise exception 'ACTIVO_PRESTADO: % está prestado a % hasta el %.', v_act.codigo, v_custodio,
        to_char(v_prevista at time zone 'America/Hermosillo', 'DD/MM/YYYY');
    elsif v_act.estado <> 'DISPONIBLE' then
      raise exception 'ACTIVO_NO_DISPONIBLE: % no está disponible (%).', v_act.codigo, v_act.estado;
    end if;
    v_dias := (v_item->>'dias_prestamo')::int;
    if v_dias is null or v_dias <= 0 then
      raise exception 'DIAS_INVALIDOS: El tiempo de préstamo debe ser mayor a cero días.';
    end if;
  end loop;
end $$;

comment on function public.validar_boleta(jsonb, jsonb, bigint, text, text, bigint, bigint) is
  'HU6 (AI-122): revisa una boleta con las mismas reglas que crear_boleta, sin guardar nada. La app la llama antes de subir las firmas.';

revoke all on function public.validar_boleta(jsonb, jsonb, bigint, text, text, bigint, bigint) from public, anon;
grant execute on function public.validar_boleta(jsonb, jsonb, bigint, text, text, bigint, bigint) to authenticated;
