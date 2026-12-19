import json
import logging
import os
from contextlib import contextmanager
from datetime import date, datetime, time
from decimal import Decimal

import azure.functions as func
import psycopg2
import psycopg2.extras

app = func.FunctionApp(http_auth_level=func.AuthLevel.FUNCTION)

SCHEMA = "aquaflow_data"

# ---------------------------------------------------------------------------
# DB connection
# ---------------------------------------------------------------------------
def get_conn():
    return psycopg2.connect(
        host=os.environ["POSTGRES_HOST"],
        port=5432,
        dbname=os.environ["POSTGRES_DB"],
        user=os.environ["POSTGRES_USER"],
        password=os.environ["POSTGRES_PASSWORD"],
        sslmode="require",
        connect_timeout=10,
    )

@contextmanager
def db_cursor():
    conn = get_conn()
    try:
        with conn.cursor(cursor_factory=psycopg2.extras.RealDictCursor) as cur:
            yield cur
        conn.commit()
    finally:
        conn.close()

def serial(obj):
    if isinstance(obj, (date, datetime)):
        return obj.isoformat()
    if isinstance(obj, time):
        return str(obj)
    if isinstance(obj, Decimal):
        return float(obj)
    raise TypeError(f"Not serializable: {type(obj)}")

def ok(data, status=200):
    return func.HttpResponse(
        json.dumps(data, default=serial),
        status_code=status,
        mimetype="application/json",
    )

def err(msg, status=400):
    return func.HttpResponse(
        json.dumps({"error": msg}),
        status_code=status,
        mimetype="application/json",
    )

# SQL fragment that filters MOREA measurements to within the supply schedule.
# Schedule format in the DB: "07:20 - 10:00"
_HORARIO_FILTER = """
    (
        (h.horario_1 IS NOT NULL AND (m.fechahora::time) BETWEEN
            CAST(SPLIT_PART(h.horario_1, ' - ', 1) AS TIME) AND
            CAST(SPLIT_PART(h.horario_1, ' - ', 2) AS TIME))
        OR (h.horario_2 IS NOT NULL AND (m.fechahora::time) BETWEEN
            CAST(SPLIT_PART(h.horario_2, ' - ', 1) AS TIME) AND
            CAST(SPLIT_PART(h.horario_2, ' - ', 2) AS TIME))
        OR (h.horario_3 IS NOT NULL AND (m.fechahora::time) BETWEEN
            CAST(SPLIT_PART(h.horario_3, ' - ', 1) AS TIME) AND
            CAST(SPLIT_PART(h.horario_3, ' - ', 2) AS TIME))
    )
"""

# ---------------------------------------------------------------------------
# GET /api/morea/mediciones
# Query params: estacion, fecha_inicio, fecha_fin, cloro_min, cloro_max,
#               limit (default 500), filtrar_horario (default true)
# ---------------------------------------------------------------------------
@app.route(route="morea/mediciones", methods=["GET"])
def morea_mediciones(req: func.HttpRequest) -> func.HttpResponse:
    estacion        = req.params.get("estacion")
    fecha_inicio    = req.params.get("fecha_inicio")
    fecha_fin       = req.params.get("fecha_fin")
    cloro_min       = req.params.get("cloro_min")
    cloro_max       = req.params.get("cloro_max")
    limit           = min(int(req.params.get("limit", 500)), 5000)
    filtrar_horario = req.params.get("filtrar_horario", "true").lower() != "false"

    if filtrar_horario:
        sql = f"""
            SELECT m.*
            FROM {SCHEMA}.morea_mediciones m
            JOIN {SCHEMA}.morea_horarios h ON m.estacion = h.estacion
            WHERE {_HORARIO_FILTER}
        """
        alias = "m."
    else:
        sql = f"SELECT * FROM {SCHEMA}.morea_mediciones WHERE 1=1"
        alias = ""

    params = []
    if estacion:
        sql += f" AND {alias}estacion = %s"
        params.append(estacion)
    if fecha_inicio:
        sql += f" AND {alias}fecha >= %s"
        params.append(fecha_inicio)
    if fecha_fin:
        sql += f" AND {alias}fecha <= %s"
        params.append(fecha_fin)
    if cloro_min:
        sql += f" AND {alias}cloro >= %s"
        params.append(float(cloro_min))
    if cloro_max:
        sql += f" AND {alias}cloro <= %s"
        params.append(float(cloro_max))
    sql += f" ORDER BY {alias}fechahora DESC LIMIT %s"
    params.append(limit)

    try:
        with db_cursor() as cur:
            cur.execute(sql, params)
            rows = cur.fetchall()
        return ok({"count": len(rows), "data": [dict(r) for r in rows]})
    except Exception as e:
        logging.exception("morea_mediciones error")
        return err(str(e), 500)


