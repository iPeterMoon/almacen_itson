"""Prueba los escenarios de HU1 a HU5 contra la base local, como usuarios reales de la app."""
import json, os, subprocess, sys, time

sys.stdout.reconfigure(encoding="utf-8")
# Corre psql dentro del contenedor que levanta reiniciar.sh
CONTENEDOR = os.environ.get("CONTENEDOR_PG", "almacenes-pruebas")
PSQL = ["docker", "exec", "-i", CONTENEDOR,
        "psql", "-U", "postgres", "-d", "almacenes", "-X", "-tA", "-v", "ON_ERROR_STOP=1"]
CEN = "11111111-1111-1111-1111-111111111111"   # almacenista Centro
NAI = "22222222-2222-2222-2222-222222222222"   # almacenista Náinari
JEFE = "33333333-3333-3333-3333-333333333333"  # supervisor jefe Náinari + Centro
SUP = "44444444-4444-4444-4444-444444444444"   # supervisor Centro


def run(sql, user=None):
    pre = ""
    if user == "anon":
        pre = "set role anon;"
    elif user:
        pre = f"set role authenticated; set request.jwt.claim.sub = '{user}';"
    r = subprocess.run(PSQL + ["-c", pre + sql], capture_output=True, text=True, encoding="utf-8")
    return r.returncode == 0, (r.stdout + r.stderr).strip()


def admin(sql):
    ok, out = run(sql)
    if not ok:
        sys.exit("Fallo en preparación: " + out)
    return out


resultados = []


def caso(hu, desc, user, sql, espera="OK", contiene=None):
    ok, out = run(sql, user)
    if espera == "OK":
        paso = ok and (contiene is None or contiene in out)
    else:
        paso = (not ok) and espera in out
    resultados.append((paso, hu, desc, out.splitlines()[-1][:110] if out else ""))


# ---------- preparación (lo que haría un administrador) ----------
admin(f"""
insert into auth.users values ('{CEN}'), ('{NAI}'), ('{JEFE}');
insert into usuarios (id, nombre, rol, campus_id) values
 ('{CEN}', 'Alicia García', 'ALMACENISTA', (select id from campus where clave='CEN')),
 ('{NAI}', 'Pedro Luna', 'ALMACENISTA', (select id from campus where clave='NAI')),
 ('{JEFE}', 'Carlos Mendoza', 'SUPERVISOR_JEFE', (select id from campus where clave='NAI'));
insert into usuarios_campus_adicionales values ('{JEFE}', (select id from campus where clave='CEN'));
""")
A1 = admin("select a.id from almacenes a join campus c on c.id=a.campus_id where c.clave='CEN' and a.nombre='Almacén 1'")
A2 = admin("select a.id from almacenes a join campus c on c.id=a.campus_id where c.clave='CEN' and a.nombre='Almacén 2'")
AN = admin("select a.id from almacenes a join campus c on c.id=a.campus_id where c.clave='NAI' and a.nombre='Principal'")
LIQ, PAP = admin("select string_agg(id::text, ',' order by nombre) from categorias where nombre in ('Líquido','Papel')").split(",")
LITRO = admin("select id from unidades_medida where clave='L'")
PZA = admin("select id from unidades_medida where clave='pza'")

ins = "insert into productos (codigo, nombre_estandar, alias, unidad_base_id, categoria_id, tipo) values "

# ---------- HU1 ----------
caso("HU1 E1", "Alta con datos obligatorios", CEN,
     ins + f"('CD-123','Limpiador multiusos','Pinol',{LITRO},{LIQ},'SERVICIOS_GENERALES') returning codigo", contiene="CD-123")
caso("HU1 E2", "Alta sin alias", CEN,
     ins + f"('CD-500','Papel higiénico',null,{PZA},{PAP},'AMBOS') returning codigo", contiene="CD-500")
caso("HU1 E3", "Falta nombre estándar", CEN,
     ins + f"('CD-501',null,null,{PZA},{PAP},'AMBOS')", espera="null value")
caso("HU1 E3", "Nombre estándar vacío", CEN,
     ins + f"('CD-502','  ',null,{PZA},{PAP},'AMBOS')", espera="violates check")
caso("HU1 E4", "Código duplicado (minúsculas)", CEN,
     ins + f"('cd-123','Otro',null,{PZA},{PAP},'AMBOS')", espera="productos_codigo_uk")
caso("HU1 E4", "Nombre estándar duplicado", CEN,
     ins + f"('CD-999','LIMPIADOR MULTIUSOS',null,{PZA},{PAP},'AMBOS')", espera="productos_nombre_uk")
caso("HU1 E5", "Presentaciones con factor a unidad base", CEN,
     "insert into presentaciones_producto (producto_id, nombre, factor_a_base) select id, n, f from productos, "
     "(values ('Medio litro',0.5),('Galón',3.785)) v(n,f) where codigo='CD-123' returning nombre", contiene="Galón")
caso("HU1 E5", "Conversión: 2 galones = 7.57 L", CEN,
     "select convertir_a_unidad_base(p.id, pr.id, 2) from productos p join presentaciones_producto pr on pr.producto_id=p.id "
     "where p.codigo='CD-123' and pr.nombre='Galón'", contiene="7.57")
caso("HU1 E5", "Conversión con cantidad decimal se rechaza", CEN,
     "select convertir_a_unidad_base(p.id, pr.id, 1.5) from productos p join presentaciones_producto pr on pr.producto_id=p.id "
     "where p.codigo='CD-123' and pr.nombre='Galón'", espera="CANTIDAD_ENTERA_REQUERIDA")
caso("HU1 E6", "Producto nuevo aparece con existencia 0", CEN,
     "select existencia = 0 from buscar_productos('CD-500')", contiene="t")
caso("Seg", "Usuario sin sesión no puede dar de alta", "anon",
     ins + f"('CD-777','X',null,{PZA},{PAP},'AMBOS')", espera="row-level security")

P1 = admin("select id from productos where codigo='CD-123'")
P2 = admin("select id from productos where codigo='CD-500'")
GUAYMAS = admin("select id from unidades where nombre='Guaymas'")

# ---------- HU2 ----------
caso("HU2 E1", "Compra con proveedor nuevo genera folio ENT", CEN,
     f"select folio, existencia_ubicacion from registrar_entrada({P1},{A1},10,'COMPRA','E1F1',"
     "p_numero_factura=>'F-881', p_numero_partida=>'P-12', p_proveedor_nuevo=>'Químicos del Yaqui')",
     contiene="ENT-2026-0001|10")
caso("HU2 E1", "El proveedor quedó registrado para reusarlo", CEN,
     "select nombre from proveedores", contiene="Químicos del Yaqui")
caso("HU2 E2", "Traspaso desde Guaymas sin factura ni proveedor", CEN,
     f"select folio from registrar_entrada({P1},{A1},5,'REINGRESO_TRASPASO','E1F1',"
     f"p_tipo_origen=>'UNIDAD', p_origen_unidad_id=>{GUAYMAS})", contiene="ENT-2026-0002")
caso("HU2 E3", "Compra sin factura se rechaza", CEN,
     f"select * from registrar_entrada({P1},{A1},5,'COMPRA', p_numero_partida=>'P1', p_proveedor_nuevo=>'X')",
     espera="DATOS_COMPRA_FALTANTES")
caso("HU2 E3", "El folio rechazado no deja hueco", CEN,
     f"select folio from registrar_entrada({P1},{A2},4,'COMPRA', p_numero_factura=>'F-2',"
     "p_numero_partida=>'P-2', p_proveedor_nuevo=>'químicos del yaqui')", contiene="ENT-2026-0003")
caso("HU2 E4", "Existencia de campus = suma de ubicaciones (15 + 4)", CEN,
     f"select existencia from buscar_productos('CD-123')", contiene="19")
caso("HU2 E4", "Detalle por ubicación conserva cada cantidad", CEN,
     f"select string_agg(almacen||':'||coalesce(ubicacion,'-')||':'||cantidad, ' ' order by almacen) "
     f"from vista_existencias_por_ubicacion where producto_id={P1}", contiene="Almacén 1:E1F1:15.000 Almacén 2:-:4.000")
caso("HU2 E5", "Sin almacén se rechaza", CEN,
     f"select * from registrar_entrada({P1},null,5,'REINGRESO_TRASPASO', p_tipo_origen=>'UNIDAD', p_origen_unidad_id=>{GUAYMAS})",
     espera="ALMACEN_REQUERIDO")
caso("HU2 E6", "Cantidad 0 se rechaza", CEN,
     f"select * from registrar_entrada({P1},{A1},0,'REINGRESO_TRASPASO', p_tipo_origen=>'UNIDAD', p_origen_unidad_id=>{GUAYMAS})",
     espera="CANTIDAD_INVALIDA")
caso("HU2 E6", "Cantidad negativa se rechaza", CEN,
     f"select * from registrar_entrada({P1},{A1},-3,'REINGRESO_TRASPASO', p_tipo_origen=>'UNIDAD', p_origen_unidad_id=>{GUAYMAS})",
     espera="CANTIDAD_INVALIDA")
caso("HU2 E6", "Cantidad decimal se rechaza", CEN,
     f"select * from registrar_entrada({P1},{A1},1.5,'COMPRA', p_numero_factura=>'F-DEC', p_numero_partida=>'P-DEC', "
     "p_proveedor_nuevo=>'Proveedor Decimal')", espera="CANTIDAD_ENTERA_REQUERIDA")
caso("HU2 E7", "Producto no registrado", CEN,
     f"select * from registrar_entrada(999999,{A1},5,'REINGRESO_TRASPASO', p_tipo_origen=>'UNIDAD', p_origen_unidad_id=>{GUAYMAS})",
     espera="PRODUCTO_NO_REGISTRADO")
caso("Seg", "Almacenista de Centro no registra en almacén de Náinari", CEN,
     f"select * from registrar_entrada({P1},{AN},5,'REINGRESO_TRASPASO', p_tipo_origen=>'UNIDAD', p_origen_unidad_id=>{GUAYMAS})",
     espera="SIN_PERMISO")
caso("Seg", "La app no puede escribir existencias directo", CEN,
     f"update existencias set cantidad = 1000", espera="permission denied")
caso("Seg", "La app no puede borrar movimientos", CEN,
     "delete from movimientos_inventario", espera="permission denied")
caso("Seg", "La app no puede generar folios por su cuenta", CEN,
     "select siguiente_folio('ENT')", espera="permission denied")

# Náinari también recibe del mismo producto
caso("HU2", "Entrada en Náinari", NAI,
     f"select folio from registrar_entrada({P1},{AN},7,'COMPRA', p_numero_factura=>'F-9',"
     "p_numero_partida=>'P-9', p_proveedor_nuevo=>'Distribuidora Sonora')", contiene="ENT-2026-0004")

# ---------- HU3 ----------
caso("HU3 E1", "Búsqueda por alias 'pinol' muestra solo Centro (19)", CEN,
     "select codigo||'|'||existencia from buscar_productos('pinol')", contiene="CD-123|19")
caso("HU3 E1", "Náinari ve solo su existencia (7)", NAI,
     "select existencia = 7 from buscar_productos('pinol')", contiene="t")
caso("HU3 E1", "Náinari no ve ubicaciones de Centro", NAI,
     f"select count(*) from vista_existencias_por_ubicacion where producto_id={P1}", contiene="1")
caso("HU3 E1", "Supervisor jefe ve ambos campus (26)", JEFE,
     "select existencia from buscar_productos('CD-123')", contiene="26")
caso("HU3 E3", "Sin coincidencias", CEN,
     "select count(*) from buscar_productos('zzzz')", contiene="0")
caso("HU3 E4", "Filtro Mantenimiento incluye productos 'AMBOS'", CEN,
     "select string_agg(codigo, ',') from buscar_productos(p_tipo=>'MANTENIMIENTO')", contiene="CD-500")
caso("HU3 E4", "Filtro Mantenimiento excluye solo Servicios Generales", CEN,
     "select count(*) filter (where codigo='CD-123') = 0 and count(*) > 0 from buscar_productos(p_tipo=>'MANTENIMIENTO')", contiene="t")
caso("HU3 E4", "Filtro por almacén 2", CEN,
     f"select codigo||'|'||existencia from buscar_productos(p_almacen_id=>{A2})", contiene="CD-123|4")
caso("HU3 E5", "Detalle con fecha de última entrada", CEN,
     "select ultima_entrada is not null from buscar_productos('CD-123')", contiene="t")

# ---------- HU6 (AI-30): búsqueda de materiales que se pueden entregar ----------
# CD-001 no tiene entradas y por nombre queda antes que CD-123: sirve para ver que el
# filtro de existencia se aplica antes del límite.
caso("HU6 Bus", "Alta de un producto sin existencia para la búsqueda", CEN,
     ins + f"('CD-001','Aromatizante ambiental',null,{LITRO},{LIQ},'SERVICIOS_GENERALES') returning codigo",
     contiene="CD-001")
caso("HU6 Bus", "Sin el parámetro nuevo devuelve todos, también los de existencia 0", CEN,
     "select string_agg(codigo||'|'||existencia, ',' order by codigo) from buscar_productos()",
     contiene="CD-001|0,CD-123|19.000,CD-500|0")
caso("HU6 Bus", "Con p_solo_con_existencia=false se comporta igual", CEN,
     "select count(*) = 3 from buscar_productos(p_solo_con_existencia=>false)", contiene="t")
caso("HU6 Bus", "Solo con existencia oculta los de existencia 0", CEN,
     "select string_agg(codigo, ',') = 'CD-123' from buscar_productos(p_solo_con_existencia=>true)", contiene="t")
caso("HU6 Bus", "Solo con existencia y sin coincidencias en stock", CEN,
     "select count(*) from buscar_productos('CD-500', p_solo_con_existencia=>true)", contiene="0")
caso("HU6 Bus", "Solo con existencia busca por alias", CEN,
     "select codigo||'|'||existencia from buscar_productos('pinol', p_solo_con_existencia=>true)", contiene="CD-123|19")
caso("HU6 Bus", "Sin filtro, el primero de la página es el de existencia 0", CEN,
     "select codigo from buscar_productos(p_limite=>1)", contiene="CD-001")
caso("HU6 Bus", "El filtro de existencia se aplica antes del límite", CEN,
     "select string_agg(codigo, ',') = 'CD-123' from buscar_productos(p_limite=>1, p_solo_con_existencia=>true)",
     contiene="t")
caso("HU6 Bus", "Náinari ve el producto con su propia existencia (7)", NAI,
     "select codigo||'|'||existencia from buscar_productos(p_solo_con_existencia=>true)", contiene="CD-123|7")
caso("HU6 Bus", "Supervisor jefe suma la existencia de sus campus (26)", JEFE,
     "select codigo||'|'||existencia from buscar_productos(p_solo_con_existencia=>true)", contiene="CD-123|26")
