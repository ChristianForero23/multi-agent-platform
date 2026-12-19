# =============================================================================
# test_func_data.ps1 — Manual tests for func-data
# Run from PowerShell:
#   .\test_func_data.ps1
# =============================================================================

$KEY  = "<REPLACE_SECRET>"
$BASE = "https://func-woodgrove-aquaflow-poc-dev-003-data.azurewebsites.net/api"

function Invoke-Endpoint {
    param([string]$Label, [string]$Url)
    Write-Host "`n==============================" -ForegroundColor Cyan
    Write-Host " $Label" -ForegroundColor Cyan
    Write-Host " $Url" -ForegroundColor DarkGray
    Write-Host "==============================" -ForegroundColor Cyan
    try {
        $resp = Invoke-WebRequest $Url -UseBasicParsing
        $resp.Content | ConvertFrom-Json | ConvertTo-Json -Depth 6
    } catch {
        $reader = [System.IO.StreamReader]::new($_.Exception.Response.GetResponseStream())
        Write-Host "ERROR $($_.Exception.Response.StatusCode): $($reader.ReadToEnd())" -ForegroundColor Red
    }
}

# -----------------------------------------------------------------------------
# 1. HEALTH
# -----------------------------------------------------------------------------
Invoke-Endpoint "HEALTH" `
    "$BASE/health?code=$KEY"

# -----------------------------------------------------------------------------
# 2. MOREA — Measurements (last 3 for a station)
# -----------------------------------------------------------------------------
Invoke-Endpoint "MOREA MEASUREMENTS — ESTACION.1, last 3" `
    "$BASE/morea/mediciones?code=$KEY&estacion=ESTACION.1&limit=3"

# -----------------------------------------------------------------------------
# 3. MOREA — Measurements with a date range
# -----------------------------------------------------------------------------
Invoke-Endpoint "MOREA MEASUREMENTS — ESTACION.1, January 2026" `
    "$BASE/morea/mediciones?code=$KEY&estacion=ESTACION.1&fecha_inicio=2026-01-01&fecha_fin=2026-01-31&limit=5"

# -----------------------------------------------------------------------------
# 4. MOREA — Schedules (all stations)
# -----------------------------------------------------------------------------
Invoke-Endpoint "MOREA SCHEDULES — all stations" `
    "$BASE/morea/horarios?code=$KEY"

# -----------------------------------------------------------------------------
# 5. MOREA — Schedules for a specific station
# -----------------------------------------------------------------------------
Invoke-Endpoint "MOREA SCHEDULES — ESTACION.4" `
    "$BASE/morea/horarios?code=$KEY&estacion=ESTACION.4"

# -----------------------------------------------------------------------------
# 6. MOREA — Statistical summary (aggregation)
# -----------------------------------------------------------------------------
Invoke-Endpoint "MOREA SUMMARY — ESTACION.1 (all data)" `
    "$BASE/morea/mediciones/resumen?code=$KEY&estacion=ESTACION.1"

Invoke-Endpoint "MOREA SUMMARY — ESTACION.1, first half of 2026" `
    "$BASE/morea/mediciones/resumen?code=$KEY&estacion=ESTACION.1&fecha_inicio=2026-01-01&fecha_fin=2026-06-30"

# -----------------------------------------------------------------------------
# 7. MOREA — Monthly averages
# -----------------------------------------------------------------------------
Invoke-Endpoint "MOREA BY MONTH — ESTACION.1, year 2026" `
    "$BASE/morea/mediciones/por_mes?code=$KEY&estacion=ESTACION.1&anio=2026"

Invoke-Endpoint "MOREA BY MONTH — ESTACION.1, all years" `
    "$BASE/morea/mediciones/por_mes?code=$KEY&estacion=ESTACION.1"

# -----------------------------------------------------------------------------
# 8. DATALOGGERS — Raw records
# -----------------------------------------------------------------------------
Invoke-Endpoint "DATALOGGERS — DL-003, last 3" `
    "$BASE/dataloggers?code=$KEY&datalogger=DL-003&limit=3"

Invoke-Endpoint "DATALOGGERS — department LIMA, last 5" `
    "$BASE/dataloggers?code=$KEY&departamento=LIMA&limit=5"

Invoke-Endpoint "DATALOGGERS — DL-003, December 2025" `
    "$BASE/dataloggers?code=$KEY&datalogger=DL-003&fecha_inicio=2025-12-01&fecha_fin=2025-12-31&limit=5"

# -----------------------------------------------------------------------------
# 9. DATALOGGERS — Statistical summary
# -----------------------------------------------------------------------------
Invoke-Endpoint "DATALOGGERS SUMMARY — DL-003 (all data)" `
    "$BASE/dataloggers/resumen?code=$KEY&datalogger=DL-003"

Invoke-Endpoint "DATALOGGERS SUMMARY — DL-003, December 2025" `
    "$BASE/dataloggers/resumen?code=$KEY&datalogger=DL-003&fecha_inicio=2025-12-01&fecha_fin=2025-12-31"

# -----------------------------------------------------------------------------
# 10. INTERRUPCIONES — (table not loaded yet, a controlled error is expected)
# -----------------------------------------------------------------------------
Invoke-Endpoint "INTERRUPCIONES — expected error 500 (table pending)" `
    "$BASE/interrupciones?code=$KEY&limit=3"

Write-Host "`n=============================="  -ForegroundColor Green
Write-Host " Tests finished"                   -ForegroundColor Green
Write-Host "=============================="    -ForegroundColor Green
