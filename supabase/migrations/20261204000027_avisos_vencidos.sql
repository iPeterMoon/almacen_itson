-- =====================================================================
-- Sistema de Almacenes ITSON - Migración 27: avisos de préstamos vencidos
-- Módulo: 5 Alertas. HU10 Escenario 4.
--
-- obtener_notificaciones:
--   * Solo almacenista, supervisor y supervisor jefe reciben avisos, como dice
--     la HU ("el almacenista o el supervisor"). Antes también el ADMIN.
--   * Un aviso por préstamo y solo mientras siga vencido. Antes seguían saliendo
--     los avisos de préstamos ya devueltos o reportados, y si el aviso de ayer no
--     se leía, hoy aparecían dos del mismo préstamo. Ahora, al abrir, se cierran
--     (leida_en) los avisos de vencido que ya no aplican: los de otro día y los de
--     préstamos que ya no están vencidos o ya no son de los campus del usuario.
--     No se borra nada. Así los avisos sin leer son exactamente los que se
--     muestran, y el conteo del servidor (PATCH /notificaciones/leidas) coincide.
--   * Sigue sin repetirse el mismo día: la tabla no admite dos avisos del mismo
--     préstamo para el mismo usuario y fecha de Hermosillo, aunque se haya leído.
--
-- marcar_notificaciones_leidas(p_id): marca como leído un aviso (p_id) o todos
-- los no leídos (sin p_id), solo del usuario que la llama. Un aviso de otra
-- persona, inexistente o ya leído no se toca y cuenta 0, para no revelar si
-- existe. Devuelve cuántos se marcaron y cuántos quedan sin leer.
-- =====================================================================

create or replace function public.obtener_notificaciones()
returns setof public.notificaciones
language plpgsql security definer set search_path = public, privado as $$
declare
  r record;
  v_hoy date := (now() at time zone 'America/Hermosillo')::date;
begin
  if coalesce(mi_rol(), '') in ('ALMACENISTA', 'SUPERVISOR', 'SUPERVISOR_JEFE') then
    for r in select v.prestamo_id, v.codigo, v.herramienta, v.custodio, v.dias_retraso
               from vista_seguimiento_prestamos v
              where v.seguimiento = 'VENCIDO' and v.campus_id in (select mis_campus()) loop
      perform crear_notificacion(auth.uid(), 'PRESTAMO_VENCIDO', 'Préstamo vencido',
        r.herramienta || ' ' || r.codigo || ' con ' || r.custodio || ' · ' || r.dias_retraso || ' día(s) de retraso',
        'prestamos', r.prestamo_id);
    end loop;
  end if;

  -- Cierra los avisos de vencido que ya no aplican (ver encabezado). Para un rol
  -- sin avisos no hay ninguno de hoy, así que se cierran todos los que tuviera.
  update notificaciones n
     set leida_en = now()
   where n.usuario_id = auth.uid()
     and n.leida_en is null
     and n.tipo = 'PRESTAMO_VENCIDO'
     and not (n.fecha_aviso = v_hoy
              and coalesce(mi_rol(), '') in ('ALMACENISTA', 'SUPERVISOR', 'SUPERVISOR_JEFE')
              and exists (select 1 from vista_seguimiento_prestamos v
                           where v.prestamo_id = n.referencia_id
                             and v.seguimiento = 'VENCIDO'
                             and v.campus_id in (select mis_campus())));

  return query select * from notificaciones where usuario_id = auth.uid() and leida_en is null
                order by creado_en desc;
end $$;

comment on function public.obtener_notificaciones() is
  'HU10 E4: crea una vez al día los avisos de préstamos vencidos (almacenista y supervisores), cierra los que ya no aplican y devuelve los no leídos del usuario.';

create or replace function public.marcar_notificaciones_leidas(p_id bigint default null)
returns table (actualizadas integer, no_leidas integer)
language plpgsql security definer set search_path = public, privado as $$
declare
  v_actualizadas integer;
begin
  if mi_rol() is null then
    raise exception 'SIN_PERMISO: Necesitas una sesión activa para marcar avisos.';
  end if;

  update notificaciones
     set leida_en = now()
   where usuario_id = auth.uid()
     and leida_en is null
     and (p_id is null or id = p_id);
  get diagnostics v_actualizadas = row_count;

  return query
  select v_actualizadas,
         (select count(*)::integer from notificaciones
           where usuario_id = auth.uid() and leida_en is null);
end $$;

comment on function public.marcar_notificaciones_leidas(bigint) is
  'HU10 E4: marca como leído un aviso (p_id) o todos los no leídos del usuario. Solo los propios; devuelve marcados y restantes.';

revoke execute on function public.marcar_notificaciones_leidas(bigint) from public, anon;
grant execute on function public.marcar_notificaciones_leidas(bigint) to authenticated;