caso("Seg", "Sin sesión no se usa la búsqueda", "anon",
     "select * from buscar_productos(p_solo_con_existencia=>true)", espera="permission denied")

# ---------- HU6 (AI-62): filtro "Más comunes" ----------
# Ningún producto está marcado todavía. Se marcan CD-123 (con existencia) y luego
# CD-500 (sin existencia) para ver el filtro solo y combinado con la existencia.
caso("HU6 Fil", "Sin el parámetro nuevo devuelve todos (3)", CEN,
     "select count(*) = 3 from buscar_productos()", contiene="t")
caso("HU6 Fil", "Sin productos marcados, 'Más comunes' no devuelve nada", CEN,
     "select count(*) from buscar_productos(p_solo_mas_comunes=>true)", contiene="0")
admin("update productos set mas_comunes = true where codigo = 'CD-123'")
caso("HU6 Fil", "'Más comunes' devuelve solo los marcados", CEN,
     "select string_agg(codigo, ',') = 'CD-123' from buscar_productos(p_solo_mas_comunes=>true)", contiene="t")
caso("HU6 Fil", "Con p_solo_mas_comunes=false se comporta igual (3)", CEN,
     "select count(*) = 3 from buscar_productos(p_solo_mas_comunes=>false)", contiene="t")
admin("update productos set mas_comunes = true where codigo = 'CD-500'")
caso("HU6 Fil", "Los marcados salen primero, ordenados por nombre", CEN,
     "select string_agg(codigo, ',') from buscar_productos(p_solo_mas_comunes=>true)", contiene="CD-123,CD-500")
caso("HU6 Fil", "'Más comunes' con existencia oculta los marcados en 0", CEN,
     "select string_agg(codigo, ',') = 'CD-123' from "
     "buscar_productos(p_solo_mas_comunes=>true, p_solo_con_existencia=>true)", contiene="t")
caso("HU6 Fil", "'Más comunes' se combina con el texto", CEN,
     "select string_agg(codigo, ',') = 'CD-500' from buscar_productos('papel', p_solo_mas_comunes=>true)",
     contiene="t")
caso("HU6 Fil", "'Más comunes' se combina con categoría", CEN,
     f"select string_agg(codigo, ',') = 'CD-500' from buscar_productos(p_categoria_id=>{PAP}, p_solo_mas_comunes=>true)",
     contiene="t")
caso("HU6 Fil", "Sin texto y sin filtros lista todo con existencia", CEN,
     "select string_agg(codigo, ',') = 'CD-123' from buscar_productos(p_solo_con_existencia=>true)", contiene="t")
caso("Seg", "Sin sesión no se usa el filtro de más comunes", "anon",
     "select * from buscar_productos(p_solo_mas_comunes=>true)", espera="permission denied")

# ---------- HU6 (AI-63): total de resultados para paginar ----------
# En este punto hay 3 productos (CD-001, CD-123, CD-500); solo CD-123 tiene existencia.
caso("HU6 Pag", "El total no depende del límite: 3 con límite 1", CEN,
     "select count(*)||'|'||min(total_resultados) from buscar_productos(p_limite=>1)", contiene="1|3")
caso("HU6 Pag", "Cada fila de la página trae el mismo total", CEN,
     "select count(distinct total_resultados)||'|'||min(total_resultados) from buscar_productos()", contiene="1|3")
caso("HU6 Pag", "La página 2 conserva el total", CEN,
     "select codigo||'|'||total_resultados from buscar_productos(p_limite=>1, p_desplazar=>1)", contiene="|3")
caso("HU6 Pag", "La página 2 trae el siguiente producto, no el primero", CEN,
     "select (select codigo from buscar_productos(p_limite=>1)) <> "
     "(select codigo from buscar_productos(p_limite=>1, p_desplazar=>1))", contiene="t")
caso("HU6 Pag", "El total respeta el filtro de existencia (1)", CEN,
     "select total_resultados from buscar_productos(p_solo_con_existencia=>true)", contiene="1")
caso("HU6 Pag", "El total respeta el texto (papel: 1)", CEN,
     "select total_resultados from buscar_productos('papel')", contiene="1")
caso("HU6 Pag", "El total respeta 'Más comunes' (2)", CEN,
     "select min(total_resultados)||'|'||count(*) from buscar_productos(p_solo_mas_comunes=>true)", contiene="2|2")
caso("HU6 Pag", "Una página fuera de rango no trae filas", CEN,
     "select count(*) from buscar_productos(p_limite=>8, p_desplazar=>8)", contiene="0")
caso("HU6 Pag", "Náinari cuenta solo lo que tiene existencia en su campus (1)", NAI,
     "select total_resultados from buscar_productos(p_solo_con_existencia=>true)", contiene="1")

# ---------- Personal, zona y supervisor (mínimo Épica 5) ----------
admin(f"""
insert into auth.users values ('{SUP}');
insert into usuarios (id, nombre, rol, campus_id) values
 ('{SUP}', 'Patricia Ibarra', 'SUPERVISOR', (select id from campus where clave='CEN'));
insert into trabajadores (nombre, tipo, compania, dependencia, campus_id) values
 ('Juan Pérez Soto', 'ITSON', null, 'SERVICIOS_GENERALES', (select id from campus where clave='CEN')),
 ('María Sánchez', 'COMPANIA', 'Maxi Servicios', 'SERVICIOS_GENERALES', (select id from campus where clave='CEN'));
insert into zonas (campus_id, nombre, edificio, piso, num_banos)
 select id, 'Edificio 1800 - Planta baja', '1800', 'Planta baja', 4 from campus where clave='CEN';
insert into trabajadores_zonas select p.id, z.id from trabajadores p, zonas z;
insert into limites_material_zona select z.id, {P1}, 3, 5 from zonas z;
""")
JUAN = admin("select id from trabajadores where nombre='Juan Pérez Soto'")
MARIA = admin("select id from trabajadores where nombre='María Sánchez'")
CEN_ID = admin("select id from campus where clave='CEN'")
NAI_ID = admin("select id from campus where clave='NAI'")
# La app sube las firmas al bucket antes de llamar las funciones
admin("insert into storage.objects (bucket_id, name) select 'firmas', c || '/' || f from (values ('"
      + CEN_ID + "'), ('" + NAI_ID + "')) v(c), (values ('r.png'), ('e.png'), ('t.png'), ('a.png')) w(f)")
FIRMAS = f"p_firma_recibe=>'{CEN_ID}/r.png', p_firma_entrega=>'{CEN_ID}/e.png'"

# ---------- HU4 (boleta real: 2 L entregados a Juan) ----------
caso("HU6 E1", "Entrega a Juan de 2 L con firmas", CEN,
     f"select estado||'|'||folio from crear_boleta(p_materiales=>'[{{\"producto_id\":{P1},\"cantidad\":2}}]', "
     f"p_trabajador_id=>{JUAN}, {FIRMAS})", contiene="ENTREGADA|BOL-2026-0001")
BM = admin("select id from boletas_materiales limit 1")
caso("HU4 E2", "Reingresar 5 cuando se entregaron 2", CEN,
     f"select * from registrar_reingreso({BM},{A1},5,'E1F1')", espera="REINGRESO_EXCEDE")
caso("HU4 E1", "Reingreso válido de 1 L con folio REI", CEN,
     f"select folio||'|'||existencia_ubicacion from registrar_reingreso({BM},{A1},1,'E1F1')", contiene="REI-2026-0001|14")
caso("HU4 E1", "Reingreso queda ligado a la boleta", CEN,
     f"select b.folio from entradas e join boletas_materiales m on m.id=e.boleta_material_id "
     "join boletas b on b.id=m.boleta_id where e.folio='REI-2026-0001'", contiene="BOL-2026-0001")
caso("HU4 E2", "Segundo reingreso de 2 unidades rebasa lo pendiente (1)", CEN,
     f"select * from registrar_reingreso({BM},{A1},2)", espera="REINGRESO_EXCEDE")
caso("HU4", "Reingreso con cantidad decimal se rechaza", CEN,
     f"select * from registrar_reingreso({BM},{A1},1.5)", espera="CANTIDAD_ENTERA_REQUERIDA")
caso("Seg", "Náinari no reingresa una boleta de Centro", NAI,
     f"select * from registrar_reingreso({BM},{AN},1)", espera="CAMPUS_DISTINTO")
caso("HU3 E5", "Detalle con fecha de última salida", CEN,
     "select ultima_salida is not null from buscar_productos('CD-123')", contiene="t")

# ---------- HU5 ----------
caso("HU5 E2", "Ajuste sin motivo se rechaza", CEN,
     f"select * from registrar_ajuste({P1},{A1},12,'  ','E1F1')", espera="MOTIVO_REQUERIDO")
caso("HU5 E1", "Ajuste a 12 por conteo físico (diferencia -2)", CEN,
     f"select folio||'|'||diferencia from registrar_ajuste({P1},{A1},12,'Conteo físico mensual','E1F1')",
     contiene="AJU-2026-0001|-2")
caso("HU5 E1", "Ajuste visible en historial general", CEN,
     "select tipo||'|'||cantidad||'|'||existencia_resultante||'|'||motivo_ajuste||'|'||registrado_por "
     "from vista_historial_movimientos where folio='AJU-2026-0001'", contiene="AJUSTE|-2.000|12.000|Conteo físico mensual|Alicia García")
caso("HU5", "Ajuste sin diferencia se rechaza", CEN,
     f"select * from registrar_ajuste({P1},{A1},12,'Recuento','E1F1')", espera="SIN_DIFERENCIA")
caso("HU5", "Ajuste a cantidad negativa se rechaza", CEN,
     f"select * from registrar_ajuste({P1},{A1},-1,'Error','E1F1')", espera="CANTIDAD_INVALIDA")
# ---------- HU6: periodicidad, límite de zona y sugerencia de autorización ----------
def boleta(materiales, extra=""):
    return f"select estado||'|'||folio from crear_boleta(p_materiales=>'{materiales}'{extra})"

m1 = f'[{{"producto_id":{P1},"cantidad":1}}]'
m1_motivo = f'[{{"producto_id":{P1},"cantidad":1,"motivo_excepcion":"Derrame en baños"}}]'

caso("HU6 E8", "Validación muestra periodicidad no cumplida (faltan 5 días)", CEN,
     f"select excede_periodicidad||'|'||dias_faltantes||'|'||(ultima_entrega is not null) "
     f"from validar_material({P1}, 1, p_trabajador_id=>{JUAN})", contiene="true|5|true")
caso("HU6 E8", "Sin motivo no se puede entregar antes de tiempo", CEN,
     boleta(m1, f", p_trabajador_id=>{JUAN}, {FIRMAS}"), espera="MOTIVO_EXCEPCION_REQUERIDO")
caso("HU6 Val", "La validación de la boleta también exige el motivo", CEN,
     f"select validar_boleta(p_materiales=>'{m1}', p_trabajador_id=>{JUAN})", espera="MOTIVO_EXCEPCION_REQUERIDO")
caso("HU6 Val", "Con motivo la boleta es válida", CEN,
     f"select 'VALIDA' from validar_boleta(p_materiales=>'{m1_motivo}', p_trabajador_id=>{JUAN})", contiene="VALIDA")
caso("HU6 E8", "Con motivo se entrega de inmediato y devuelve la alerta", CEN,
     f"select estado||'|'||folio||'|'||coalesce(alertas->0->>'excede_periodicidad','') "
     f"from crear_boleta(p_materiales=>'{m1_motivo}', p_trabajador_id=>{JUAN}, {FIRMAS})",
     contiene="ENTREGADA|BOL-2026-0002|true")
caso("HU6 E8", "Descuenta existencia en el acto (12 a 11 en E1F1)", CEN,
     f"select cantidad from vista_existencias_por_ubicacion where producto_id={P1} and ubicacion='E1F1'", contiene="11.000")
caso("HU6 E8", "No se generan avisos de autorización", CEN,
     "select count(*) from notificaciones where tipo like 'AUTORIZACION%'", contiene="0")
caso("Estructura", "No existe la tabla autorizaciones", CEN,
     "select coalesce(to_regclass('public.autorizaciones')::text,'NO_EXISTE')", contiene="NO_EXISTE")
caso("Estructura", "No existen las RPC de autorización ni de entrega en dos pasos", CEN,
     "select coalesce(to_regprocedure('public.resolver_autorizacion(bigint,boolean,text)')::text,'NO_EXISTE')"
     "||'|'||coalesce(to_regprocedure('public.confirmar_entrega(bigint,text,text)')::text,'NO_EXISTE')",
     contiene="NO_EXISTE|NO_EXISTE")
caso("HU6 E1", "Las firmas siguen siendo obligatorias", CEN,
     f"select * from crear_boleta(p_materiales=>'{m1}', p_trabajador_id=>{JUAN}, "
     f"p_firma_recibe=>'', p_firma_entrega=>'{CEN_ID}/e.png')", espera="FIRMAS_REQUERIDAS")

# Pasan 6 días desde las entregas de Juan
admin("update boletas set entregado_en = entregado_en - interval '6 days' where trabajador_id is not null")
caso("HU6 E9", "Periodicidad cumplida (hace 6 días, intervalo 5)", CEN,
     f"select excede_periodicidad||'|'||excede_limite from validar_material({P1}, 1, p_trabajador_id=>{JUAN})",
     contiene="false|false")
caso("HU6 E9", "María nunca lo ha recibido: sin restricción", CEN,
     f"select excede_periodicidad::text from validar_material({P1}, 1, p_trabajador_id=>{MARIA})", contiene="false")
caso("HU6 E1", "Entrega a Juan de 2 L", CEN,
     boleta(f'[{{"producto_id":{P1},"cantidad":2}}]', f", p_trabajador_id=>{JUAN}, {FIRMAS}"), contiene="ENTREGADA")
caso("HU6 E10", "Límite de zona: 3 L cada 5 días, ya van 2, María pide 2", CEN,
     f"select excede_limite||'|'||limite_cantidad||'|'||entregado_periodo "
     f"from validar_material({P1}, 2, p_trabajador_id=>{MARIA})", contiene="true|3.000|2.000")
caso("HU6 E10", "Excede límite sin motivo se rechaza", CEN,
     boleta(f'[{{"producto_id":{P1},"cantidad":2}}]', f", p_trabajador_id=>{MARIA}, {FIRMAS}"), espera="MOTIVO_EXCEPCION_REQUERIDO")
caso("HU6 E10", "Con motivo se entrega de inmediato, sin supervisor en el sistema", CEN,
     boleta(f'[{{"producto_id":{P1},"cantidad":2,"motivo_excepcion":"Evento en el edificio"}}]',
            f", p_trabajador_id=>{MARIA}, p_autorizo_nombre=>'Supervisor externo', {FIRMAS}"),
     contiene="ENTREGADA|BOL-")
