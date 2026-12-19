import json
import logging
import os

import azure.functions as func
import httpx

app = func.FunctionApp(http_auth_level=func.AuthLevel.FUNCTION)

DATA_URL = os.environ.get("DATA_FUNCTION_URL", "")
DATA_KEY = os.environ.get("DATA_FUNCTION_KEY", "")


def ok(data):
    return func.HttpResponse(json.dumps(data), status_code=200, mimetype="application/json")

def err(msg, status=400):
    return func.HttpResponse(json.dumps({"error": msg}), status_code=status, mimetype="application/json")

def data_get(path: str, params: dict) -> dict:
    if DATA_KEY:
        params["code"] = DATA_KEY
    # Drop keys whose value is None so empty parameters are not sent
    params = {k: v for k, v in params.items() if v is not None}
    with httpx.Client(timeout=30) as client:
        resp = client.get(f"{DATA_URL}/api/{path}", params=params)
        resp.raise_for_status()
        return resp.json()


# ---------------------------------------------------------------------------
# Health
# ---------------------------------------------------------------------------
@app.route(route="health", methods=["GET"])
def health(req: func.HttpRequest) -> func.HttpResponse:
    return ok({"status": "ok", "service": "func-tools"})


# ---------------------------------------------------------------------------
# Tool: listar_estaciones
# ---------------------------------------------------------------------------
@app.route(route="tools/listar_estaciones", methods=["GET"])
def listar_estaciones(req: func.HttpRequest) -> func.HttpResponse:
    try:
        raw = data_get("morea/estaciones", {})
        return ok({"estaciones": raw.get("data", []), "total": raw.get("count")})
    except Exception as e:
        logging.exception("listar_estaciones error")
        return err(str(e), 500)


# ---------------------------------------------------------------------------
# Tool: listar_dataloggers
# ---------------------------------------------------------------------------
@app.route(route="tools/listar_dataloggers", methods=["GET"])
def listar_dataloggers(req: func.HttpRequest) -> func.HttpResponse:
    departamento = req.params.get("departamento")
    params = {}
    if departamento:
        params["departamento"] = departamento
    try:
        raw = data_get("dataloggers/catalogo", params)
        return ok({"dataloggers": raw.get("data", []), "total": raw.get("count")})
    except Exception as e:
        logging.exception("listar_dataloggers error")
        return err(str(e), 500)


# ---------------------------------------------------------------------------
# Tool: calidad_agua
# Chlorine, pH and temperature measurements — filtered by supply schedule
# ---------------------------------------------------------------------------
@app.route(route="tools/calidad_agua", methods=["GET"])
def calidad_agua(req: func.HttpRequest) -> func.HttpResponse:
    estacion        = req.params.get("estacion")
    fecha_inicio    = req.params.get("fecha_inicio")
    fecha_fin       = req.params.get("fecha_fin")
    limit           = req.params.get("limit", "1")
    cloro_min       = req.params.get("cloro_min")
    cloro_max       = req.params.get("cloro_max")
    filtrar_horario = req.params.get("filtrar_horario", "true")

    params = {
        "estacion":        estacion,
        "limit":           limit,
        "filtrar_horario": filtrar_horario,
        "fecha_inicio":    fecha_inicio,
        "fecha_fin":       fecha_fin,
        "cloro_min":       cloro_min,
        "cloro_max":       cloro_max,
    }
    try:
        raw = data_get("morea/mediciones", params)
        data = raw.get("data", [])
        if not data:
            return ok({"resultado": "No measurements were found for the given filters."})
        return ok({
            "estacion":        estacion or "todas",
            "total_registros": raw.get("count"),
            "filtrado_por_horario_abastecimiento": filtrar_horario != "false",
            "registros": [
                {
                    "estacion":    r.get("estacion"),
                    "fecha":       r.get("fecha"),
                    "hora":        str(r.get("fechahora", "")),
                    "cloro":       r.get("cloro"),
                    "ph":          r.get("ph"),
                    "temperatura": r.get("temperatura"),
                }
                for r in data
            ],
        })
    except Exception as e:
        logging.exception("calidad_agua error")
        return err(str(e), 500)


# ---------------------------------------------------------------------------
# Tool: resumen_calidad_agua
# Aggregated chlorine, pH and temperature statistics — filtered by schedule
# ---------------------------------------------------------------------------
@app.route(route="tools/resumen_calidad_agua", methods=["GET"])
def resumen_calidad_agua(req: func.HttpRequest) -> func.HttpResponse:
    estacion        = req.params.get("estacion")
    fecha_inicio    = req.params.get("fecha_inicio")
    fecha_fin       = req.params.get("fecha_fin")
    cloro_min       = req.params.get("cloro_min")
    cloro_max       = req.params.get("cloro_max")
    filtrar_horario = req.params.get("filtrar_horario", "true")

    params = {
        "estacion":        estacion,
        "filtrar_horario": filtrar_horario,
        "fecha_inicio":    fecha_inicio,
        "fecha_fin":       fecha_fin,
        "cloro_min":       cloro_min,
        "cloro_max":       cloro_max,
    }
    try:
        return ok(data_get("morea/mediciones/resumen", params))
    except Exception as e:
        logging.exception("resumen_calidad_agua error")
        return err(str(e), 500)


