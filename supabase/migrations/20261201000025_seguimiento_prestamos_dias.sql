-- =====================================================================
-- Sistema de Almacenes ITSON - Migración 25: días del seguimiento de préstamos
-- Módulo: 3 Préstamos y Herramientas. HU10.
--
-- "Próximo a vencer" es cuando queda un día o menos. La vista lo decidía con
-- 24 horas exactas, pero dias_restantes cuenta días calendario de Hermosillo:
-- un préstamo que vence mañana por la tarde salía VIGENTE con 1 día restante.
-- Ahora los dos usan días calendario. VENCIDO sigue siendo por hora exacta,
-- igual que el aviso de vencidos de validar_activo. No cambian las columnas.
-- =====================================================================

create or replace view public.vista_seguimiento_prestamos
with (security_invoker = true) as
select p.id as prestamo_id, p.folio, b.folio as boleta_folio,
       a.id as activo_id, a.codigo, a.nombre as herramienta, a.modelo, a.numero_serie,
       b.trabajador_id, b.solicitante_nombre as custodio, b.numero_solicitud,
       al.campus_id, p.dias_prestamo, p.prestado_en, p.fecha_prevista, p.estado,
       case
         when p.estado <> 'ACTIVO' then p.estado
         when now() > p.fecha_prevista then 'VENCIDO'
         when (p.fecha_prevista at time zone 'America/Hermosillo')::date
              - (now() at time zone 'America/Hermosillo')::date <= 1 then 'PROXIMO_A_VENCER'
         else 'VIGENTE'
       end as seguimiento,
       case when p.estado = 'ACTIVO' and now() <= p.fecha_prevista
            then (p.fecha_prevista at time zone 'America/Hermosillo')::date
                 - (now() at time zone 'America/Hermosillo')::date end as dias_restantes,
       case when p.estado = 'ACTIVO' and now() > p.fecha_prevista
            then greatest(0, (now() at time zone 'America/Hermosillo')::date
                 - (p.fecha_prevista at time zone 'America/Hermosillo')::date)
            else d.dias_retraso end as dias_retraso,
       d.devuelto_en, d.condicion
  from prestamos p
  join boletas_herramientas bh on bh.id = p.boleta_herramienta_id
  join boletas b on b.id = bh.boleta_id
  join activos a on a.id = p.activo_id
  join ubicaciones u on u.id = a.ubicacion_id
  join almacenes al on al.id = u.almacen_id
  left join devoluciones d on d.prestamo_id = p.id;