caso("HU6 E10", "Guarda el motivo y el nombre libre de quien autorizó", CEN,
     "select m.motivo_excepcion||'|'||b.autorizo_nombre from boletas_materiales m "
     "join boletas b on b.id=m.boleta_id where m.motivo_excepcion='Evento en el edificio'",
     contiene="Evento en el edificio|Supervisor externo")
caso("Seg", "No hay boletas pendientes ni rechazadas", CEN,
     "select count(*) from boletas where estado<>'ENTREGADA'", contiene="0")

caso("HU6 E2", "Solicitante sin registro con nombre y unidad", CEN,
     boleta(f'[{{"producto_id":{P1},"cantidad":1,"comentario":"Para limpieza de oficina"}}]',
            f", p_solicitante_nombre=>'Rosa Molina', p_solicitante_unidad=>'Navojoa', p_numero_solicitud=>'OT-9981', {FIRMAS}"),
     contiene="ENTREGADA")
caso("HU6 E3/E5", "Guarda número de solicitud y comentario", CEN,
     "select b.numero_solicitud||'|'||m.comentario from boletas b join boletas_materiales m on m.boleta_id=b.id "
     "where b.solicitante_nombre='Rosa Molina'", contiene="OT-9981|Para limpieza de oficina")
caso("HU6 E2", "Sin registro y sin unidad se rechaza", CEN,
     boleta(m1, f", p_solicitante_nombre=>'Rosa Molina', {FIRMAS}"), espera="SOLICITANTE_REQUERIDO")
caso("HU6 E6", "Existencia insuficiente", CEN,
     boleta(f'[{{"producto_id":{P1},"cantidad":1000}}]', f", p_solicitante_nombre=>'X', p_solicitante_unidad=>'Y', {FIRMAS}"),
     espera="STOCK_INSUFICIENTE")
caso("HU6 E7", "Cantidad cero", CEN,
     boleta(f'[{{"producto_id":{P1},"cantidad":0}}]', f", p_solicitante_nombre=>'X', p_solicitante_unidad=>'Y', {FIRMAS}"),
     espera="CANTIDAD_INVALIDA")
caso("HU6 E7", "Cantidad decimal se rechaza", CEN,
     boleta(f'[{{"producto_id":{P1},"cantidad":1.5}}]', f", p_solicitante_nombre=>'X', p_solicitante_unidad=>'Y', {FIRMAS}"),
     espera="CANTIDAD_ENTERA_REQUERIDA")
caso("HU6", "Validación con cantidad decimal se rechaza", CEN,
     f"select * from validar_material({P1}, 1.5)", espera="CANTIDAD_ENTERA_REQUERIDA")
caso("HU6 E7", "Entrega en presentación: 2 medios litros = 1 L", CEN,
     f"select 1 from crear_boleta(p_materiales=>('[{{\"producto_id\":{P1},\"cantidad\":2,"
     f"\"presentacion_id\":'||(select id from presentaciones_producto where nombre='Medio litro')||'}}]')::jsonb, "
     f"p_solicitante_nombre=>'Ana', p_solicitante_unidad=>'Centro', {FIRMAS}); "
     "select m.cantidad||'|'||m.cantidad_base from boletas_materiales m join boletas b on b.id=m.boleta_id "
     "where b.solicitante_nombre='Ana'", contiene="2.000|1.000")
caso("HU6", "Boleta vacía", CEN, boleta('[]', f", p_trabajador_id=>{JUAN}, {FIRMAS}"), espera="BOLETA_VACIA")
caso("Seg", "Náinari no ve boletas de Centro", NAI, "select count(*) from boletas", contiene="0")
caso("Seg", "La app no puede crear boletas directo", CEN,
     "insert into boletas (folio, campus_id, solicitante_nombre, estado) values ('X', 1, 'X', 'ENTREGADA')",
     espera="permission denied")

# ---------- HU7: activos ----------
def activo(cod, nombre, modelo, serie, alm=A1, user=CEN):
    return f"select estado from registrar_activo('{cod}','{nombre}','{modelo}','{serie}',{alm},'Anaquel 2','Bosch',2500)"
caso("HU7 E1", "Registro de activo queda Disponible", CEN, activo('ACT-104','Rotomartillo','GBH 2-28','BSH-987654321'), contiene="DISPONIBLE")
caso("HU7 E2", "Código duplicado (minúsculas)", CEN, activo('act-104','Otro','X','Y'), espera="ACTIVO_DUPLICADO")
caso("HU7 E3", "Sin modelo ni serie", CEN,
     f"select * from registrar_activo('ACT-999','Taladro','','',{A1})", espera="CAMPOS_REQUERIDOS")
caso("HU7", "Otros activos", CEN, activo('ACT-200','Taladro','DCF887','DCF887D2') + "; " + activo('ACT-300','Esmeriladora','DWE4020','DW-55'),
     contiene="DISPONIBLE")
caso("Seg", "Náinari registra su propio activo", NAI, activo('ACT-N01','Escalera','C-2224','LOTE-1', alm=AN), contiene="DISPONIBLE")
caso("Seg", "La app no puede cambiar el estado directo", CEN,
     "update activos set estado='DISPONIBLE'", espera="permission denied")

ACT104 = admin("select id from activos where codigo='ACT-104'")
ACT200 = admin("select id from activos where codigo='ACT-200'")
ACT300 = admin("select id from activos where codigo='ACT-300'")
admin(f"""
set request.jwt.claim.sub = '{CEN}';
insert into productos (codigo, nombre_estandar, unidad_base_id, categoria_id, tipo, creado_por)
values ('CD-700', 'Guantes de nitrilo', {PZA}, {PAP}, 'MANTENIMIENTO', '{CEN}');
""")
P3 = admin("select id from productos where codigo='CD-700'")
run(f"select * from registrar_entrada({P3},{A1},10,'REINGRESO_TRASPASO', p_tipo_origen=>'UNIDAD', p_origen_unidad_id=>{GUAYMAS})", CEN)

# ---------- HU8: préstamos ----------
def prestamo(personal, activo_id, dias, materiales='[]', extra=""):
    return (f"select estado||'|'||alertas::text from crear_boleta(p_materiales=>'{materiales}', "
            f"p_herramientas=>'[{{\"activo_id\":{activo_id},\"dias_prestamo\":{dias}}}]', "
            f"p_trabajador_id=>{personal}, {FIRMAS}{extra})")
caso("HU8 E1/E6", "Boleta combinada: guantes + rotomartillo 3 días", CEN,
     prestamo(JUAN, ACT104, 3, f'[{{"producto_id":{P3},"cantidad":2}}]', ", p_numero_solicitud=>'OT-9981'"),
     contiene="ENTREGADA|[]")
caso("HU8 E1", "Préstamo abierto: folio PRE, vigente, 3 días restantes", CEN,
     "select folio||'|'||seguimiento||'|'||dias_restantes||'|'||custodio from vista_seguimiento_prestamos where codigo='ACT-104'",
     contiene="PRE-2026-0001|VIGENTE|3|Juan Pérez Soto")
caso("HU8 E1", "Activo pasa a En préstamo y material se descuenta", CEN,
     f"select a.estado||'|'||(select existencia from buscar_productos('CD-700')) from activos a where a.id={ACT104}",
     contiene="EN_PRESTAMO|8")
caso("HU8 E2", "Herramienta ya prestada indica custodio", CEN, prestamo(MARIA, ACT104, 2), espera="prestado a Juan Pérez Soto")
caso("HU8 E3", "A reparación (cambio manual con motivo)", CEN,
     f"select cambiar_estado_activo({ACT300}, 'EN_REPARACION', 'Disco dañado')", contiene="EN_REPARACION")
caso("HU8 E3", "Herramienta en reparación no se presta", CEN, prestamo(MARIA, ACT300, 2), espera="ACTIVO_NO_DISPONIBLE")
caso("HU8 E4", "Código no registrado", CEN, "select * from validar_activo('NO-EXISTE')", espera="ACTIVO_NO_ENCONTRADO")
caso("Seg", "Centro no encuentra activos de Náinari", CEN, "select * from validar_activo('ACT-N01')", espera="ACTIVO_NO_ENCONTRADO")

# validar_activo (AI-84): lo que responde según el estado del activo.
def validar(codigo):
    return ("select codigo||'|'||estado||'|'||coalesce(custodio_actual, 'sin custodio')||'|'||"
            f"coalesce(to_char(fecha_prevista, 'YYYY-MM-DD'), 'sin fecha') from validar_activo('{codigo}')")
caso("HU8 Val", "Disponible: sus datos sin custodio ni fecha prevista", CEN,
     validar('ACT-200'), contiene="ACT-200|DISPONIBLE|sin custodio|sin fecha")
caso("HU8 Val", "Prestado: custodio y fecha prevista (hoy + 3 días)", CEN,
     validar('ACT-104'),
     contiene="ACT-104|EN_PRESTAMO|Juan Pérez Soto|" + admin("select to_char(now() + interval '3 days', 'YYYY-MM-DD')"))
caso("HU8 Val", "En reparación: devuelve su estado, sin custodio", CEN,
     validar('ACT-300'), contiene="ACT-300|EN_REPARACION|sin custodio|sin fecha")
caso("HU8 Val", "De baja: devuelve su estado, sin custodio", CEN,
     f"select cambiar_estado_activo({ACT300}, 'DE_BAJA', 'Motor quemado'); " + validar('ACT-300'),
     contiene="ACT-300|DE_BAJA|sin custodio|sin fecha")
caso("HU8", "Solo personal registrado recibe herramientas", CEN,
     f"select * from crear_boleta(p_herramientas=>'[{{\"activo_id\":{ACT200},\"dias_prestamo\":1}}]', "
     f"p_solicitante_nombre=>'X', p_solicitante_unidad=>'Y', {FIRMAS})", espera="HERRAMIENTA_SIN_SOLICITANTE")

# validar_boleta (AI-122): mismas reglas que crear_boleta, sin guardar nada.
def validar_boleta(materiales='[]', herramientas='[]', quien=f"p_trabajador_id=>{MARIA}"):
    return (f"select 'VALIDA' from validar_boleta(p_materiales=>'{materiales}', "
            f"p_herramientas=>'{herramientas}', {quien})")
def herramienta(activo_id, dias=1):
    return f'[{{"activo_id":{activo_id},"dias_prestamo":{dias}}}]'
GUANTES = f'[{{"producto_id":{P3},"cantidad":2}}]'
SIN_REGISTRO = "p_solicitante_nombre=>'X', p_solicitante_unidad=>'Y'"
CUENTAS = ("select (select count(*) from boletas)||'|'||(select count(*) from prestamos)||'|'||"
           "(select count(*) from movimientos_inventario)||'|'||(select sum(ultimo) from folios_consecutivos)")
antes = admin(CUENTAS)
caso("HU6 Val", "Boleta válida con material y herramienta", CEN,
     validar_boleta(GUANTES, herramienta(ACT200)), contiene="VALIDA")
caso("HU6 Val", "Boleta válida de alguien sin registro", CEN,
     validar_boleta(GUANTES, quien=SIN_REGISTRO), contiene="VALIDA")
caso("HU6 Val", "Boleta vacía", CEN, validar_boleta(), espera="BOLETA_VACIA")
caso("HU6 Val", "Solicitante inexistente", CEN,
     validar_boleta(GUANTES, quien="p_trabajador_id=>0"), espera="SOLICITANTE_NO_EXISTE")
caso("HU6 Val", "Sin registro y sin unidad", CEN,
     validar_boleta(GUANTES, quien="p_solicitante_nombre=>'X'"), espera="SOLICITANTE_REQUERIDO")
caso("HU6 Val", "Herramienta a alguien sin registro", CEN,
     validar_boleta(herramientas=herramienta(ACT200), quien=SIN_REGISTRO), espera="HERRAMIENTA_SIN_SOLICITANTE")
caso("HU6 Val", "Producto inexistente", CEN,
     validar_boleta('[{"producto_id":0,"cantidad":1}]'), espera="PRODUCTO_NO_REGISTRADO")
caso("HU6 Val", "Cantidad decimal", CEN,
     validar_boleta(f'[{{"producto_id":{P3},"cantidad":1.5}}]'), espera="CANTIDAD_ENTERA_REQUERIDA")
caso("HU6 Val", "Existencia insuficiente", CEN,
     validar_boleta(f'[{{"producto_id":{P3},"cantidad":9999}}]'), espera="STOCK_INSUFICIENTE")
caso("HU6 Val", "Herramienta de otro campus", CEN,
     validar_boleta(herramientas=herramienta(admin("select id from activos where codigo='ACT-N01'"))),
     espera="ACTIVO_NO_ENCONTRADO")
caso("HU6 Val", "Herramienta prestada", CEN,
     validar_boleta(herramientas=herramienta(ACT104)), espera="ACTIVO_PRESTADO")
caso("HU6 Val", "Herramienta de baja", CEN,
     validar_boleta(herramientas=herramienta(ACT300)), espera="ACTIVO_NO_DISPONIBLE")
caso("HU6 Val", "Cero días de préstamo", CEN,
     validar_boleta(herramientas=herramienta(ACT200, 0)), espera="DIAS_INVALIDOS")
caso("Seg", "Sin sesión no se puede validar una boleta", "anon",
     validar_boleta(GUANTES, quien=SIN_REGISTRO), espera="permission denied")
caso("HU6 Val", "Validar no guarda boletas, préstamos, movimientos ni folios", None, CUENTAS, contiene=antes)

# El préstamo de Juan vence: se prestó hace 5 días por 3
admin(f"update prestamos set prestado_en = now() - interval '5 days', fecha_prevista = now() - interval '2 days' "
      f"where activo_id = {ACT104}")
caso("HU8 E5", "Validación advierte que el solicitante tiene un vencido", CEN,
     f"select solicitante_con_vencido from validar_activo('ACT-200', {JUAN})", contiene="t")
# Juan ya tiene un vencido, pero sin indicar el trabajador no se revisa a nadie.
caso("HU8 Val", "Sin trabajador no advierte vencidos", CEN,
     "select codigo||'|'||solicitante_con_vencido from validar_activo('ACT-200')", contiene="ACT-200|false")
caso("HU8 Val", "Encuentra el código en minúsculas y con espacios", CEN,
     "select codigo||'|'||estado from validar_activo('  act-200  ')", contiene="ACT-200|DISPONIBLE")
caso("HU8 E5", "Se presta con advertencia registrada (1 día)", CEN,
     prestamo(JUAN, ACT200, 1), contiene='"solicitante_con_vencido": true')

# Varios activos con el mismo nombre: se prestan; la app solo avisa con los
# préstamos abiertos del trabajador (POST /activos/validar los lee de la vista).
caso("HU8", "Otros tres taladros", CEN,
     activo('ACT-201', 'Taladro', 'DCD771', 'DCD771-1') + "; " + activo('ACT-202', 'Taladro', 'DCD771', 'DCD771-2')
     + "; " + activo('ACT-203', 'Taladro', 'DCD771', 'DCD771-3'),
     contiene="DISPONIBLE")