# ---------------------------------------------------------------------------
# GET /api/morea/horarios
# Query params: estacion (optional)
# ---------------------------------------------------------------------------
@app.route(route="morea/horarios", methods=["GET"])
def morea_horarios(req: func.HttpRequest) -> func.HttpResponse:
    estacion = req.params.get("estacion")

    sql = f"SELECT * FROM {SCHEMA}.morea_horarios WHERE 1=1"
    params = []
    if estacion:
        sql += " AND estacion = %s"
        params.append(estacion)
    sql += " ORDER BY estacion"

    try:
        with db_cursor() as cur:
            cur.execute(sql, params)
            rows = cur.fetchall()
        return ok({"count": len(rows), "data": [dict(r) for r in rows]})
    except Exception as e:
        logging.exception("morea_horarios error")
        return err(str(e), 500)


# ---------------------------------------------------------------------------
# GET /api/morea/mediciones/resumen
# Aggregated statistics per station and period, filtered by schedule
# Query params: estacion (req), fecha_inicio, fecha_fin, cloro_min, cloro_max,
#               filtrar_horario (default true)
# ---------------------------------------------------------------------------
@app.route(route="morea/mediciones/resumen", methods=["GET"])
def morea_mediciones_resumen(req: func.HttpRequest) -> func.HttpResponse:
    estacion        = req.params.get("estacion")
    fecha_inicio    = req.params.get("fecha_inicio")
    fecha_fin       = req.params.get("fecha_fin")
    cloro_min       = req.params.get("cloro_min")
    cloro_max       = req.params.get("cloro_max")
    filtrar_horario = req.params.get("filtrar_horario", "true").lower() != "false"

    if filtrar_horario:
        sql = f"""
            SELECT
                m.estacion,
                COUNT(*)                            AS total_registros,
                ROUND(AVG(m.cloro)::numeric, 4)     AS promedio_cloro,
                ROUND(MAX(m.cloro)::numeric, 4)     AS max_cloro,
                ROUND(MIN(m.cloro)::numeric, 4)     AS min_cloro,
                ROUND(AVG(m.ph)::numeric, 4)        AS promedio_ph,
                ROUND(MAX(m.ph)::numeric, 4)        AS max_ph,
                ROUND(MIN(m.ph)::numeric, 4)        AS min_ph,
                ROUND(AVG(m.temperatura)::numeric, 2) AS promedio_temperatura,
                MIN(m.fecha)                        AS fecha_desde,
                MAX(m.fecha)                        AS fecha_hasta
            FROM {SCHEMA}.morea_mediciones m
            JOIN {SCHEMA}.morea_horarios h ON m.estacion = h.estacion
            WHERE {_HORARIO_FILTER}
        """
        alias = "m."
    else:
        sql = f"""
            SELECT
                estacion,
                COUNT(*)                        AS total_registros,
                ROUND(AVG(cloro)::numeric, 4)   AS promedio_cloro,
                ROUND(MAX(cloro)::numeric, 4)   AS max_cloro,
                ROUND(MIN(cloro)::numeric, 4)   AS min_cloro,
                ROUND(AVG(ph)::numeric, 4)      AS promedio_ph,
                ROUND(MAX(ph)::numeric, 4)      AS max_ph,
                ROUND(MIN(ph)::numeric, 4)      AS min_ph,
                ROUND(AVG(temperatura)::numeric, 2) AS promedio_temperatura,
                MIN(fecha)                      AS fecha_desde,
                MAX(fecha)                      AS fecha_hasta
            FROM {SCHEMA}.morea_mediciones
            WHERE 1=1
        """
        alias = ""

    params = []
    if estacion:
        sql += f" AND {alias}estacion = %s"
        params.append(estacion)
    if fecha_inicio:
        sql += f" AND {alias}fecha >= %s"
        params.append(fecha_inicio)
    if fecha_fin:
        sql += f" AND {alias}fecha <= %s"
        params.append(fecha_fin)
    if cloro_min:
        sql += f" AND {alias}cloro >= %s"
        params.append(float(cloro_min))
    if cloro_max:
        sql += f" AND {alias}cloro <= %s"
        params.append(float(cloro_max))
    sql += f" GROUP BY {alias}estacion ORDER BY {alias}estacion" if filtrar_horario else " GROUP BY estacion ORDER BY estacion"

    try:
        with db_cursor() as cur:
            cur.execute(sql, params)
            rows = cur.fetchall()
        if not rows:
            return ok({"resultado": "No data for the given filters."})
        # If a specific station was requested, return a single object; otherwise, a list
        if estacion:
            return ok(dict(rows[0]))
        return ok({"count": len(rows), "data": [dict(r) for r in rows]})
    except Exception as e:
        logging.exception("morea_mediciones_resumen error")
        return err(str(e), 500)


