"""
Creates the aquaflow_data schema and the 8 empty tables (4 staging + 4 target) in
the Cosmos DB for PostgreSQL cluster of the new resource group.

DDL of the target tables captured by introspection of the -003 cluster (there was
no single script that created them). The staging tables come from
create_staging.py (without modifying the original).

Usage:
  python create_schema.py <postgres_host> <postgres_password>
"""
import sys
import psycopg2

def main():
    if len(sys.argv) != 3:
        print("Usage: python create_schema.py <postgres_host> <postgres_password>")
        sys.exit(1)

    host, password = sys.argv[1], sys.argv[2]

    conn = psycopg2.connect(host=host, user='citus', password=password, dbname='citus', sslmode='require')
    cur = conn.cursor()

    cur.execute("""
    CREATE SCHEMA IF NOT EXISTS aquaflow_data;

    -- ── Staging tables ──────────────────────────────────────────────────────
    CREATE TABLE IF NOT EXISTS aquaflow_data.stg_dataloggers (
        datalogger   VARCHAR, fecha DATE, hora TIME,
        presion_mca  NUMERIC, departamento VARCHAR, distrito VARCHAR,
        provincia    VARCHAR, ep VARCHAR, macro VARCHAR, continuidad SMALLINT
    );
    CREATE TABLE IF NOT EXISTS aquaflow_data.stg_morea_mediciones (
        estacion VARCHAR, cloro NUMERIC, fecha DATE, fechahora TIMESTAMP,
        mes VARCHAR, mes_num SMALLINT, ph NUMERIC, temperatura NUMERIC
    );
    CREATE TABLE IF NOT EXISTS aquaflow_data.stg_morea_horarios (
        estacion VARCHAR, horario_1 VARCHAR, horario_2 VARCHAR, horario_3 VARCHAR
    );
    CREATE TABLE IF NOT EXISTS aquaflow_data.stg_interrupciones (
        codigo TEXT, region TEXT, ep TEXT, fecha_registro TEXT,
        tipo_interrupcion TEXT, servicio_afectado TEXT, motivo TEXT, detalle_motivo TEXT,
        fecha_inicio_str TEXT, hora_inicio TEXT, fecha_fin_str TEXT, hora_fin TEXT,
        departamento TEXT, provincia TEXT, distrito TEXT, sector TEXT,
        n_conexiones INTEGER, unidades_uso INTEGER, mes TEXT, anio INTEGER,
        trimestre INTEGER, codigo_distrito TEXT, macro TEXT, trim_anio TEXT,
        conta INTEGER, inicio_str TEXT, fin_str TEXT,
        inicio TIMESTAMP, fin TIMESTAMP, duracion_h DOUBLE PRECISION, duracion_cat TEXT
    );

    -- ── Target tables (DDL captured from -003) ──────────────────────────────
    CREATE TABLE IF NOT EXISTS aquaflow_data.dataloggers (
        id           SERIAL PRIMARY KEY,
        datalogger   VARCHAR(50),
        fecha        DATE,
        hora         TIME,
        presion_mca  NUMERIC(12,7),
        departamento VARCHAR(100),
        distrito     VARCHAR(100),
        provincia    VARCHAR(100),
        ep           VARCHAR(150),
        macro        VARCHAR(100),
        continuidad  SMALLINT
    );
    CREATE TABLE IF NOT EXISTS aquaflow_data.morea_mediciones (
        id          SERIAL PRIMARY KEY,
        estacion    VARCHAR(100),
        cloro       NUMERIC(10,6),
        fecha       DATE,
        fechahora   TIMESTAMP,
        mes         VARCHAR(20),
        mes_num     SMALLINT,
        ph          NUMERIC(6,4),
        temperatura NUMERIC(6,2)
    );
    CREATE TABLE IF NOT EXISTS aquaflow_data.morea_horarios (
        id        SERIAL PRIMARY KEY,
        estacion  VARCHAR(100),
        horario_1 VARCHAR(30),
        horario_2 VARCHAR(30),
        horario_3 VARCHAR(30)
    );
    CREATE TABLE IF NOT EXISTS aquaflow_data.interrupciones (
        codigo TEXT, region TEXT, ep TEXT, fecha_registro TEXT,
        tipo_interrupcion TEXT, servicio_afectado TEXT, motivo TEXT, detalle_motivo TEXT,
        fecha_inicio_str TEXT, hora_inicio TEXT, fecha_fin_str TEXT, hora_fin TEXT,
        departamento TEXT, provincia TEXT, distrito TEXT, sector TEXT,
        n_conexiones INTEGER, unidades_uso INTEGER, mes TEXT, anio INTEGER,
        trimestre INTEGER, codigo_distrito TEXT, macro TEXT, trim_anio TEXT,
        conta INTEGER, inicio_str TEXT, fin_str TEXT,
        inicio TIMESTAMP, fin TIMESTAMP, duracion_h DOUBLE PRECISION, duracion_cat TEXT
    );
    """)
    conn.commit()

    cur.execute("SELECT table_name FROM information_schema.tables WHERE table_schema='aquaflow_data' ORDER BY 1")
    print("Tables in aquaflow_data:")
    for row in cur.fetchall():
        print(f"  aquaflow_data.{row[0]}")
    conn.close()


if __name__ == "__main__":
    main()