ACT201 = admin("select id from activos where codigo='ACT-201'")
ACT202 = admin("select id from activos where codigo='ACT-202'")
ACT203 = admin("select id from activos where codigo='ACT-203'")
caso("HU8", "La vista lista los préstamos abiertos de Juan con su seguimiento", CEN,
     f"select string_agg(codigo||':'||seguimiento, ',' order by fecha_prevista) from vista_seguimiento_prestamos "
     f"where trabajador_id={JUAN} and estado='ACTIVO'", contiene="ACT-104:VENCIDO,ACT-200:PROXIMO_A_VENCER")
caso("HU8", "Un taladro con el mismo nombre que el que ya tiene sigue prestable", CEN,
     f"select estado from validar_activo('ACT-201', {JUAN})", contiene="DISPONIBLE")
caso("HU8", "Se presta otro taladro a quien ya tiene uno", CEN,
     prestamo(JUAN, ACT201, 2), contiene="ENTREGADA")
caso("HU8", "Dos taladros en la misma boleta", CEN,
     f"select estado from crear_boleta(p_herramientas=>'[{{\"activo_id\":{ACT202},\"dias_prestamo\":2}},"
     f"{{\"activo_id\":{ACT203},\"dias_prestamo\":2}}]', p_trabajador_id=>{MARIA}, {FIRMAS})",
     contiene="ENTREGADA")
caso("HU8", "María queda con dos préstamos abiertos de taladro", CEN,
     f"select count(*) from vista_seguimiento_prestamos where trabajador_id={MARIA} and estado='ACTIVO' "
     f"and herramienta='Taladro'", contiene="2")

# ---------- HU10: seguimiento ----------
caso("HU10 E1", "Vencido con 2 días de retraso", CEN,
     "select seguimiento||'|'||dias_retraso from vista_seguimiento_prestamos where codigo='ACT-104'", contiene="VENCIDO|2")
caso("HU10 E3", "Préstamo de 1 día está próximo a vencer", CEN,
     "select seguimiento from vista_seguimiento_prestamos where codigo='ACT-200'", contiene="PROXIMO_A_VENCER")
caso("HU10 E4", "Aviso de vencido al abrir la app", CEN,
     "select count(*) from obtener_notificaciones() where tipo='PRESTAMO_VENCIDO'", contiene="1")
caso("HU10 E4", "Abrir de nuevo no duplica el aviso", CEN,
     "select count(*) from obtener_notificaciones() where tipo='PRESTAMO_VENCIDO'", contiene="1")
caso("HU10 E4", "El supervisor también recibe el aviso", SUP,
     "select count(*) from obtener_notificaciones() where tipo='PRESTAMO_VENCIDO'", contiene="1")
caso("Seg", "Náinari no recibe avisos de Centro", NAI,
     "select count(*) from obtener_notificaciones()", contiene="0")
caso("HU10", "Marcar aviso como leído", CEN,
     "update notificaciones set leida_en = now() where tipo='PRESTAMO_VENCIDO' returning tipo", contiene="PRESTAMO_VENCIDO")
caso("Seg", "No se puede alterar el texto de un aviso", CEN,
     "update notificaciones set mensaje = 'x'", espera="permission denied")

# AI-106: el estado y los días se cuentan igual, por días calendario de Hermosillo. Cada
# caso mueve la fecha prevista del taladro ACT-201 y la deshace con rollback.
def seguimiento_si_vence(dias, hora):
    return (f"begin; update prestamos set fecha_prevista = v.f, prestado_en = v.f - interval '3 days' "
            f"from (select ((now() at time zone 'America/Hermosillo')::date + {dias} + time '{hora}') "
            f"at time zone 'America/Hermosillo' as f) v where activo_id = {ACT201} and estado = 'ACTIVO'; "
            f"set local role authenticated; set local request.jwt.claim.sub = '{CEN}'; "
            f"select seguimiento||'|'||coalesce(dias_restantes, dias_retraso) from vista_seguimiento_prestamos "
            f"where activo_id = {ACT201}; rollback")
caso("HU10 E3", "Vence mañana a las 23:59: próximo a vencer aunque falten más de 24 horas", None,
     seguimiento_si_vence(1, '23:59'), contiene="PROXIMO_A_VENCER|1")
caso("HU10", "Vence pasado mañana a las 00:01: vigente con 2 días", None,
     seguimiento_si_vence(2, '00:01'), contiene="VIGENTE|2")
caso("HU10", "Venció hoy a las 00:00: vencido con 0 días de retraso", None,
     seguimiento_si_vence(0, '00:00'), contiene="VENCIDO|0")

# ---------- HU9: devoluciones ----------
PR104 = admin(f"select id from prestamos where activo_id={ACT104} and estado='ACTIVO'")
PR200 = admin(f"select id from prestamos where activo_id={ACT200} and estado='ACTIVO'")
caso("HU9 E1/E3", "Devolución en buen estado con 2 días de retraso", CEN,
     f"select folio||'|'||dias_retraso||'|'||estado_activo from registrar_devolucion({PR104}, 'BUEN_ESTADO', '{CEN_ID}/t.png', '{CEN_ID}/a.png')",
     contiene="DEV-2026-0001|2|DISPONIBLE")
caso("HU9 E3", "El retraso queda en el historial del préstamo", CEN,
     "select estado||'|'||dias_retraso from vista_seguimiento_prestamos where codigo='ACT-104'", contiene="DEVUELTO|2")
caso("HU9", "No se devuelve dos veces", CEN,
     f"select * from registrar_devolucion({PR104}, 'BUEN_ESTADO', '{CEN_ID}/t.png', '{CEN_ID}/a.png')", espera="PRESTAMO_CERRADO")
caso("HU9 E1", "Sin firmas se rechaza", CEN,
     f"select * from registrar_devolucion({PR200}, 'BUEN_ESTADO', '', '{CEN_ID}/a.png')", espera="FIRMAS_REQUERIDAS")
caso("HU9 E2", "Dañado sin descripción", CEN,
     f"select * from registrar_devolucion({PR200}, 'DANADO', '{CEN_ID}/t.png', '{CEN_ID}/a.png')", espera="DESCRIPCION_REQUERIDA")
caso("HU9 E1/E2", "Dañado pasa a En reparación y la fecha de devolución es la actual", CEN,
     f"select estado_activo||'|'||(devuelto_en > now() - interval '1 minute') from registrar_devolucion({PR200}, 'DANADO', "
     f"'{CEN_ID}/t.png', '{CEN_ID}/a.png', 'Broca trabada')",
     contiene="EN_REPARACION|true")
caso("HU9 E4", "Préstamo nuevo a María para reporte de robo", CEN, prestamo(MARIA, ACT104, 2), contiene="ENTREGADA")
PR_M = admin(f"select id from prestamos where activo_id={ACT104} and estado='ACTIVO'")
caso("HU9 E4", "Robo sin declaración", CEN, f"select reportar_robo_extravio({PR_M}, '  ')", espera="DECLARACION_REQUERIDA")
caso("HU9 E4", "Tipo de incidente desconocido", CEN,
     f"select reportar_robo_extravio({PR_M}, 'Se perdió', 'OTRO')", espera="TIPO_INCIDENTE_INVALIDO")
caso("HU9 E4", "Fecha del incidente futura", CEN,
     f"select reportar_robo_extravio({PR_M}, 'Se perdió', 'EXTRAVIO', current_date + 3)",
     espera="FECHA_INCIDENTE_INVALIDA")
caso("HU9 E4", "Fecha del incidente anterior al préstamo", CEN,
     f"select reportar_robo_extravio({PR_M}, 'Se perdió', 'EXTRAVIO', '2020-01-01')",
     espera="FECHA_INCIDENTE_INVALIDA")
caso("HU9 E4", "Hora del incidente sin fecha", CEN,
     f"select reportar_robo_extravio({PR_M}, 'Se perdió', 'EXTRAVIO', null, '10:00')",
     espera="FECHA_INCIDENTE_INVALIDA")
caso("HU9 E4", "Robo con declaración: folio ROB", CEN,
     f"select reportar_robo_extravio({PR_M}, 'Se extravió en el estacionamiento')", contiene="ROB-2026-0001")
caso("HU9 E4", "Activo queda Robo/Extravío y conserva custodio", CEN,
     f"select a.estado||'|'||v.custodio||'|'||v.estado from activos a join vista_seguimiento_prestamos v on v.activo_id=a.id "
     f"where a.id={ACT104} and v.prestamo_id={PR_M}", contiene="ROBO_EXTRAVIO|María Sánchez|ROBO_EXTRAVIO")
caso("HU9 E4", "Un activo robado no se presta", CEN, prestamo(JUAN, ACT104, 2), espera="ACTIVO_NO_DISPONIBLE")
caso("HU9 E4", "El reporte anterior a AI-103 no tiene datos del incidente", CEN,
     f"select coalesce(tipo, 'sin tipo')||'|'||coalesce(lugar, 'sin lugar') from reportes_robo_extravio "
     f"where prestamo_id={PR_M}", contiene="sin tipo|sin lugar")
caso("HU8 Val", "Robo/Extravío: devuelve su estado; sin préstamo activo no hay custodio", CEN,
     validar('ACT-104'), contiene="ACT-104|ROBO_EXTRAVIO|sin custodio|sin fecha")
caso("HU7", "Bitácora de estados del rotomartillo", CEN,
     f"select string_agg(estado_nuevo, '>' order by id) from historial_estados_activo where activo_id={ACT104}",
     contiene="DISPONIBLE>EN_PRESTAMO>DISPONIBLE>EN_PRESTAMO>ROBO_EXTRAVIO")
caso("Seg", "Almacenista no da de alta personal (lo hace el supervisor)", CEN,
     f"insert into trabajadores (nombre, tipo, dependencia, campus_id) values ('X','ITSON','MANTENIMIENTO',1)",
     espera="row-level security")
caso("Kardex", "Salida de varias ubicaciones cuando una no alcanza", CEN,
     f"select 1 from crear_boleta(p_materiales=>('[{{\"producto_id\":{P1},\"cantidad\":"
     f"'||(select existencia - 1 from buscar_productos('CD-123'))||'}}]')::jsonb, p_solicitante_nombre=>'Inventario', "
     f"p_solicitante_unidad=>'Centro', {FIRMAS}); "
     "select count(distinct m.ubicacion_id)||'|'||(select existencia from buscar_productos('CD-123')) "
     "from boletas b join boletas_materiales bm on bm.boleta_id=b.id "
     "join movimientos_inventario m on m.boleta_material_id=bm.id where b.solicitante_nombre='Inventario'", contiene="2|1.000")

# ---------- HU9: revisión de devolución y robo/extravío contra la HU ----------
# Activos propios para no depender del estado que dejaron las pruebas anteriores:
# ACT-400 buen estado, ACT-401 dañado, ACT-402 retraso, ACT-403 robo.
caso("HU9", "Activos para revisar la devolución", CEN,
     activo('ACT-400', 'Esmeriladora', 'GWS 700', 'GWS-400') + "; " + activo('ACT-401', 'Pulidora', 'GPO 950', 'GPO-401')
     + "; " + activo('ACT-402', 'Sierra caladora', 'GST 700', 'GST-402') + "; " + activo('ACT-403', 'Nivel láser', 'GLL 30', 'GLL-403'),
     contiene="DISPONIBLE")
A400 = admin("select id from activos where codigo='ACT-400'")
A401 = admin("select id from activos where codigo='ACT-401'")
A402 = admin("select id from activos where codigo='ACT-402'")
A403 = admin("select id from activos where codigo='ACT-403'")
caso("HU9", "Se prestan los cuatro a Juan por 3 días", CEN,
     f"select estado from crear_boleta(p_herramientas=>'[{{\"activo_id\":{A400},\"dias_prestamo\":3}},"
     f"{{\"activo_id\":{A401},\"dias_prestamo\":3}},{{\"activo_id\":{A402},\"dias_prestamo\":3}},"
     f"{{\"activo_id\":{A403},\"dias_prestamo\":3}}]', p_trabajador_id=>{JUAN}, {FIRMAS})", contiene="ENTREGADA")
PR400 = admin(f"select id from prestamos where activo_id={A400} and estado='ACTIVO'")
PR401 = admin(f"select id from prestamos where activo_id={A401} and estado='ACTIVO'")
PR402 = admin(f"select id from prestamos where activo_id={A402} and estado='ACTIVO'")
PR403 = admin(f"select id from prestamos where activo_id={A403} and estado='ACTIVO'")

def devolver(prestamo_id, condicion, extra="", campus=CEN_ID):
    return (f"registrar_devolucion({prestamo_id}, '{condicion}', '{campus}/t.png', '{campus}/a.png'{extra})")

# Otro campus: nadie fuera de Centro cierra ni reporta sus préstamos.
caso("Seg", "Náinari no registra la devolución de un préstamo de Centro", NAI,
     f"select * from {devolver(PR402, 'BUEN_ESTADO', campus=NAI_ID)}", espera="SIN_PERMISO")
caso("Seg", "Náinari no reporta el robo de un préstamo de Centro", NAI,
     f"select reportar_robo_extravio({PR403}, 'No es de su campus')", espera="SIN_PERMISO")
caso("Seg", "Firmas de otro campus no sirven para la devolución", CEN,
     f"select * from {devolver(PR402, 'BUEN_ESTADO', campus=NAI_ID)}", espera="FIRMA_INVALIDA")
caso("Seg", "Los préstamos siguen abiertos tras los intentos rechazados", CEN,
     f"select string_agg(estado, ',' order by id) from prestamos where id in ({PR402}, {PR403})",
     contiene="ACTIVO,ACTIVO")
caso("Seg", "Náinari no ve los préstamos de Centro en el seguimiento", NAI,
     f"select 'visibles='||count(*) from vista_seguimiento_prestamos where prestamo_id in ({PR402}, {PR403})",
     contiene="visibles=0")
caso("Seg", "Sin sesión no se registra una devolución", "anon",
     f"select * from {devolver(PR400, 'BUEN_ESTADO')}", espera="permission denied")
caso("Seg", "La app no escribe devoluciones sin la función", CEN,
     f"insert into devoluciones (folio, prestamo_id, condicion, dias_retraso, firma_entrega_path, firma_recibe_path) "
     f"values ('DEV-X', {PR400}, 'BUEN_ESTADO', 0, '{CEN_ID}/t.png', '{CEN_ID}/a.png')", espera="permission denied")
caso("Seg", "Préstamo inexistente al devolver", CEN,
     f"select * from {devolver(999999, 'BUEN_ESTADO')}", espera="PRESTAMO_NO_EXISTE")
caso("Seg", "Préstamo inexistente al reportar robo", CEN,
     "select reportar_robo_extravio(999999, 'No existe')", espera="PRESTAMO_NO_EXISTE")