# ---------------------------------------------------------------------------
# GET /api/morea/mediciones/por_mes
# Monthly averages per station, filtered by schedule
# Query params: estacion (req), anio, filtrar_horario (default true)
# ---------------------------------------------------------------------------
@app.route(route="morea/mediciones/por_mes", methods=["GET"])
def morea_mediciones_por_mes(req: func.HttpRequest) -> func.HttpResponse:
    estacion        = req.params.get("estacion")
    anio            = req.params.get("anio")
    filtrar_horario = req.params.get("filtrar_horario", "true").lower() != "false"

    if not estacion:
        return err("Required parameter: estacion")

    if filtrar_horario:
        sql = f"""
            SELECT
                m.mes,
                m.mes_num,
                COUNT(*)                            AS total_registros,
                ROUND(AVG(m.cloro)::numeric, 4)     AS promedio_cloro,
                ROUND(MAX(m.cloro)::numeric, 4)     AS max_cloro,
                ROUND(MIN(m.cloro)::numeric, 4)     AS min_cloro,
                ROUND(AVG(m.ph)::numeric, 4)        AS promedio_ph,
                ROUND(AVG(m.temperatura)::numeric, 2) AS promedio_temperatura
            FROM {SCHEMA}.morea_mediciones m
            JOIN {SCHEMA}.morea_horarios h ON m.estacion = h.estacion
            WHERE {_HORARIO_FILTER}
            AND m.estacion = %s
        """
        alias = "m."
    else:
        sql = f"""
            SELECT
                mes, mes_num,
                COUNT(*)                        AS total_registros,
                ROUND(AVG(cloro)::numeric, 4)   AS promedio_cloro,
                ROUND(MAX(cloro)::numeric, 4)   AS max_cloro,
                ROUND(MIN(cloro)::numeric, 4)   AS min_cloro,
                ROUND(AVG(ph)::numeric, 4)      AS promedio_ph,
                ROUND(AVG(temperatura)::numeric, 2) AS promedio_temperatura
            FROM {SCHEMA}.morea_mediciones
            WHERE estacion = %s
        """
        alias = ""

    params = [estacion]
    if anio:
        sql += f" AND EXTRACT(YEAR FROM {alias}fecha) = %s"
        params.append(int(anio))
    grp = "m.mes, m.mes_num" if filtrar_horario else "mes, mes_num"
    sql += f" GROUP BY {grp} ORDER BY {('m.' if filtrar_horario else '')}mes_num"

    try:
        with db_cursor() as cur:
            cur.execute(sql, params)
            rows = cur.fetchall()
        return ok({"estacion": estacion, "meses": [dict(r) for r in rows]})
    except Exception as e:
        logging.exception("morea_mediciones_por_mes error")
        return err(str(e), 500)


# ---------------------------------------------------------------------------
# GET /api/morea/estaciones
# Lists all MOREA stations with their data range
# ---------------------------------------------------------------------------
@app.route(route="morea/estaciones", methods=["GET"])
def morea_estaciones(req: func.HttpRequest) -> func.HttpResponse:
    sql = f"""
        SELECT
            estacion,
            COUNT(*)    AS total_registros,
            MIN(fecha)  AS fecha_desde,
            MAX(fecha)  AS fecha_hasta
        FROM {SCHEMA}.morea_mediciones
        GROUP BY estacion
        ORDER BY estacion
    """
    try:
        with db_cursor() as cur:
            cur.execute(sql)
            rows = cur.fetchall()
        return ok({"count": len(rows), "data": [dict(r) for r in rows]})
    except Exception as e:
        logging.exception("morea_estaciones error")
        return err(str(e), 500)