# ---------------------------------------------------------------------------
# Tool: tendencia_mensual_calidad
# Monthly averages — filtered by supply schedule
# ---------------------------------------------------------------------------
@app.route(route="tools/tendencia_mensual_calidad", methods=["GET"])
def tendencia_mensual_calidad(req: func.HttpRequest) -> func.HttpResponse:
    estacion        = req.params.get("estacion")
    anio            = req.params.get("anio")
    filtrar_horario = req.params.get("filtrar_horario", "true")

    if not estacion:
        return err("Required parameter: estacion")

    params = {
        "estacion":        estacion,
        "filtrar_horario": filtrar_horario,
        "anio":            anio,
    }
    try:
        return ok(data_get("morea/mediciones/por_mes", params))
    except Exception as e:
        logging.exception("tendencia_mensual_calidad error")
        return err(str(e), 500)


# ---------------------------------------------------------------------------
# Tool: horario_servicio
# ---------------------------------------------------------------------------
@app.route(route="tools/horario_servicio", methods=["GET"])
def horario_servicio(req: func.HttpRequest) -> func.HttpResponse:
    estacion = req.params.get("estacion")
    params = {}
    if estacion:
        params["estacion"] = estacion
    try:
        raw = data_get("morea/horarios", params)
        return ok({"estaciones": raw.get("data", []), "total": raw.get("count")})
    except Exception as e:
        logging.exception("horario_servicio error")
        return err(str(e), 500)


# ---------------------------------------------------------------------------
# Tool: presion_datalogger
# Pressure readings with calculated continuity (pressure >= 5 mca = 1)
# ---------------------------------------------------------------------------
@app.route(route="tools/presion_datalogger", methods=["GET"])
def presion_datalogger(req: func.HttpRequest) -> func.HttpResponse:
    datalogger   = req.params.get("datalogger")
    fecha_inicio = req.params.get("fecha_inicio")
    fecha_fin    = req.params.get("fecha_fin")
    departamento = req.params.get("departamento")
    distrito     = req.params.get("distrito")
    ep           = req.params.get("ep")
    presion_min  = req.params.get("presion_min")
    presion_max  = req.params.get("presion_max")
    continuidad  = req.params.get("continuidad")
    limit        = req.params.get("limit", "100")

    params = {
        "limit":       limit,
        "datalogger":  datalogger,
        "fecha_inicio": fecha_inicio,
        "fecha_fin":   fecha_fin,
        "departamento": departamento,
        "distrito":    distrito,
        "ep":          ep,
        "presion_min": presion_min,
        "presion_max": presion_max,
        "continuidad": continuidad,
    }
    try:
        raw = data_get("dataloggers", params)
        return ok({"registros": raw.get("data", []), "total": raw.get("count")})
    except Exception as e:
        logging.exception("presion_datalogger error")
        return err(str(e), 500)


# ---------------------------------------------------------------------------
# Tool: resumen_presion
# Statistics + continuity hours for a datalogger
# ---------------------------------------------------------------------------
@app.route(route="tools/resumen_presion", methods=["GET"])
def resumen_presion(req: func.HttpRequest) -> func.HttpResponse:
    datalogger   = req.params.get("datalogger")
    departamento = req.params.get("departamento")
    distrito     = req.params.get("distrito")
    ep           = req.params.get("ep")
    fecha_inicio = req.params.get("fecha_inicio")
    fecha_fin    = req.params.get("fecha_fin")

    params = {
        "datalogger":   datalogger,
        "departamento": departamento,
        "distrito":     distrito,
        "ep":           ep,
        "fecha_inicio": fecha_inicio,
        "fecha_fin":    fecha_fin,
    }
    try:
        return ok(data_get("dataloggers/resumen", params))
    except Exception as e:
        logging.exception("resumen_presion error")
        return err(str(e), 500)


# ---------------------------------------------------------------------------
# Tool: interrupciones_zona
# ---------------------------------------------------------------------------
@app.route(route="tools/resumen_interrupciones", methods=["GET"])
def resumen_interrupciones(req: func.HttpRequest) -> func.HttpResponse:
    region       = req.params.get("region")
    departamento = req.params.get("departamento")
    provincia    = req.params.get("provincia")
    distrito     = req.params.get("distrito")
    ep           = req.params.get("ep")
    anio         = req.params.get("anio")
    mes          = req.params.get("mes")
    tipo         = req.params.get("tipo")

    params = {
        "region":       region,
        "departamento": departamento,
        "provincia":    provincia,
        "distrito":     distrito,
        "ep":           ep,
        "anio":         anio,
        "mes":          mes,
        "tipo":         tipo,
    }
    try:
        return ok(data_get("interrupciones/resumen", params))
    except Exception as e:
        logging.exception("resumen_interrupciones error")
        return err(str(e), 500)


@app.route(route="tools/interrupciones_zona", methods=["GET"])
def interrupciones_zona(req: func.HttpRequest) -> func.HttpResponse:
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
    limit        = req.params.get("limit", "100")

    params = {
        "limit":        limit,
        "region":       region,
        "departamento": departamento,
        "provincia":    provincia,
        "distrito":     distrito,
        "ep":           ep,
        "mes":          mes,
        "anio":         anio,
        "tipo":         tipo,
        "duracion_min": duracion_min,
        "duracion_max": duracion_max,
        "activas":      activas,
        "fecha_activa": fecha_activa,
    }
    try:
        raw = data_get("interrupciones", params)
        return ok({"interrupciones": raw.get("data", []), "total": raw.get("count")})
    except Exception as e:
        logging.exception("interrupciones_zona error")
        return err(str(e), 500)