# E1: buen estado a tiempo.
caso("HU9 E1", "Buen estado a tiempo: folio DEV, sin retraso y activo Disponible", CEN,
     f"select left(folio, 4)||'|'||dias_retraso||'|'||estado_activo from {devolver(PR400, 'BUEN_ESTADO')}",
     contiene="DEV-|0|DISPONIBLE")
caso("HU9 E1", "Cierra el préstamo y registra fecha y hora de la devolución", CEN,
     "select p.estado||'|'||d.condicion||'|'||(d.devuelto_en > now() - interval '1 minute')||'|'||"
     "coalesce(d.descripcion_dano, 'sin daño') from prestamos p join devoluciones d on d.prestamo_id = p.id "
     f"where p.id = {PR400}", contiene="DEVUELTO|BUEN_ESTADO|true|sin daño")
caso("HU9 E1", "Retira el resguardo: el activo queda Disponible y sin custodio", CEN,
     validar('ACT-400'), contiene="ACT-400|DISPONIBLE|sin custodio|sin fecha")
caso("HU9 E1", "El seguimiento lo muestra devuelto con su fecha de devolución", CEN,
     "select seguimiento||'|'||dias_retraso||'|'||(devuelto_en is not null) from vista_seguimiento_prestamos "
     f"where prestamo_id = {PR400}", contiene="DEVUELTO|0|true")
caso("HU9 E1", "Ya devuelto se puede volver a prestar", CEN,
     f"select string_agg(codigo, ',') from validar_activo('ACT-400') where estado = 'DISPONIBLE'", contiene="ACT-400")

# E2: dañado.
caso("HU9 E2", "Condición distinta de buen estado o dañado se rechaza", CEN,
     f"select * from {devolver(PR401, 'REGULAR')}", espera="CONDICION_INVALIDA")
caso("HU9 E2", "Dañado con descripción de solo espacios se rechaza", CEN,
     "select * from " + devolver(PR401, 'DANADO', ", '   '"), espera="DESCRIPCION_REQUERIDA")
caso("HU9 E2", "Tras los rechazos el préstamo sigue abierto", CEN,
     f"select estado from prestamos where id = {PR401}", contiene="ACTIVO")
caso("HU9 E2", "Dañado con descripción deja el activo En reparación", CEN,
     "select estado_activo from " + devolver(PR401, 'DANADO', ", '  Disco flojo  '"), contiene="EN_REPARACION")
caso("HU9 E2", "Cierra el préstamo y guarda la descripción sin espacios de más", CEN,
     "select p.estado||'|'||d.condicion||'|'||d.descripcion_dano from prestamos p "
     f"join devoluciones d on d.prestamo_id = p.id where p.id = {PR401}", contiene="DEVUELTO|DANADO|Disco flojo")
caso("HU9 E2", "La bitácora del activo registra el daño", CEN,
     "select estado_nuevo||'|'||motivo from historial_estados_activo "
     f"where activo_id = {A401} order by id desc limit 1", contiene="EN_REPARACION|Devuelto dañado: Disco flojo")
caso("HU9 E2", "Un activo en reparación no se presta", CEN, prestamo(MARIA, A401, 1), espera="ACTIVO_NO_DISPONIBLE")

# E3: los días de retraso son días de Hermosillo, no de UTC. Venció ayer a una hora
# elegida para que las dos cuentas no coincidan: a las 23:30 si en Hermosillo aún no son
# las 17:00 (en UTC ese vencimiento ya es "hoy": daría 0) y a las 16:00 si ya pasaron
# (en UTC hoy ya es "mañana": daría 2). En Hermosillo siempre es 1 día. El ajuste y la
# devolución van en la misma transacción para que now() sea el mismo.
VENCE_AYER = ("((now() at time zone 'America/Hermosillo')::date - 1 + "
              "case when extract(hour from now() at time zone 'America/Hermosillo') < 17 "
              "then time '23:30' else time '16:00' end) at time zone 'America/Hermosillo'")
caso("HU9 E3", "Devolución tardía: 1 día de retraso contado en hora de Hermosillo", None,
     f"update prestamos p set fecha_prevista = v.f, prestado_en = v.f - interval '3 days' "
     f"from (select {VENCE_AYER} as f) v where p.id = {PR402}; "
     f"set role authenticated; set request.jwt.claim.sub = '{CEN}'; "
     f"select 'retraso='||dias_retraso from {devolver(PR402, 'BUEN_ESTADO')}", contiene="retraso=1")
caso("HU9 E3", "El retraso queda guardado en el historial del trabajador", CEN,
     "select estado||'|'||dias_retraso||'|'||custodio from vista_seguimiento_prestamos "
     f"where trabajador_id = {JUAN} and prestamo_id = {PR402}", contiene="DEVUELTO|1|Juan Pérez Soto")
caso("HU9 E3", "El retraso guardado es el de la devolución", CEN,
     f"select 'retraso='||dias_retraso from devoluciones where prestamo_id = {PR402}", contiene="retraso=1")

# E4: robo o extravío.
# Límite de la declaración (AI-99): el servidor valida 255, igual que este CHECK.
caso("HU9 E4", "Declaración de 256 caracteres: la rechaza el CHECK de 255", CEN,
     f"select reportar_robo_extravio({PR403}, repeat('a', 256))",
     espera="reportes_robo_extravio_declaracion_ck")
caso("HU9 E4", "El rechazo no cierra el préstamo ni genera reporte", CEN,
     f"select estado||'|'||(select count(*) from reportes_robo_extravio where prestamo_id = {PR403}) "
     f"from prestamos where id = {PR403}", contiene="ACTIVO|0")
caso("HU9 E4", "Robo con declaración: folio ROB", CEN,
     f"select left(reportar_robo_extravio({PR403}, '  Se la llevaron del taller  '), 4)", contiene="ROB-")
caso("HU9 E4", "Conserva la declaración, la fecha del reporte y quién lo registró", CEN,
     f"select declaracion||'|'||(reportado_en > now() - interval '1 minute')||'|'||(creado_por = '{CEN}') "
     f"from reportes_robo_extravio where prestamo_id = {PR403}", contiene="Se la llevaron del taller|true|true")
caso("HU9 E4", "Cierra el préstamo y conserva custodio y fecha de préstamo", CEN,
     "select estado||'|'||seguimiento||'|'||custodio||'|'||(prestado_en is not null) "
     f"from vista_seguimiento_prestamos where prestamo_id = {PR403}",
     contiene="ROBO_EXTRAVIO|ROBO_EXTRAVIO|Juan Pérez Soto|true")
caso("HU9 E4", "Sale de los disponibles", CEN,
     "select 'disponibles='||count(*) from activos where codigo = 'ACT-403' and estado = 'DISPONIBLE'",
     contiene="disponibles=0")

# Préstamo ya cerrado: ni devolución ni robo dos veces, ni uno después del otro.
caso("HU9", "No se reporta robo de un préstamo ya devuelto", CEN,
     f"select reportar_robo_extravio({PR400}, 'Tarde')", espera="PRESTAMO_CERRADO")
caso("HU9", "No se devuelve un préstamo reportado como robado", CEN,
     f"select * from {devolver(PR403, 'BUEN_ESTADO')}", espera="PRESTAMO_CERRADO")
caso("HU9", "No se reporta dos veces el mismo robo", CEN,
     f"select reportar_robo_extravio({PR403}, 'Otra vez')", espera="PRESTAMO_CERRADO")
caso("HU9", "Cada préstamo cerrado tiene un solo registro de cierre", CEN,
     "select (select count(*) from devoluciones where prestamo_id in "
     f"({PR400}, {PR401}, {PR402}, {PR403}))||'|'||(select count(*) from reportes_robo_extravio "
     f"where prestamo_id in ({PR400}, {PR401}, {PR402}, {PR403}))", contiene="3|1")

# ---------- Firmas (Storage) ----------
caso("Firmas", "Firma de otro campus se rechaza", CEN,
     boleta(f'[{{"producto_id":{P3},"cantidad":1}}]', f", p_solicitante_nombre=>'X', p_solicitante_unidad=>'Y', "
            f"p_firma_recibe=>'{NAI_ID}/r.png', p_firma_entrega=>'{CEN_ID}/e.png'"), espera="FIRMA_INVALIDA")
caso("Firmas", "Firma que no se subió se rechaza", CEN,
     boleta(f'[{{"producto_id":{P3},"cantidad":1}}]', f", p_solicitante_nombre=>'X', p_solicitante_unidad=>'Y', "
            f"p_firma_recibe=>'{CEN_ID}/no-existe.png', p_firma_entrega=>'{CEN_ID}/e.png'"), espera="FIRMA_NO_ENCONTRADA")
caso("Firmas", "Almacenista sube firma en la carpeta de su campus", CEN,
     f"insert into storage.objects (bucket_id, name) values ('firmas', '{CEN_ID}/nueva.png') returning name",
     contiene=f"{CEN_ID}/nueva.png")
caso("Firmas", "No puede subir en la carpeta de otro campus", CEN,
     f"insert into storage.objects (bucket_id, name) values ('firmas', '{NAI_ID}/x.png')", espera="row-level security")
caso("Firmas", "No ve las firmas de otro campus", CEN,
     f"select count(*) from storage.objects where name like '{NAI_ID}/%'", contiene="0")
caso("Firmas", "Ve las firmas de su campus", CEN,
     f"select count(*) > 0 from storage.objects where name like '{CEN_ID}/%'", contiene="t")
caso("Firmas", "No puede borrar una firma", CEN,
     "delete from storage.objects returning name", contiene="DELETE 0")
caso("Firmas", "No puede reemplazar una firma", CEN,
     "update storage.objects set name = name || 'x' returning name", contiene="UPDATE 0")

# ---------- HU6: historial de entregas (AI-39) ----------
H = "select {} from vista_historial_entregas where {}"
ZONA = admin("select id from zonas where nombre='Edificio 1800 - Planta baja'")
caso("HU6 Hist", "Por solicitante registrado: 3 entregas de CD-123 a Juan (5 L)", CEN,
     H.format("count(*)||'|'||sum(cantidad_base)", f"trabajador_id={JUAN} and producto_id={P1}"), contiene="3|5.000")
caso("HU6 Hist", "La entrega con excepción consta en el historial (sin estado pendiente)", CEN,
     H.format("count(*)||'|'||sum(cantidad_base)", f"trabajador_id={MARIA}"), contiene="1|2.000")
caso("HU6 Hist", "Por solicitante sin registro (nombre parcial)", CEN,
     H.format("tipo_solicitante||'|'||solicitante_nombre||'|'||numero_solicitud||'|'||comentario", "solicitante_nombre ilike '%rosa%'"),
     contiene="SIN_REGISTRO|Rosa Molina|OT-9981|Para limpieza de oficina")
caso("HU6 Hist", "Por insumo: guantes solo en la boleta combinada", CEN,
     H.format("string_agg(folio||'|'||cantidad, ',')", f"producto_id={P3}"), contiene="BOL-2026-0007|2.000")
caso("HU6 Hist", "Conserva la presentación entregada y su equivalente", CEN,
     H.format("presentacion||'|'||cantidad||'|'||cantidad_base||'|'||unidad_base", "solicitante_nombre='Ana'"),
     contiene="Medio litro|2.000|1.000|L")
caso("HU6 Hist", "Por zona: 5 renglones entregados en el Edificio 1800", CEN,
     H.format("count(*)||'|'||min(zona)", f"zona_id={ZONA}"), contiene="5|Edificio 1800 - Planta baja")
caso("HU6 Hist", "Muestra la excepción y su motivo (sin estado de autorización)", CEN,
     H.format("excede_periodicidad||'|'||motivo_excepcion", "folio='BOL-2026-0002'"), contiene="true|Derrame en baños")
caso("HU6 Hist", "Muestra lo reingresado de cada renglón (HU4)", CEN,
     H.format("cantidad||'|'||cantidad_reingresada||'|'||entregado_por", "folio='BOL-2026-0001'"),
     contiene="2.000|1.000|Alicia García")
caso("HU6 Hist", "Entrega en Náinari", NAI,
     boleta(f'[{{"producto_id":{P1},"cantidad":1}}]', f", p_solicitante_nombre=>'Luis Ochoa', p_solicitante_unidad=>'Náinari', "
            f"p_firma_recibe=>'{NAI_ID}/r.png', p_firma_entrega=>'{NAI_ID}/e.png'"), contiene="ENTREGADA")
caso("Seg", "Centro no ve el historial de Náinari", CEN, H.format("count(*)", f"campus_id={NAI_ID}"), contiene="0")
caso("Seg", "Náinari ve solo su entrega", NAI, H.format("string_agg(solicitante_nombre, ',')", "true"), contiene="Luis Ochoa")
caso("Seg", "Supervisor jefe ve el historial de ambos campus", JEFE,
     H.format("count(distinct campus_id)", "true"), contiene="2")
caso("Seg", "Sin sesión no se lee el historial", "anon", H.format("count(*)", "true"), espera="permission denied")
caso("Seg", "El historial no se modifica desde la app", CEN,
     "select bool_or(has_table_privilege('vista_historial_entregas', p)) "
     "from unnest(array['INSERT','UPDATE','DELETE','TRUNCATE']) p", contiene="f")

# ---------- HU8: boleta combinada, todo o nada (AI-50) ----------
# Materiales y herramientas se registran en una sola transacción: si algo falla no
# queda boleta, ni salida de material, ni préstamo. Usa su propio material, activos
# y personal para no mover los conteos de las secciones anteriores.
def en_paralelo(sql_a, sql_b, user, retraso=0.5):
    """Corre dos consultas en sesiones distintas; la segunda empieza `retraso` segundos después.
    Devuelve (ok, salida, segundos) de cada una."""
    pre = f"set role authenticated; set request.jwt.claim.sub = '{user}';"
    def lanzar(sql):
        return time.monotonic(), subprocess.Popen(PSQL + ["-c", pre + sql], stdout=subprocess.PIPE,
                                                  stderr=subprocess.STDOUT, text=True, encoding="utf-8")
    sesiones = [lanzar(sql_a)]
    time.sleep(retraso)
    sesiones.append(lanzar(sql_b))
    res = []
    for inicio, p in sesiones:
        salida = p.communicate()[0].strip()
        res.append((p.returncode == 0, salida, time.monotonic() - inicio))
    return res


def como_cen(sql):
    ok, out = run(sql, CEN)
    if not ok:
        sys.exit("Fallo en preparación: " + out)
    return out.splitlines()[-1]