# ---------------------------------------------------------------------------
# GET /api/dataloggers
# Query params: datalogger, fecha_inicio, fecha_fin, departamento, distrito,
#               ep, presion_min, presion_max, continuidad (0/1), limit (def 500)
# ---------------------------------------------------------------------------
@app.route(route="dataloggers", methods=["GET"])
def dataloggers(req: func.HttpRequest) -> func.HttpResponse:
    dl           = req.params.get("datalogger")
    fecha_inicio = req.params.get("fecha_inicio")
    fecha_fin    = req.params.get("fecha_fin")
    departamento = req.params.get("departamento")
    distrito     = req.params.get("distrito")
    ep           = req.params.get("ep")
    presion_min  = req.params.get("presion_min")
    presion_max  = req.params.get("presion_max")
    continuidad  = req.params.get("continuidad")
    limit        = min(int(req.params.get("limit", 500)), 5000)

    sql = f"""
        SELECT *,
               CASE WHEN presion_mca >= 5 THEN 1 ELSE 0 END AS continuidad
        FROM {SCHEMA}.dataloggers
        WHERE 1=1
    """
    params = []
    if dl:
        sql += " AND datalogger = %s"
        params.append(dl)
    if fecha_inicio:
        sql += " AND fecha >= %s"
        params.append(fecha_inicio)
    if fecha_fin:
        sql += " AND fecha <= %s"
        params.append(fecha_fin)
    if departamento:
        sql += " AND departamento ILIKE %s"
        params.append(f"%{departamento}%")
    if distrito:
        sql += " AND distrito ILIKE %s"
        params.append(f"%{distrito}%")
    if ep:
        sql += " AND ep ILIKE %s"
        params.append(f"%{ep}%")
    if presion_min:
        sql += " AND presion_mca >= %s"
        params.append(float(presion_min))
    if presion_max:
        sql += " AND presion_mca <= %s"
        params.append(float(presion_max))
    if continuidad is not None:
        if continuidad == "1":
            sql += " AND presion_mca >= 5"
        elif continuidad == "0":
            sql += " AND presion_mca < 5"
    sql += " ORDER BY fecha DESC, hora DESC LIMIT %s"
    params.append(limit)

    try:
        with db_cursor() as cur:
            cur.execute(sql, params)
            rows = cur.fetchall()
        return ok({"count": len(rows), "data": [dict(r) for r in rows]})
    except Exception as e:
        logging.exception("dataloggers error")
        return err(str(e), 500)


# ---------------------------------------------------------------------------
# GET /api/dataloggers/catalogo
# Lists dataloggers with location and data range
# ---------------------------------------------------------------------------
@app.route(route="dataloggers/catalogo", methods=["GET"])
def dataloggers_catalogo(req: func.HttpRequest) -> func.HttpResponse:
    departamento = req.params.get("departamento")

    sql = f"""
        SELECT
            datalogger, departamento, distrito, ep, macro,
            COUNT(*)    AS total_registros,
            MIN(fecha)  AS fecha_desde,
            MAX(fecha)  AS fecha_hasta
        FROM {SCHEMA}.dataloggers
        WHERE 1=1
    """
    params = []
    if departamento:
        sql += " AND departamento ILIKE %s"
        params.append(f"%{departamento}%")
    sql += " GROUP BY datalogger, departamento, distrito, ep, macro ORDER BY datalogger"

    try:
        with db_cursor() as cur:
            cur.execute(sql, params)
            rows = cur.fetchall()
        return ok({"count": len(rows), "data": [dict(r) for r in rows]})
    except Exception as e:
        logging.exception("dataloggers_catalogo error")
        return err(str(e), 500)


