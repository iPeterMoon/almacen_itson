-- =====================================================================
-- Sistema de Almacenes ITSON - Migración: unidad base en detalle de boleta
-- HU11 (AI-74): la exportación del historial muestra la cantidad con su
-- unidad/presentación, así que el material debe exponer la unidad base.
--
-- Misma vista que 20261123000021_importar_entregas.sql, con un campo más
-- en cada material: unidad (nombre de la unidad base del producto).
-- =====================================================================

create or replace view public.vista_detalle_boleta
with (security_invoker = true) as
select b.id                  as boleta_id,
       b.folio,
       b.campus_id,
       c.nombre              as campus,
       b.entregado_en,
       ent.nombre            as entregado_por,
       b.trabajador_id,
       b.solicitante_nombre,
       t.dependencia,
       b.solicitante_unidad  as unidad,
       b.autorizo_nombre,
       coalesce((
         select jsonb_agg(
                  jsonb_build_object(
                    'codigo',       p.codigo,
                    'concepto',     p.nombre_estandar,
                    'almacen',      coalesce(
                                      (select string_agg(distinct al.nombre, ', ' order by al.nombre)
                                         from movimientos_inventario mi
                                         join ubicaciones u  on u.id  = mi.ubicacion_id
                                         join almacenes   al on al.id = u.almacen_id
                                        where mi.boleta_material_id = bm.id
                                          and mi.tipo = 'SALIDA'),
                                      (select al.nombre from almacenes al where al.id = bm.almacen_id)),
                    'presentacion', pr.nombre,
                    'unidad',       um.nombre,
                    'cantidad',     bm.cantidad)
                  order by bm.id)
           from boletas_materiales bm
           join productos p on p.id = bm.producto_id
           join unidades_medida um on um.id = p.unidad_base_id
           left join presentaciones_producto pr on pr.id = bm.presentacion_id
          where bm.boleta_id = b.id), '[]'::jsonb) as materiales,
       coalesce((
         select jsonb_agg(
                  jsonb_build_object(
                    'codigo',       a.codigo,
                    'nombre',       a.nombre,
                    'modelo',       a.modelo,
                    'numero_serie', a.numero_serie,
                    'estado',       a.estado)
                  order by bh.id)
           from boletas_herramientas bh
           join activos a on a.id = bh.activo_id
          where bh.boleta_id = b.id), '[]'::jsonb) as herramientas
  from boletas b
  join campus c on c.id = b.campus_id
  left join trabajadores t on t.id = b.trabajador_id
  left join usuarios ent on ent.id = b.entregado_por;

comment on view public.vista_detalle_boleta is
  'HU11 (AI-70): detalle de una boleta con materiales (almacén, presentación, unidad base), herramientas (estado actual) y quién autorizó. La RLS de boletas limita a los campus del usuario.';

revoke all on public.vista_detalle_boleta from anon;
revoke insert, update, delete, truncate, references, trigger on public.vista_detalle_boleta from authenticated;
grant select on public.vista_detalle_boleta to authenticated;