admin(f"""
set request.jwt.claim.sub = '{CEN}';
insert into productos (codigo, nombre_estandar, unidad_base_id, categoria_id, tipo, creado_por)
values ('CD-800', 'Bolsas para basura', {PZA}, {PAP}, 'SERVICIOS_GENERALES', '{CEN}');
insert into trabajadores (nombre, tipo, compania, dependencia, campus_id) values
 ('Rosa Elena Valdez', 'ITSON', null, 'MANTENIMIENTO', {CEN_ID}),
 ('Mario Félix Ortega', 'ITSON', null, 'MANTENIMIENTO', {CEN_ID});
insert into trabajadores_zonas select t.id, {ZONA} from trabajadores t
 where t.nombre in ('Rosa Elena Valdez', 'Mario Félix Ortega');
""")
P8 = admin("select id from productos where codigo='CD-800'")
ROSA = admin("select id from trabajadores where nombre='Rosa Elena Valdez'")
MARIO = admin("select id from trabajadores where nombre='Mario Félix Ortega'")
admin(f"set role authenticated; set request.jwt.claim.sub = '{CEN}'; "
      f"select 1 from registrar_entrada({P8},{A1},10,'REINGRESO_TRASPASO', p_tipo_origen=>'UNIDAD', p_origen_unidad_id=>{GUAYMAS}); "
      + "; ".join(activo(c, n, m, s) for c, n, m, s in [
          ('ACT-501', 'Nivel láser', 'GLL 3-80', 'NL-1'), ('ACT-502', 'Multímetro', 'F117', 'MM-1'),
          ('ACT-503', 'Pinza amperimétrica', 'F323', 'PA-1'), ('ACT-504', 'Escalera de tijera', 'T-6', 'ET-1'),
          ('ACT-505', 'Detector de voltaje', 'VT-1', 'DV-1')]))
NL, MM, PA, ET, DV = admin("select string_agg(id::text, ',' order by codigo) from activos "
                           "where codigo in ('ACT-501','ACT-502','ACT-503','ACT-504','ACT-505')").split(",")


def combinada(personal, materiales, herramientas, campos="estado||'|'||alertas::text"):
    """Boleta con materiales [(producto, cantidad[, motivo])] y herramientas [activo] (2 días)."""
    mats = ",".join(f'{{"producto_id":{p},"cantidad":{c}' + (f',"motivo_excepcion":"{r[0]}"' if r else "") + "}"
                    for p, c, *r in materiales)
    hers = ",".join(f'{{"activo_id":{a},"dias_prestamo":2}}' for a in herramientas)
    return (f"select {campos} from crear_boleta(p_materiales=>'[{mats}]', "
            f"p_herramientas=>'[{hers}]', p_trabajador_id=>{personal}, {FIRMAS})")


# Fotografía de lo que una boleta fallida no debe cambiar
FOTO = ("select (select existencia from buscar_productos('CD-800'))"
        "||'|'||(select count(*) from boletas)"
        "||'|'||(select count(*) from prestamos)"
        "||'|'||(select count(*) from movimientos_inventario)"
        "||'|'||(select string_agg(estado, ',' order by codigo) from activos where codigo like 'ACT-50%')")

caso("HU8 Comb", "Boleta combinada: 3 bolsas + nivel láser + multímetro", CEN,
     combinada(ROSA, [(P8, 3)], [NL, MM]), contiene="ENTREGADA")
caso("HU8 Comb", "Descuenta el material (10 a 7)", CEN,
     "select existencia from buscar_productos('CD-800')", contiene="7.000")
caso("HU8 Comb", "Abre un préstamo PRE por herramienta, a nombre de Rosa", CEN,
     "select count(*)||'|'||bool_and(folio like 'PRE-%')||'|'||min(custodio) from vista_seguimiento_prestamos "
     f"where activo_id in ({NL},{MM}) and estado='ACTIVO'", contiene="2|true|Rosa Elena Valdez")
caso("HU8 Comb", "Las dos herramientas quedan En préstamo", CEN,
     f"select string_agg(estado, ',') from activos where id in ({NL},{MM})", contiene="EN_PRESTAMO,EN_PRESTAMO")
caso("HU8 Comb", "Material y préstamos quedan en la misma boleta", CEN,
     "select count(distinct bm.id)||'|'||count(distinct bh.id) from boletas b "
     "join boletas_materiales bm on bm.boleta_id=b.id join boletas_herramientas bh on bh.boleta_id=b.id "
     f"where b.trabajador_id={ROSA}", contiene="1|2")

admin(f"set role authenticated; set request.jwt.claim.sub = '{CEN}'; "
      f"select cambiar_estado_activo({PA}, 'EN_REPARACION', 'Display dañado')")
ANTES = como_cen(FOTO)
caso("HU8 Comb", "Herramienta en reparación: la boleta combinada se rechaza", CEN,
     combinada(MARIO, [(P8, 2)], [ET, PA]), espera="ACTIVO_NO_DISPONIBLE")
caso("HU8 Comb", "Herramienta prestada: la boleta combinada se rechaza", CEN,
     combinada(MARIO, [(P8, 2)], [ET, NL]), espera="ACTIVO_PRESTADO")
caso("HU8 Comb", "Sin stock de un material: la boleta combinada se rechaza", CEN,
     combinada(MARIO, [(P8, 1), (P3, 500)], [ET]), espera="STOCK_INSUFICIENTE")
caso("HU8 Comb", "Los rechazos no dejan boleta, salida, préstamo ni cambio de estado", CEN,
     FOTO, contiene=ANTES)
caso("HU8 Comb", "La escalera de la boleta rechazada sigue Disponible y sin préstamo", CEN,
     f"select a.estado||'|'||count(p.id) from activos a left join prestamos p on p.activo_id=a.id "
     f"where a.id={ET} group by a.estado", contiene="DISPONIBLE|0")

# Dos ventanillas prestan el mismo detector al mismo tiempo. La primera retiene su
# transacción 2 s. La segunda espera el folio BOL que la primera tiene bloqueado y,
# cuando la primera confirma, ya ve el detector prestado a Rosa. Si llegara a
# pasar esa revisión, ejecutar_entrega bloquea la fila del activo y el índice
# prestamos_activo_abierto_uk impide el segundo préstamo abierto.
ANTES_CARRERA = como_cen("select existencia from buscar_productos('CD-800')")
(ok_a, out_a, _), (ok_b, out_b, espera_b) = en_paralelo(
    combinada(ROSA, [(P8, 1)], [DV]) + "; select pg_sleep(2);",
    combinada(MARIO, [(P8, 1)], [DV]), CEN)
resultados.append((ok_a and "ENTREGADA" in out_a and not ok_b and "prestado a Rosa Elena Valdez" in out_b
                    and espera_b > 1,
                   "HU8 Comb", "Dos boletas simultáneas con el mismo activo: solo gana la primera",
                   f"A: {out_a.splitlines()[-1] if out_a else ''} / B ({espera_b:.1f} s): "
                   f"{out_b.splitlines()[-1] if out_b else ''}"[:110]))
caso("HU8 Comb", "Un solo préstamo abierto del detector, a nombre de Rosa", CEN,
     f"select count(*)||'|'||min(custodio) from vista_seguimiento_prestamos where activo_id={DV} and estado='ACTIVO'",
     contiene="1|Rosa Elena Valdez")
caso("HU8 Comb", "La boleta perdedora no descontó su material", CEN,
     f"select {ANTES_CARRERA} - existencia from buscar_productos('CD-800')", contiene="1.000")
caso("HU8 Comb", "El índice impide un segundo préstamo abierto del mismo activo", None,
     "with nueva as (insert into boletas_herramientas (boleta_id, activo_id, dias_prestamo) "
     f"  select b.id, {DV}, 1 from boletas b where b.trabajador_id={ROSA} order by b.id limit 1 returning id) "
     "insert into prestamos (folio, boleta_herramienta_id, activo_id, dias_prestamo, fecha_prevista, creado_por) "
     f"select 'PRE-DUPLICADO', id, {DV}, 1, now() + interval '1 day', '{CEN}' from nueva",
     espera="prestamos_activo_abierto_uk")

# Material que excede el límite de la zona junto con una herramienta: sin
# autorizaciones en el sistema, con el motivo se entrega todo en el acto.
admin(f"insert into limites_material_zona values ({ZONA}, {P8}, 1, 30)")
ANTES = como_cen(FOTO)
caso("HU8 Comb", "Excede el límite sin motivo: no se presta la herramienta", CEN,
     combinada(MARIO, [(P8, 2)], [ET]), espera="MOTIVO_EXCEPCION_REQUERIDO")
caso("HU8 Comb", "El rechazo por motivo no deja nada registrado", CEN, FOTO, contiene=ANTES)
caso("HU8 Comb", "Con motivo se entrega en el acto con su préstamo y la alerta", CEN,
     combinada(MARIO, [(P8, 2, 'Limpieza profunda')], [ET], "estado||'|'||(alertas->0->>'excede_limite')"),
     contiene="ENTREGADA|true")
caso("HU8 Comb", "La boleta con excepción ya tiene préstamo y la escalera En préstamo", CEN,
     "select b.estado||'|'||a.estado||'|'||p.estado||'|'||bm.motivo_excepcion from boletas b "
     "join boletas_herramientas bh on bh.boleta_id=b.id join prestamos p on p.boleta_herramienta_id=bh.id "
     "join activos a on a.id=bh.activo_id join boletas_materiales bm on bm.boleta_id=b.id "
     f"where b.trabajador_id={MARIO} and a.id={ET}", contiene="ENTREGADA|EN_PRESTAMO|ACTIVO|Limpieza profunda")

# ---------- HU11: detalle de una boleta (AI-70) ----------
D = "select {} from vista_detalle_boleta where {}"
B_MAT = admin("select id from boletas where folio='BOL-2026-0001'")
B_COMB = admin("select id from boletas where folio='BOL-2026-0007'")
B_AUT = admin("select id from boletas where autorizo_nombre='Supervisor externo'")
B_NAI = admin("select id from boletas where solicitante_nombre='Luis Ochoa'")
caso("HU11 E4", "Boleta solo con materiales: encabezado completo", CEN,
     D.format("folio||'|'||solicitante_nombre||'|'||dependencia||'|'||entregado_por||'|'||campus", f"boleta_id={B_MAT}"),
     contiene="BOL-2026-0001|Juan Pérez Soto|SERVICIOS_GENERALES|Alicia García|Centro")
caso("HU11 E4", "Materiales entregados: código, concepto, almacén y cantidad", CEN,
     D.format("(materiales->0->>'codigo')||'|'||(materiales->0->>'concepto')||'|'||(materiales->0->>'almacen')"
              "||'|'||(materiales->0->>'cantidad')", f"boleta_id={B_MAT}"),
     contiene="CD-123|Limpiador multiusos|Almacén 1|2.000")
caso("HU11 E4", "Sin herramientas ni autorización: arreglo vacío y autorizó nulo", CEN,
     D.format("jsonb_array_length(herramientas)||'|'||(autorizo_nombre is null)", f"boleta_id={B_MAT}"), contiene="0|true")
caso("HU11 E4", "El renglón conserva la presentación y su cantidad", CEN,
     D.format("(materiales->0->>'presentacion')||'|'||(materiales->0->>'cantidad')", "solicitante_nombre='Ana'"),
     contiene="Medio litro|2.000")
caso("HU11 E4", "Boleta con herramientas: código, modelo y serie del activo", CEN,
     D.format("(herramientas->0->>'codigo')||'|'||(herramientas->0->>'modelo')||'|'||(herramientas->0->>'numero_serie')",
              f"boleta_id={B_COMB}"), contiene="ACT-104|GBH 2-28|BSH-987654321")
caso("HU11 E4", "El estado del activo es el actual (después robado), no el del préstamo", CEN,
     D.format("herramientas->0->>'estado'", f"boleta_id={B_COMB}"), contiene="ROBO_EXTRAVIO")
caso("HU11 E4", "La boleta combinada trae su material y su herramienta", CEN,
     D.format("jsonb_array_length(materiales)||'|'||jsonb_array_length(herramientas)||'|'||(materiales->0->>'codigo')",
              f"boleta_id={B_COMB}"), contiene="1|1|CD-700")
caso("HU11 E4", "Boleta con autorización: quién autorizó", CEN,
     D.format("autorizo_nombre||'|'||folio", f"boleta_id={B_AUT}"), contiene="Supervisor externo|BOL-")
caso("HU11 E4", "El almacén sale de donde se descontó (Náinari: Principal)", NAI,
     D.format("materiales->0->>'almacen'", f"boleta_id={B_NAI}"), contiene="Principal")
caso("Seg", "Centro no ve el detalle de una boleta de Náinari", CEN, D.format("count(*)", f"boleta_id={B_NAI}"), contiene="0")
caso("Seg", "Náinari ve el detalle de su boleta", NAI, D.format("solicitante_nombre", f"boleta_id={B_NAI}"), contiene="Luis Ochoa")
caso("Seg", "Supervisor jefe ve el detalle de ambos campus", JEFE, D.format("count(distinct campus_id)", "true"), contiene="2")
caso("Seg", "Sin sesión no se lee el detalle", "anon", D.format("count(*)", "true"), espera="permission denied")
caso("Seg", "El detalle no se modifica desde la app", CEN,
     "select bool_or(has_table_privilege('vista_detalle_boleta', p)) "
     "from unnest(array['INSERT','UPDATE','DELETE','TRUNCATE']) p", contiene="f")

# ---------- HU11: búsqueda del historial de boletas (AI-69) ----------
# buscar_boletas(texto, límite, desplazamiento, desde, hasta): una fila por boleta,
# de la más reciente a la más antigua por fecha de entrega, con el total de las
# que cumplen los filtros.
caso("HU11 E1", "Sin texto empieza por la boleta más reciente", CEN,
     "select (select folio from buscar_boletas(null, 1, 0)) = "
     "(select folio from boletas order by entregado_en desc nulls last, id desc limit 1)", contiene="t")
caso("HU11 E1", "Página de 2 con el total de boletas del campus", CEN,
     "select count(*) = 2 and min(total_resultados) = (select count(*) from boletas) from buscar_boletas(null, 2, 0)",
     contiene="t")
caso("HU11 E1", "La página 2 no repite boletas de la página 1", CEN,
     "select count(*) from buscar_boletas(null, 2, 0) a join buscar_boletas(null, 2, 2) b using (boleta_id)",
     contiene="0")
caso("HU11 E2", "Por solicitante sin acentos ni mayúsculas: 'MARIA sanchez' encuentra a María Sánchez", CEN,
     "select count(*) > 0 and bool_and(solicitante_nombre = 'María Sánchez') "
     "and min(total_resultados) = (select count(*) from boletas where solicitante_nombre = 'María Sánchez') "
     "from buscar_boletas('MARIA sanchez')", contiene="t")
caso("HU11 E2", "Por folio en minúsculas", CEN,
     "select string_agg(folio, ',') from buscar_boletas('bol-2026-0007')", contiene="BOL-2026-0007")
caso("HU11 E2", "Sin registro muestra la unidad capturada y el campus", CEN,
     "select dependencia||'|'||campus from buscar_boletas('rosa molina')", contiene="Navojoa|Centro")
caso("HU11 E2", "Registrado muestra la dependencia del trabajador", CEN,
     "select string_agg(distinct dependencia, ',') from buscar_boletas('juan perez')", contiene="SERVICIOS_GENERALES")