# ---------------------------------------------------------------------------
# GET /api/dataloggers/resumen
# Pressure statistics + continuity hours (pressure >= 5 mca)
# Query params: datalogger (opt), departamento, distrito, ep, fecha_inicio, fecha_fin
# ---------------------------------------------------------------------------
@app.route(route="dataloggers/resumen", methods=["GET"])
def dataloggers_resumen(req: func.HttpRequest) -> func.HttpResponse:
    dl           = req.params.get("datalogger")
    departamento = req.params.get("departamento")
    distrito     = req.params.get("distrito")
    ep           = req.params.get("ep")
    fecha_inicio = req.params.get("fecha_inicio")
    fecha_fin    = req.params.get("fecha_fin")

    sql = f"""
        SELECT
            datalogger, departamento, distrito, ep, macro,
            COUNT(*)                                    AS total_registros,
            ROUND(AVG(CASE WHEN presion_mca >= 5 THEN presion_mca END)::numeric, 4) AS promedio_presion,
            ROUND(AVG(presion_mca)::numeric, 4)         AS promedio_presion_real,
            ROUND(MAX(presion_mca)::numeric, 4)         AS max_presion,
            ROUND(MIN(CASE WHEN presion_mca >= 5 THEN presion_mca END)::numeric, 4) AS min_presion,
            ROUND(STDDEV(presion_mca)::numeric, 4)      AS stddev_presion,
            SUM(CASE WHEN presion_mca >= 5 THEN 0.5 ELSE 0 END) AS horas_continuidad,
            ROUND(
                100.0 * SUM(CASE WHEN presion_mca >= 5 THEN 1 ELSE 0 END)
                / NULLIF(COUNT(*), 0), 2
            )                                           AS pct_continuidad,
            MIN(fecha)                                  AS fecha_desde,
            MAX(fecha)                                  AS fecha_hasta
        FROM {SCHEMA}.dataloggers
        WHERE 1=1
    """
    params = []
    if dl:
        sql += " AND datalogger = %s"
        params.append(dl)
    if departamento:
        sql += " AND departamento ILIKE %s"
        params.append(f"%{departamento}%")
    if distrito:
        sql += " AND distrito ILIKE %s"
        params.append(f"%{distrito}%")
    if ep:
        sql += " AND ep ILIKE %s"
        params.append(f"%{ep}%")
    if fecha_inicio:
        sql += " AND fecha >= %s"
        params.append(fecha_inicio)
    if fecha_fin:
        sql += " AND fecha <= %s"
        params.append(fecha_fin)
    sql += " GROUP BY datalogger, departamento, distrito, ep, macro ORDER BY datalogger"

    try:
        with db_cursor() as cur:
            cur.execute(sql, params)
            rows = cur.fetchall()
        if not rows:
            return ok({"resultado": "No data for the given filters."})
        if dl:
            return ok(dict(rows[0]))
        return ok({"count": len(rows), "data": [dict(r) for r in rows]})
    except Exception as e:
        logging.exception("dataloggers_resumen error")
        return err(str(e), 500)


# ---------------------------------------------------------------------------
# GET /api/interrupciones
# Query params: region, departamento, provincia, distrito, ep, mes, anio,
#               tipo, duracion_min, duracion_max, activas (true/false),
#               fecha_activa (YYYY-MM-DD, filtra activas ese dia: inicio<=fecha<=fin),
#               limit (default 200)
# ---------------------------------------------------------------------------
@app.route(route="interrupciones", methods=["GET"])
def interrupciones(req: func.HttpRequest) -> func.HttpResponse:
    region       = req.params.get("region")
    departamento = req.params.get("departamento")
    provincia    = req.params.get("provincia")
    distrito     = req.params.get("distrito")
    ep           = req.params.get("ep")
    mes          = req.params.get("mes")
    anio         = req.params.get("anio")
    tipo         = req.params.get("tipo")
    duracion_min = req.params.get("duracion_min")
    duracion_max = req.params.get("duracion_max")
    activas      = req.params.get("activas")
    fecha_activa = req.params.get("fecha_activa")
    limit        = min(int(req.params.get("limit", 200)), 2000)

    sql = f"SELECT * FROM {SCHEMA}.interrupciones WHERE 1=1"
    params = []
    if region:
        sql += " AND region ILIKE %s"
        params.append(f"%{region}%")
    if departamento:
        sql += " AND departamento ILIKE %s"
        params.append(f"%{departamento}%")
    if provincia:
        sql += " AND provincia ILIKE %s"
        params.append(f"%{provincia}%")
    if distrito:
        sql += " AND distrito ILIKE %s"
        params.append(f"%{distrito}%")
    if ep:
        sql += " AND ep ILIKE %s"
        params.append(f"%{ep}%")
    if mes:
        sql += " AND mes ILIKE %s"
        params.append(f"%{mes}%")
    if anio:
        sql += " AND anio = %s"
        params.append(int(anio))
    if tipo:
        sql += " AND tipo_interrupcion ILIKE %s"
        params.append(f"%{tipo}%")
    if duracion_min:
        sql += " AND duracion_h >= %s"
        params.append(float(duracion_min))
    if duracion_max:
        sql += " AND duracion_h <= %s"
        params.append(float(duracion_max))
    if fecha_activa:
        sql += " AND inicio::date <= %s AND fin::date >= %s"
        params.append(fecha_activa)
        params.append(fecha_activa)
    elif activas and activas.lower() == "true":
        sql += " AND inicio <= NOW() AND fin >= NOW()"
    sql += " ORDER BY inicio DESC LIMIT %s"
    params.append(limit)

    try:
        with db_cursor() as cur:
            cur.execute(sql, params)
            rows = cur.fetchall()
        return ok({"count": len(rows), "data": [dict(r) for r in rows]})
    except Exception as e:
        logging.exception("interrupciones error")
        return err(str(e), 500)