caso("HU11 E3", "Sin coincidencias no devuelve boletas", CEN,
     "select count(*) from buscar_boletas('zzz')", contiene="0")
# Entrega a las 23:30 del 20/11 en Hermosillo (ya es 21/11 en UTC).
admin(f"insert into boletas (folio, campus_id, solicitante_nombre, solicitante_unidad, "
      "estado, importada, entregado_en, creado_en, creado_por) values ('FECHA-2026-0001', "
      f"(select id from campus where clave='CEN'), 'Prueba Fecha', 'PRUEBAS', 'ENTREGADA', true, "
      f"'2026-11-21T06:30:00Z', '2026-11-21T06:30:00Z', '{CEN}')")
caso("HU11 E5", "El rango de fechas usa el día de Hermosillo", CEN,
     "select count(*) from buscar_boletas('FECHA-2026-0001', 50, 0, '2026-11-20', '2026-11-20')",
     contiene="1")
caso("HU11 E5", "El día siguiente en UTC no incluye la entrega", CEN,
     "select count(*) from buscar_boletas('FECHA-2026-0001', 50, 0, '2026-11-21', '2026-11-21')",
     contiene="0")
caso("HU11 E5", "El rango se combina con la búsqueda", CEN,
     "select count(*) from buscar_boletas('FECHA-2026-0001', 50, 0, null, '2026-11-19')",
     contiene="0")
caso("HU11 E5", "El total corresponde solo a las fechas filtradas", CEN,
     "select bool_and(total_resultados = 1) from "
     "buscar_boletas('FECHA-2026-0001', 50, 0, '2026-11-20', '2026-11-20')", contiene="t")
# Entregado antes pero creado después: el orden debe seguir la fecha visible.
admin(f"insert into boletas (folio, campus_id, solicitante_nombre, solicitante_unidad, "
      "estado, importada, entregado_en, creado_en, creado_por) values ('FECHA-2026-0002', "
      f"(select id from campus where clave='CEN'), 'Prueba Orden', 'PRUEBAS', 'ENTREGADA', true, "
      f"'2026-11-19T12:00:00Z', '2026-11-22T12:00:00Z', '{CEN}')")
caso("HU11 E5", "El orden dentro del rango sigue la fecha de entrega", CEN,
     "select string_agg(folio, ',') from "
     "buscar_boletas('FECHA-2026', 50, 0, '2026-11-19', '2026-11-20')",
     contiene="FECHA-2026-0001,FECHA-2026-0002")
caso("Seg", "Centro no encuentra boletas de Náinari", CEN,
     "select count(*) from buscar_boletas('luis ochoa')", contiene="0")
caso("Seg", "Náinari encuentra su propia boleta", NAI,
     "select solicitante_nombre from buscar_boletas('luis ochoa')", contiene="Luis Ochoa")
caso("Seg", "Sin sesión no se busca en el historial", "anon",
     "select * from buscar_boletas()", espera="permission denied")

# ---------- HU11: importar entregas anteriores ----------
# La plantilla de la HU solo trae materiales; el RPC ignora cualquier clave
# extra que llegue en el JSON (por ejemplo, herramientas de un Excel ajeno).
IMP_BOLETAS = [
    {
        "fila": 2, "folio": "IMP-2025-0001", "fecha": "2025-03-04",
        "solicitante": "Solicitante Importado", "dependencia": "MANTENIMIENTO",
        "almacen": "Almacén 1",
        "materiales": [
            {"fila": 2, "codigo": "CD-123", "cantidad": 2},
            {"fila": 3, "codigo": "CD-700", "cantidad": 1},
        ],
    },
    {
        "fila": 4, "folio": "IMP-2025-0002", "fecha": "2025-03-05",
        "solicitante": "Otra Persona", "dependencia": "MANTENIMIENTO",
        "almacen": "Almacén 1",
        "materiales": [{"fila": 4, "codigo": "CD-700", "cantidad": 3}],
    },
]


def json_sql(datos):
    return json.dumps(datos, ensure_ascii=False).replace("'", "''")


IMP_JSON = json_sql(IMP_BOLETAS)
FALLIDAS = json.loads(json.dumps(IMP_BOLETAS))
FALLIDAS[0]["materiales"][1]["codigo"] = "CD-NO-EXISTE"
FALLIDAS[0]["folio"] = "IMP-2025-0099"
CON_EXTRAS = [json.loads(json.dumps(IMP_BOLETAS[1]))]
CON_EXTRAS[0]["folio"] = "IMP-2025-0097"
CON_EXTRAS[0]["herramientas"] = [
    {"fila": 4, "codigo": "ACT-NO-EXISTE", "dias_prestamo": 3}
]

caso("HU11 Imp", "Importa dos boletas de materiales", CEN,
     f"select importar_entregas('{IMP_JSON}'::jsonb, {CEN_ID})", contiene='"importadas": 2')
caso("HU11 Imp", "Dos filas del mismo folio forman una sola boleta", CEN,
     "select count(*)||'|'||(select jsonb_array_length(materiales) from vista_detalle_boleta "
     "where folio='IMP-2025-0001') from boletas where folio like 'IMP-2025-%'", contiene="2|2")
caso("HU11 Imp", "Detalle usa el almacén declarado en la importación", CEN,
     "select materiales->0->>'almacen' from vista_detalle_boleta where folio='IMP-2025-0001'",
     contiene="Almacén 1")
caso("HU11 Imp", "El detalle marca la importada y pone la dependencia en su campo", CEN,
     "select importada||'|'||dependencia||'|'||coalesce(unidad, 'sin unidad') "
     "from vista_detalle_boleta where folio='IMP-2025-0002'", contiene="true|MANTENIMIENTO|sin unidad")
caso("HU11 E4", "Sin registro, el detalle conserva la unidad capturada", CEN,
     D.format("importada||'|'||coalesce(dependencia, 'sin dependencia')||'|'||unidad", "solicitante_nombre='Ana'"),
     contiene="false|sin dependencia|Centro")
caso("HU11 Imp", "No se crea ningún préstamo ni boleta de herramienta", None,
     "select (select count(*) from prestamos where folio in "
     "(select folio from boletas where folio like 'IMP-2025-%'))||'|'||"
     "(select count(*) from boletas_herramientas bh join boletas b on b.id=bh.boleta_id "
     "where b.folio like 'IMP-2025-%')", contiene="0|0")
caso("HU11 Imp", "Las importadas quedan marcadas y sin firmas", None,
     "select (select count(*) from boletas where folio like 'IMP-2025-%' and importada "
     "and firma_recibe_path is null and firma_entrega_path is null)||'|'||"
     "(select count(*) from boletas where folio like 'IMP-2025-%')", contiene="2|2")
caso("HU11 Imp", "No se inventa ningún archivo de firma en Storage", None,
     "select count(*) from storage.objects where bucket_id='firmas' "
     "and name like '%/importacion/%'", contiene="0")
caso("HU11 Imp", "La importación no descuenta stock (sin movimientos)", None,
     "select count(*) from movimientos_inventario mi "
     "join boletas_materiales bm on bm.id=mi.boleta_material_id "
     "join boletas b on b.id=bm.boleta_id where b.folio like 'IMP-2025-%'", contiene="0")
caso("HU11 Imp", "Un folio ya existente no importa nada", CEN,
     f"select importar_entregas('{IMP_JSON}'::jsonb, {CEN_ID})",
     contiene='"importadas": 0')
caso("HU11 Imp", "El motivo indica el folio duplicado", CEN,
     f"select (importar_entregas('{IMP_JSON}'::jsonb, {CEN_ID})->'errores'->0->>'motivo')",
     contiene="IMP-2025-0001 ya existe")
caso("HU11 Imp", "Código de material inexistente: cero importadas", CEN,
     f"select importar_entregas('{json_sql(FALLIDAS)}'::jsonb, {CEN_ID})",
     contiene='"importadas": 0')
caso("HU11 Imp", "El error del código inexistente señala su fila", CEN,
     f"select (importar_entregas('{json_sql(FALLIDAS)}'::jsonb, {CEN_ID})->'errores'->0->>'fila')",
     contiene="3")
caso("HU11 Imp", "Ninguna boleta del archivo fallido se insertó", None,
     "select count(*) from boletas where folio like 'IMP-2025-009%'", contiene="0")
caso("HU11 Imp", "Claves extra de herramienta se ignoran", CEN,
     f"select importar_entregas('{json_sql(CON_EXTRAS)}'::jsonb, {CEN_ID})",
     contiene='"importadas": 1')
caso("Seg", "Otro campus no puede importar en Centro", CEN,
     f"select importar_entregas('{IMP_JSON}'::jsonb, {NAI_ID})", espera="SIN_PERMISO")

# ---------- HU10: búsqueda de préstamos (AI-107) ----------
# buscar_prestamos(texto, seguimientos, trabajador, límite, desplazamiento). Cinco equipos
# propios, uno por seguimiento: ACT-700 vigente, 701 próximo, 702 vencido, 703 devuelto, 704 robo.
caso("HU10 E5", "Equipos para la búsqueda", CEN,
     "; ".join(activo(f'ACT-70{n}', 'Máquina hidrolavadora', 'K5', f'HID-70{n}') for n in range(5)),
     contiene="DISPONIBLE")
A70 = [admin(f"select id from activos where codigo='ACT-70{n}'") for n in range(5)]

def prestar_varios(trabajador, numeros):
    herramientas = ",".join(f'{{"activo_id":{A70[n]},"dias_prestamo":3}}' for n in numeros)
    return (f"select estado from crear_boleta(p_herramientas=>'[{herramientas}]', "
            f"p_trabajador_id=>{trabajador}, {FIRMAS})")
caso("HU10 E5", "Se prestan a Juan (700, 702, 703)", CEN, prestar_varios(JUAN, (0, 2, 3)), contiene="ENTREGADA")
caso("HU10 E5", "Se prestan a María (701, 704)", CEN, prestar_varios(MARIA, (1, 4)), contiene="ENTREGADA")
# Cada uno un día más reciente que el anterior, para comprobar el orden.
for n, prevista in enumerate(("10 days", "12 hours", "-1 days", "10 days", "10 days")):
    admin(f"update prestamos set prestado_en = now() - interval '{5 - n} days', "
          f"fecha_prevista = now() + interval '{prevista}' where activo_id = {A70[n]}")
PR703 = admin(f"select id from prestamos where activo_id={A70[3]}")
PR704 = admin(f"select id from prestamos where activo_id={A70[4]}")
caso("HU10 E5", "Se devuelve ACT-703", CEN, f"select left(folio, 4) from {devolver(PR703, 'BUEN_ESTADO')}", contiene="DEV-")
caso("HU10 E5", "Se reporta el robo de ACT-704", CEN,
     f"select left(reportar_robo_extravio({PR704}, 'Se perdió'), 4)", contiene="ROB-")

def buscar_prestamos(*args, columnas="'['||coalesce(string_agg(codigo, ',' order by orden), '')||']'"):
    return (f"select {columnas} from (select *, row_number() over () as orden "
            f"from buscar_prestamos({', '.join(str(a) for a in args)})) x")
caso("HU10 E5", "Por equipo, sin acentos ni mayúsculas, del más reciente al más antiguo", CEN,
     buscar_prestamos("'MAQUINA hidro'"), contiene="[ACT-704,ACT-703,ACT-702,ACT-701,ACT-700]")
caso("HU10 E5", "Por código en minúsculas y con espacios", CEN, buscar_prestamos("'  act-702 '"), contiene="[ACT-702]")
caso("HU10 E5", "Por solicitante sin acentos encuentra todos los de Juan", CEN,
     buscar_prestamos("'juan perez soto'", columnas="'juan='||(bool_and(custodio = 'Juan Pérez Soto') and count(*) = "
                      "(select count(*) from vista_seguimiento_prestamos where custodio = 'Juan Pérez Soto'))"),
     contiene="juan=true")
caso("HU10 E5", "Sin coincidencias no devuelve préstamos", CEN, buscar_prestamos("'zzz'"), contiene="[]")
for seguimiento, codigo in (("VIGENTE", "ACT-700"), ("PROXIMO_A_VENCER", "ACT-701"), ("VENCIDO", "ACT-702"),
                            ("DEVUELTO", "ACT-703"), ("ROBO_EXTRAVIO", "ACT-704")):
    caso("HU10 E5", f"Solo {seguimiento}", CEN, buscar_prestamos("'hidro'", f"'{{{seguimiento}}}'"), contiene=f"[{codigo}]")
caso("HU10 E5", "Varios seguimientos: los abiertos del panel", CEN,
     buscar_prestamos("'hidro'", "'{VIGENTE,PROXIMO_A_VENCER,VENCIDO}'"), contiene="[ACT-702,ACT-701,ACT-700]")
caso("HU10 E5", "Seguimientos vacíos no filtran", CEN,
     buscar_prestamos("'hidro'", "'{}'"), contiene="[ACT-704,ACT-703,ACT-702,ACT-701,ACT-700]")
caso("HU10 E5", "Un seguimiento desconocido no devuelve préstamos", CEN,
     buscar_prestamos("'hidro'", "'{OTRO}'"), contiene="[]")
caso("HU10 E5", "Por custodio", CEN, buscar_prestamos("'hidro'", "null", MARIA), contiene="[ACT-704,ACT-701]")
caso("HU10 E5", "Texto, seguimiento y custodio a la vez", CEN,
     buscar_prestamos("'hidro'", "'{VENCIDO,DEVUELTO,ROBO_EXTRAVIO}'", JUAN), contiene="[ACT-703,ACT-702]")
caso("HU10 E5", "Sin filtros devuelve todos los préstamos del campus", CEN,
     buscar_prestamos("null", "null", "null", 1,
                      columnas="'todos='||(min(total_resultados) = (select count(*) from vista_seguimiento_prestamos))"),
     contiene="todos=true")
caso("HU10 E5", "Primera página de 2", CEN,
     buscar_prestamos("'hidro'", "null", "null", 2, 0), contiene="[ACT-704,ACT-703]")
caso("HU10 E5", "La segunda página sigue sin repetir", CEN,
     buscar_prestamos("'hidro'", "null", "null", 2, 2), contiene="[ACT-702,ACT-701]")
caso("HU10 E5", "El total no depende de la página", CEN,
     buscar_prestamos("'hidro'", "null", "null", 2, 2,
                      columnas="'total='||min(total_resultados)||'|'||max(total_resultados)"), contiene="total=5|5")
caso("HU10 E5", "Devuelve los datos del equipo y los días de retraso", CEN,
     buscar_prestamos("'ACT-702'", columnas="modelo||'|'||numero_serie||'|'||dias_retraso||'|'||(dias_restantes is null)"),
     contiene="K5|HID-702|1|true")