# ---------------------------------------------------------------------------
# GET /api/interrupciones/resumen
# Query params: region, departamento, anio, mes
# ---------------------------------------------------------------------------
@app.route(route="interrupciones/resumen", methods=["GET"])
def interrupciones_resumen(req: func.HttpRequest) -> func.HttpResponse:
    region       = req.params.get("region")
    departamento = req.params.get("departamento")
    provincia    = req.params.get("provincia")
    distrito     = req.params.get("distrito")
    ep           = req.params.get("ep")
    anio         = req.params.get("anio")
    mes          = req.params.get("mes")
    tipo         = req.params.get("tipo")

    sql_base = f"FROM {SCHEMA}.interrupciones WHERE 1=1"
    params = []
    if region:
        sql_base += " AND region ILIKE %s"
        params.append(f"%{region}%")
    if departamento:
        sql_base += " AND departamento ILIKE %s"
        params.append(f"%{departamento}%")
    if provincia:
        sql_base += " AND provincia ILIKE %s"
        params.append(f"%{provincia}%")
    if distrito:
        sql_base += " AND distrito ILIKE %s"
        params.append(f"%{distrito}%")
    if ep:
        sql_base += " AND ep ILIKE %s"
        params.append(f"%{ep}%")
    if anio:
        sql_base += " AND anio = %s"
        params.append(int(anio))
    if mes:
        sql_base += " AND mes ILIKE %s"
        params.append(f"%{mes}%")
    if tipo:
        sql_base += " AND tipo_interrupcion ILIKE %s"
        params.append(f"%{tipo}%")

    sql_general = f"""
        SELECT
            COUNT(*)                                AS total_interrupciones,
            ROUND(AVG(duracion_h)::numeric, 2)      AS promedio_duracion_h,
            ROUND(MAX(duracion_h)::numeric, 2)      AS max_duracion_h,
            SUM(n_conexiones)                       AS total_conexiones_afectadas,
            SUM(unidades_uso)                       AS total_unidades_uso_afectadas
        {sql_base}
    """
    sql_por_tipo = f"""
        SELECT tipo_interrupcion, COUNT(*) AS cantidad
        {sql_base}
        GROUP BY tipo_interrupcion ORDER BY cantidad DESC
    """
    sql_por_mes = f"""
        SELECT mes, anio, COUNT(*) AS cantidad,
               ROUND(AVG(duracion_h)::numeric, 2) AS promedio_duracion_h
        {sql_base}
        GROUP BY mes, anio, trimestre ORDER BY anio, trimestre
    """
    sql_por_cat = f"""
        SELECT duracion_cat, COUNT(*) AS cantidad
        {sql_base}
        GROUP BY duracion_cat ORDER BY cantidad DESC
    """

    try:
        with db_cursor() as cur:
            cur.execute(sql_general, params)
            general = dict(cur.fetchone())
            cur.execute(sql_por_tipo, params * 1)
            por_tipo = [dict(r) for r in cur.fetchall()]
            cur.execute(sql_por_mes, params * 1)
            por_mes = [dict(r) for r in cur.fetchall()]
            cur.execute(sql_por_cat, params * 1)
            por_categoria = [dict(r) for r in cur.fetchall()]
        return ok({
            **general,
            "por_tipo":               por_tipo,
            "por_mes":                por_mes,
            "por_categoria_duracion": por_categoria,
        })
    except Exception as e:
        logging.exception("interrupciones_resumen error")
        return err(str(e), 500)


# ---------------------------------------------------------------------------
# GET /api/health
# ---------------------------------------------------------------------------
@app.route(route="health", methods=["GET"])
def health(req: func.HttpRequest) -> func.HttpResponse:
    try:
        with db_cursor() as cur:
            cur.execute(f"SELECT COUNT(*) AS n FROM {SCHEMA}.morea_mediciones")
            row = cur.fetchone()
        return ok({"status": "ok", "morea_mediciones_count": row["n"]})
    except Exception as e:
        return err(f"DB error: {e}", 500)