caso("HU10 E5", "El devuelto trae su fecha de devolución y condición", CEN,
     buscar_prestamos("'ACT-703'", columnas="(devuelto_en is not null)||'|'||condicion"), contiene="true|BUEN_ESTADO")
caso("HU10 E5", "El guion bajo no es comodín", CEN, buscar_prestamos("'ACT_70'"), contiene="[]")
caso("HU10 E5", "El porcentaje no es comodín", CEN, buscar_prestamos("'%'"), contiene="[]")
caso("HU10 E5", "Límite nulo usa 50", CEN,
     buscar_prestamos("null", "null", "null", "null",
                      columnas="'filas='||(count(*) = least(50, min(total_resultados)))"), contiene="filas=true")
caso("HU10 E5", "Límite 0 devuelve al menos una fila", CEN,
     buscar_prestamos("'hidro'", "null", "null", 0), contiene="[ACT-704]")
caso("HU10 E5", "Límite enorme se recorta a 1000", CEN,
     buscar_prestamos("null", "null", "null", 1000000,
                      columnas="'filas='||(count(*) = least(1000, min(total_resultados)))"), contiene="filas=true")
caso("HU10 E5", "Desplazamiento negativo empieza en la primera página", CEN,
     buscar_prestamos("'hidro'", "null", "null", 2, -1), contiene="[ACT-704,ACT-703]")
caso("Seg", "Náinari no encuentra préstamos de Centro", NAI, buscar_prestamos("'hidro'"), contiene="[]")
caso("Seg", "Si el equipo pasa a Náinari, Náinari no ve sus préstamos de Centro", None,
     f"begin; update activos set ubicacion_id = (select u.id from ubicaciones u join almacenes al "
     f"on al.id = u.almacen_id where al.campus_id = {NAI_ID} limit 1) where id = {A70[0]}; "
     f"set local role authenticated; set local request.jwt.claim.sub = '{NAI}'; "
     "select 'filas='||count(*) from buscar_prestamos('ACT-700'); rollback", contiene="filas=0")
caso("Seg", "El supervisor jefe encuentra los de su campus adicional", JEFE,
     buscar_prestamos("'hidro'"), contiene="[ACT-704,ACT-703,ACT-702,ACT-701,ACT-700]")
caso("Seg", "Un usuario desactivado no encuentra préstamos", None,
     f"begin; update usuarios set activo = false where id = '{CEN}'; "
     f"set local role authenticated; set local request.jwt.claim.sub = '{CEN}'; "
     "select 'filas='||count(*) from buscar_prestamos('hidro'); rollback", contiene="filas=0")
caso("Seg", "Sin sesión no se buscan préstamos", "anon", "select * from buscar_prestamos()", espera="permission denied")

# ---------- HU10 E4: avisos de vencidos y marcar como leídos (migración 27) ----------
# Aquí ACT-702 (Centro) está vencido y ACT-104 ya no está prestado: la supervisora aún
# tiene sin leer el aviso de ACT-104 que recibió al inicio, cuando sí estaba vencido.
PR702 = admin("select p.id from prestamos p join activos a on a.id = p.activo_id "
              "where a.codigo = 'ACT-702' and p.estado = 'ACTIVO'")
HOY_HMO = "(now() at time zone 'America/Hermosillo')::date"
caso("HU10 E4", "Solo muestra el aviso del préstamo que sigue vencido", SUP,
     "select count(*)||'|'||string_agg(mensaje, ';') from obtener_notificaciones()",
     contiene="1|Máquina hidrolavadora ACT-702 con Juan Pérez Soto")
caso("HU10 E4", "El aviso del préstamo que ya no está vencido se cierra, no se borra", None,
     f"select count(*)||'|'||bool_and(leida_en is not null) from notificaciones "
     f"where usuario_id = '{SUP}' and referencia_id = {PR104}", contiene="1|true")
caso("HU10 E4", "El supervisor jefe recibe el aviso de su campus adicional", JEFE,
     "select 'ACT-702='||count(*) from obtener_notificaciones() where mensaje like '%ACT-702%'",
     contiene="ACT-702=1")
caso("Seg", "Náinari no recibe el aviso de un vencido de Centro", NAI,
     "select 'ACT-702='||count(*) from obtener_notificaciones() where mensaje like '%ACT-702%'",
     contiene="ACT-702=0")
# Un aviso de ayer que no se leyó: hoy se muestra solo el de hoy.
admin(f"insert into notificaciones (usuario_id, tipo, titulo, mensaje, referencia_tipo, referencia_id, fecha_aviso) "
      f"values ('{CEN}', 'PRESTAMO_VENCIDO', 'Préstamo vencido', 'Aviso de ayer', 'prestamos', {PR702}, {HOY_HMO} - 1)")
caso("HU10 E4", "Con el aviso de ayer sin leer, hoy se ve un solo aviso del préstamo", CEN,
     f"select count(*)||'|'||bool_and(fecha_aviso = {HOY_HMO}) from obtener_notificaciones() "
     f"where referencia_id = {PR702}", contiene="1|true")
caso("HU10 E4", "Abrir de nuevo el mismo día no lo repite", CEN,
     f"select count(*) from obtener_notificaciones(); select 'hoy='||count(*) from notificaciones "
     f"where referencia_id = {PR702} and fecha_aviso = {HOY_HMO}", contiene="hoy=1")
# Un ADMIN no recibe avisos; el que tuviera de antes de la migración se cierra.
ADMIN = "55555555-5555-5555-5555-555555555555"
admin(f"insert into auth.users values ('{ADMIN}'); "
      f"insert into usuarios (id, nombre, rol, campus_id) values ('{ADMIN}', 'Ana Ruiz', 'ADMIN', {CEN_ID}); "
      f"insert into notificaciones (usuario_id, tipo, titulo, mensaje, referencia_tipo, referencia_id, fecha_aviso) "
      f"values ('{ADMIN}', 'PRESTAMO_VENCIDO', 'Préstamo vencido', 'Aviso anterior', 'prestamos', {PR702}, {HOY_HMO})")
caso("HU10 E4", "Un ADMIN no recibe avisos de vencidos", ADMIN,
     "select 'avisos='||count(*) from obtener_notificaciones()", contiene="avisos=0")
caso("HU10 E4", "No se le crean y el que tenía queda cerrado", None,
     f"select count(*)||'|'||bool_and(leida_en is not null) from notificaciones where usuario_id = '{ADMIN}'",
     contiene="1|true")

# marcar_notificaciones_leidas: la supervisora tiene sin leer el de ACT-702 y dos más.
admin(f"insert into notificaciones (usuario_id, tipo, titulo, mensaje, referencia_tipo, referencia_id, fecha_aviso) "
      f"values ('{SUP}', 'PRESTAMO_VENCIDO', 'Préstamo vencido', 'Uno', 'prestamos', 900001, {HOY_HMO}), "
      f"('{SUP}', 'PRESTAMO_VENCIDO', 'Préstamo vencido', 'Dos', 'prestamos', 900002, {HOY_HMO})")
AVISO_SUP = admin(f"select id from notificaciones where usuario_id = '{SUP}' and referencia_id = 900001")
AVISO_CEN = admin(f"select id from notificaciones where usuario_id = '{CEN}' and referencia_id = {PR702} "
                  f"and fecha_aviso = {HOY_HMO}")
def marcar(arg=""):
    return f"select actualizadas||'|'||no_leidas from marcar_notificaciones_leidas({arg})"
caso("HU10 E4", "Marcar uno: 1 marcado y quedan 2", SUP, marcar(AVISO_SUP), contiene="1|2")
LEIDA_SUP = admin(f"select leida_en from notificaciones where id = {AVISO_SUP}")
caso("HU10 E4", "Marcar de nuevo el mismo no cuenta", SUP, marcar(AVISO_SUP), contiene="0|2")
caso("HU10 E4", "Y conserva la fecha en que se leyó", None,
     f"select 'misma_fecha='||(leida_en = '{LEIDA_SUP}'::timestamptz) from notificaciones where id = {AVISO_SUP}",
     contiene="misma_fecha=true")
caso("Seg", "Un aviso de otra persona no se marca y no se revela", SUP, marcar(AVISO_CEN), contiene="0|2")
caso("Seg", "El aviso de la otra persona sigue sin leer", None,
     f"select 'sin_leer='||(leida_en is null) from notificaciones where id = {AVISO_CEN}", contiene="sin_leer=true")
caso("HU10 E4", "Un id que no existe no marca nada", SUP, marcar("999999"), contiene="0|2")
caso("HU10 E4", "Sin id marca todos los suyos", SUP, marcar(), contiene="2|0")
caso("Seg", "Marcar todos no toca los avisos de los demás", CEN,
     "select 'sin_leer='||count(*) from notificaciones where leida_en is null", contiene="sin_leer=1")
caso("HU10 E4", "Leído hoy, al abrir de nuevo no se vuelve a crear", SUP,
     "select 'avisos='||count(*) from obtener_notificaciones()", contiene="avisos=0")
caso("Seg", "Sin sesión no se marcan avisos", "anon", marcar(), espera="permission denied")
caso("Seg", "Un usuario desactivado no marca avisos", None,
     f"begin; update usuarios set activo = false where id = '{CEN}'; "
     f"set local role authenticated; set local request.jwt.claim.sub = '{CEN}'; "
     f"{marcar()}; rollback", espera="SIN_PERMISO")

# ---------- HU10: estados con sus días y búsqueda entre campus ----------
# Cada caso mueve la fecha prevista de ACT-700 (Centro, prestado a Juan) y la deshace con
# rollback. Muestra seguimiento|días restantes|días de retraso ("-" = sin valor).
def dias_si_vence(cuando, consulta="vista"):
    columnas = ("seguimiento||'|'||coalesce(dias_restantes::text, '-')||'|'||"
                "coalesce(dias_retraso::text, '-')")
    origen = ("vista_seguimiento_prestamos where activo_id = " + str(A70[0]) if consulta == "vista"
              else "buscar_prestamos('ACT-700')")
    return (f"begin; update prestamos set fecha_prevista = v.f, prestado_en = v.f - interval '3 days' "
            f"from (select ({cuando}) as f) v where activo_id = {A70[0]} and estado = 'ACTIVO'; "
            f"set local role authenticated; set local request.jwt.claim.sub = '{CEN}'; "
            f"select {columnas} from {origen}; rollback")
def en_hmo(dias, hora):
    return (f"((now() at time zone 'America/Hermosillo')::date + {dias} + time '{hora}') "
            f"at time zone 'America/Hermosillo'")
caso("HU10 E2", "Vence en 5 días: vigente con 5 días restantes y sin retraso", None,
     dias_si_vence(en_hmo(5, '12:00')), contiene="VIGENTE|5|-")
caso("HU10 E3", "Vence hoy antes de medianoche: próximo a vencer con 0 días restantes", None,
     dias_si_vence(en_hmo(0, '23:59:59')), contiene="PROXIMO_A_VENCER|0|-")
caso("HU10 E1", "Venció ayer a las 23:59: vencido con 1 día de retraso y sin días restantes", None,
     dias_si_vence(en_hmo(-1, '23:59')), contiene="VENCIDO|-|1")
caso("HU10 E1", "Venció hace 10 días: vencido con 10 días de retraso", None,
     dias_si_vence(en_hmo(-10, '09:00')), contiene="VENCIDO|-|10")
caso("HU10 E5", "La búsqueda devuelve el mismo estado y días que la vista", None,
     dias_si_vence(en_hmo(-3, '09:00'), consulta="busqueda"), contiene="VENCIDO|-|3")
caso("HU10 E5", "La búsqueda de un próximo a vencer trae sus días restantes", None,
     dias_si_vence(en_hmo(1, '08:00'), consulta="busqueda"), contiene="PROXIMO_A_VENCER|1|-")

# Náinari no ve los préstamos de Centro con ningún criterio de búsqueda.
caso("Seg", "Náinari no encuentra un préstamo de Centro por código", NAI,
     buscar_prestamos("'ACT-702'"), contiene="[]")
caso("Seg", "Náinari no encuentra los préstamos de Juan (Centro) por solicitante", NAI,
     buscar_prestamos("'juan perez soto'"), contiene="[]")
caso("Seg", "Náinari tampoco los ve consultando la vista directamente", NAI,
     f"select 'centro='||count(*) from vista_seguimiento_prestamos where campus_id = {CEN_ID}",
     contiene="centro=0")
caso("HU10 E5", "Centro sí encuentra el mismo préstamo por código y por solicitante", CEN,
     buscar_prestamos("'juan perez'", "'{VENCIDO}'"), contiene="[ACT-702]")

# ---------- HU11: comentarios en el detalle (AI-126) ----------
caso("HU8", "Taladro para probar el comentario", CEN,
     activo('ACT-204', 'Taladro de banco', 'DP-10', 'DP-10-1'), contiene="DISPONIBLE")
ACT204 = admin("select id from activos where codigo='ACT-204'")
caso("HU8", "Comentario de herramienta de 256 caracteres: lo rechaza el CHECK de 255", CEN,
     f"select estado from crear_boleta(p_herramientas=>'[{{\"activo_id\":{ACT204},\"dias_prestamo\":2,\"comentario\":\"{'a' * 256}\"}}]', "
     f"p_trabajador_id=>{MARIA}, {FIRMAS})", espera="boletas_herramientas_comentario_ck")
caso("HU8", "La entrega guarda el comentario del material y el de la herramienta", CEN,
     f"select estado from crear_boleta(p_materiales=>'[{{\"producto_id\":{P3},\"cantidad\":1,\"comentario\":\"Talla M\"}}]', "
     f"p_herramientas=>'[{{\"activo_id\":{ACT204},\"dias_prestamo\":2,\"comentario\":\"  Con brocas  \"}}]', "
     f"p_trabajador_id=>{MARIA}, p_numero_solicitud=>'COMENTARIOS', {FIRMAS})", contiene="ENTREGADA")
caso("HU11 E4", "El detalle trae los comentarios y la boleta no es importada", CEN,
     "select (d.materiales->0->>'comentario')||'|'||(d.herramientas->0->>'comentario')||'|'||d.importada "
     "from vista_detalle_boleta d join boletas b on b.id=d.boleta_id where b.numero_solicitud='COMENTARIOS'",
     contiene="Talla M|Con brocas|false")

cuadre = admin("""select count(*) from existencias e where e.cantidad <>
  (select coalesce(sum(m.cantidad),0) from movimientos_inventario m where m.producto_id=e.producto_id and m.ubicacion_id=e.ubicacion_id)""")
resultados.append((cuadre == "0", "Kardex", "Saldo = suma del historial en cada ubicación", f"descuadres: {cuadre}"))

fallas = 0
for paso, hu, desc, out in resultados:
    fallas += not paso
    print(f"{'PASA ' if paso else 'FALLA'} | {hu:8} | {desc}" + ("" if paso else f"\n        -> {out}"))
print(f"\n{len(resultados) - fallas}/{len(resultados)} casos pasan")
sys.exit(1 if fallas else 0)
