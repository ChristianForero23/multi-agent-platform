@description('Name of the existing Data Factory.')
param factoryName string

@description('Manual trigger URL of the alerts Logic App (with SAS signature), resolved via listCallbackUrl().')
@secure()
param logicAppAlertUrl string

resource factory 'Microsoft.DataFactory/factories@2018-06-01' existing = {
  name: factoryName
}

// ── Helper: alert activity (Web Activity to the Logic App) ──────────────────
var alertActivity = {
  name: 'Alert_On_Failure'
  type: 'WebActivity'
  // A single condition on the LAST activity of the chain: 'Skipped' is
  // propagated automatically if any earlier activity (Copy_Bronze_To_Gold
  // or Copy_To_Staging) fails, and 'Failed' covers Insert_New_Rows failing on its
  // own. This avoids ADF's AND-across-entries behavior, which with 2+ broken dependencies
  // left gaps uncovered (see README_004.md).
  dependsOn: [
    { activity: 'Insert_New_Rows', dependencyConditions: ['Failed', 'Skipped'] }
  ]
  typeProperties: {
    url: logicAppAlertUrl
    method: 'POST'
    body: {
      value: '{"pipelineName":"@{pipeline().Pipeline}","runId":"@{pipeline().RunId}","errorMessage":"Pipeline failed","factoryName":"@{pipeline().DataFactory}","startTime":"@{pipeline().TriggerTime}"}'
      type: 'Expression'
    }
  }
}

// ── pl_ingest_dataloggers ────────────────────────────────────────────────────
resource plDataloggers 'Microsoft.DataFactory/factories/pipelines@2018-06-01' = {
  parent: factory
  name: 'pl_ingest_dataloggers'
  properties: {
    activities: [
      {
        name: 'Copy_Bronze_To_Gold'
        type: 'Copy'
        dependsOn: []
        typeProperties: {
          source: { type: 'BinarySource' }
          sink: { type: 'BinarySink' }
          enableStaging: false
        }
        inputs: [{ referenceName: 'DS_BRONZE_Dataloggers', type: 'DatasetReference' }]
        outputs: [{ referenceName: 'DS_GOLD_BIN_Dataloggers', type: 'DatasetReference' }]
      }
      {
        name: 'Copy_To_Staging'
        type: 'Copy'
        dependsOn: [{ activity: 'Copy_Bronze_To_Gold', dependencyConditions: ['Succeeded'] }]
        typeProperties: {
          source: { type: 'DelimitedTextSource' }
          sink: {
            type: 'AzurePostgreSqlSink'
            preCopyScript: 'TRUNCATE aquaflow_data.stg_dataloggers'
            writeBatchSize: 10000
          }
          enableStaging: false
          translator: {
            type: 'TabularTranslator'
            mappings: [
              { source: { name: 'datalogger' }, sink: { name: 'datalogger' } }
              { source: { name: 'fecha' }, sink: { name: 'fecha' } }
              { source: { name: 'hora' }, sink: { name: 'hora' } }
              { source: { name: 'presion_mca' }, sink: { name: 'presion_mca' } }
              { source: { name: 'departamento' }, sink: { name: 'departamento' } }
              { source: { name: 'distrito' }, sink: { name: 'distrito' } }
              { source: { name: 'provincia' }, sink: { name: 'provincia' } }
              { source: { name: 'ep' }, sink: { name: 'ep' } }
              { source: { name: 'macro' }, sink: { name: 'macro' } }
              { source: { name: 'Continuidad' }, sink: { name: 'continuidad' } }
            ]
          }
        }
        inputs: [{ referenceName: 'DS_ADLS_Dataloggers', type: 'DatasetReference' }]
        outputs: [{ referenceName: 'DS_STG_Dataloggers', type: 'DatasetReference' }]
      }
      {
        name: 'Insert_New_Rows'
        type: 'Copy'
        dependsOn: [{ activity: 'Copy_To_Staging', dependencyConditions: ['Succeeded'] }]
        typeProperties: {
          source: {
            type: 'AzurePostgreSqlSource'
            query: 'SELECT datalogger,fecha,hora,presion_mca,departamento,distrito,provincia,ep,macro,continuidad FROM aquaflow_data.stg_dataloggers WHERE fecha > (SELECT COALESCE(MAX(fecha),\'1900-01-01\'::date) FROM aquaflow_data.dataloggers)'
          }
          sink: { type: 'AzurePostgreSqlSink', writeBatchSize: 10000 }
          enableStaging: false
        }
        inputs: [{ referenceName: 'DS_STG_Dataloggers', type: 'DatasetReference' }]
        outputs: [{ referenceName: 'DS_TGT_Dataloggers', type: 'DatasetReference' }]
      }
      alertActivity
    ]
  }
}

// ── pl_ingest_morea_mediciones ───────────────────────────────────────────────
resource plMoreaMediciones 'Microsoft.DataFactory/factories/pipelines@2018-06-01' = {
  parent: factory
  name: 'pl_ingest_morea_mediciones'
  properties: {
    activities: [
      {
        name: 'Copy_Bronze_To_Gold'
        type: 'Copy'
        dependsOn: []
        typeProperties: {
          source: { type: 'BinarySource' }
          sink: { type: 'BinarySink' }
          enableStaging: false
        }
        inputs: [{ referenceName: 'DS_BRONZE_MoreaMediciones', type: 'DatasetReference' }]
        outputs: [{ referenceName: 'DS_GOLD_BIN_MoreaMediciones', type: 'DatasetReference' }]
      }
      {
        name: 'Copy_To_Staging'
        type: 'Copy'
        dependsOn: [{ activity: 'Copy_Bronze_To_Gold', dependencyConditions: ['Succeeded'] }]
        typeProperties: {
          source: { type: 'ExcelSource' }
          sink: {
            type: 'AzurePostgreSqlSink'
            preCopyScript: 'TRUNCATE aquaflow_data.stg_morea_mediciones'
            writeBatchSize: 10000
          }
          enableStaging: false
        }
        inputs: [{ referenceName: 'DS_ADLS_MoreaMediciones', type: 'DatasetReference' }]
        outputs: [{ referenceName: 'DS_STG_MoreaMediciones', type: 'DatasetReference' }]
      }
      {
        name: 'Insert_New_Rows'
        type: 'Copy'
        dependsOn: [{ activity: 'Copy_To_Staging', dependencyConditions: ['Succeeded'] }]
        typeProperties: {
          source: {
            type: 'AzurePostgreSqlSource'
            query: 'SELECT estacion,cloro,fecha,fechahora,mes,mes_num,ph,temperatura FROM aquaflow_data.stg_morea_mediciones WHERE fechahora > (SELECT COALESCE(MAX(fechahora),\'1900-01-01\'::timestamp) FROM aquaflow_data.morea_mediciones)'
          }
          sink: { type: 'AzurePostgreSqlSink', writeBatchSize: 10000 }
          enableStaging: false
        }
        inputs: [{ referenceName: 'DS_STG_MoreaMediciones', type: 'DatasetReference' }]
        outputs: [{ referenceName: 'DS_TGT_MoreaMediciones', type: 'DatasetReference' }]
      }
      alertActivity
    ]
  }
}

// ── pl_ingest_interrupciones ─────────────────────────────────────────────────
resource plInterrupciones 'Microsoft.DataFactory/factories/pipelines@2018-06-01' = {
  parent: factory
  name: 'pl_ingest_interrupciones'
  properties: {
    activities: [
      {
        name: 'Copy_Bronze_To_Gold'
        type: 'Copy'
        dependsOn: []
        typeProperties: {
          source: { type: 'BinarySource' }
          sink: { type: 'BinarySink' }
          enableStaging: false
        }
        inputs: [{ referenceName: 'DS_BRONZE_Interrupciones', type: 'DatasetReference' }]
        outputs: [{ referenceName: 'DS_GOLD_BIN_Interrupciones', type: 'DatasetReference' }]
      }
      {
        name: 'Copy_To_Staging'
        type: 'Copy'
        dependsOn: [{ activity: 'Copy_Bronze_To_Gold', dependencyConditions: ['Succeeded'] }]
        typeProperties: {
          source: { type: 'ExcelSource' }
          sink: {
            type: 'AzurePostgreSqlSink'
            preCopyScript: 'TRUNCATE aquaflow_data.stg_interrupciones'
            writeBatchSize: 10000
          }
          enableStaging: false
          translator: {
            type: 'TabularTranslator'
            mappings: [
              { source: { name: 'Codigo' }, sink: { name: 'codigo' } }
              { source: { name: 'Region' }, sink: { name: 'region' } }
              { source: { name: 'EP' }, sink: { name: 'ep' } }
              { source: { name: 'Fechaderegistropreliminar' }, sink: { name: 'fecha_registro' } }
              { source: { name: 'Tipodeinterrupcion' }, sink: { name: 'tipo_interrupcion' } }
              { source: { name: 'Servicioafectado' }, sink: { name: 'servicio_afectado' } }
              { source: { name: 'MotivodelaInterrupcion' }, sink: { name: 'motivo' } }
              { source: { name: 'Detalledemotivo' }, sink: { name: 'detalle_motivo' } }
              { source: { name: 'Fechadeinicio' }, sink: { name: 'fecha_inicio_str' } }
              { source: { name: 'Horadeinicio' }, sink: { name: 'hora_inicio' } }
              { source: { name: 'Fechaprevistaderestablecimiento' }, sink: { name: 'fecha_fin_str' } }
              { source: { name: 'Horaprevistaderestablecimiento' }, sink: { name: 'hora_fin' } }
              { source: { name: 'Departamento' }, sink: { name: 'departamento' } }
              { source: { name: 'Provincia' }, sink: { name: 'provincia' } }
              { source: { name: 'Distrito' }, sink: { name: 'distrito' } }
              { source: { name: 'Sector' }, sink: { name: 'sector' } }
              { source: { name: 'Ndeconexiones' }, sink: { name: 'n_conexiones' } }
              { source: { name: 'Unidadesdeuso' }, sink: { name: 'unidades_uso' } }
              { source: { name: 'mes' }, sink: { name: 'mes' } }
              { source: { name: 'anio' }, sink: { name: 'anio' } }
              { source: { name: 'trimestre' }, sink: { name: 'trimestre' } }
              { source: { name: 'codigo_distrito' }, sink: { name: 'codigo_distrito' } }
              { source: { name: 'macro' }, sink: { name: 'macro' } }
              { source: { name: 'trim_anio' }, sink: { name: 'trim_anio' } }
              { source: { name: 'conta' }, sink: { name: 'conta' } }
              { source: { name: 'inicio_str' }, sink: { name: 'inicio_str' } }
              { source: { name: 'fin_str' }, sink: { name: 'fin_str' } }
              { source: { name: 'inicio' }, sink: { name: 'inicio' } }
              { source: { name: 'fin' }, sink: { name: 'fin' } }
              { source: { name: 'duracion_h' }, sink: { name: 'duracion_h' } }
              { source: { name: 'duracion_cat' }, sink: { name: 'duracion_cat' } }
            ]
          }
        }
        inputs: [{ referenceName: 'DS_ADLS_Interrupciones', type: 'DatasetReference' }]
        outputs: [{ referenceName: 'DS_STG_Interrupciones', type: 'DatasetReference' }]
      }
      {
        name: 'Insert_New_Rows'
        type: 'Copy'
        dependsOn: [{ activity: 'Copy_To_Staging', dependencyConditions: ['Succeeded'] }]
        typeProperties: {
          source: {
            type: 'AzurePostgreSqlSource'
            query: 'SELECT codigo,region,ep,fecha_registro,tipo_interrupcion,servicio_afectado,motivo,detalle_motivo,fecha_inicio_str,hora_inicio,fecha_fin_str,hora_fin,departamento,provincia,distrito,sector,n_conexiones,unidades_uso,mes,anio,trimestre,codigo_distrito,macro,trim_anio,conta,inicio_str,fin_str,inicio,fin,duracion_h,duracion_cat FROM aquaflow_data.stg_interrupciones WHERE inicio > (SELECT COALESCE(MAX(inicio),\'1900-01-01\'::timestamp) FROM aquaflow_data.interrupciones)'
          }
          sink: { type: 'AzurePostgreSqlSink', writeBatchSize: 10000 }
          enableStaging: false
        }
        inputs: [{ referenceName: 'DS_STG_Interrupciones', type: 'DatasetReference' }]
        outputs: [{ referenceName: 'DS_TGT_Interrupciones', type: 'DatasetReference' }]
      }
      alertActivity
    ]
  }
}

// ── pl_ingest_morea_horarios (reference table: full replace) ────────────────
resource plMoreaHorarios 'Microsoft.DataFactory/factories/pipelines@2018-06-01' = {
  parent: factory
  name: 'pl_ingest_morea_horarios'
  properties: {
    activities: [
      {
        name: 'Copy_Bronze_To_Gold'
        type: 'Copy'
        dependsOn: []
        typeProperties: {
          source: { type: 'BinarySource' }
          sink: { type: 'BinarySink' }
          enableStaging: false
        }
        inputs: [{ referenceName: 'DS_BRONZE_MoreaHorarios', type: 'DatasetReference' }]
        outputs: [{ referenceName: 'DS_GOLD_BIN_MoreaHorarios', type: 'DatasetReference' }]
      }
      {
        name: 'Copy_To_Staging'
        type: 'Copy'
        dependsOn: [{ activity: 'Copy_Bronze_To_Gold', dependencyConditions: ['Succeeded'] }]
        typeProperties: {
          source: { type: 'ExcelSource' }
          sink: {
            type: 'AzurePostgreSqlSink'
            preCopyScript: 'TRUNCATE aquaflow_data.stg_morea_horarios'
            writeBatchSize: 10000
          }
          enableStaging: false
          translator: {
            type: 'TabularTranslator'
            mappings: [
              { source: { name: 'ESTACION' }, sink: { name: 'estacion' } }
              { source: { name: 'Horario_1' }, sink: { name: 'horario_1' } }
              { source: { name: 'Horario_2' }, sink: { name: 'horario_2' } }
              { source: { name: 'Horario_3' }, sink: { name: 'horario_3' } }
            ]
          }
        }
        inputs: [{ referenceName: 'DS_ADLS_MoreaHorarios', type: 'DatasetReference' }]
        outputs: [{ referenceName: 'DS_STG_MoreaHorarios', type: 'DatasetReference' }]
      }
      {
        name: 'Insert_New_Rows'
        type: 'Copy'
        dependsOn: [{ activity: 'Copy_To_Staging', dependencyConditions: ['Succeeded'] }]
        typeProperties: {
          source: {
            type: 'AzurePostgreSqlSource'
            query: 'SELECT estacion,horario_1,horario_2,horario_3 FROM aquaflow_data.stg_morea_horarios'
          }
          sink: {
            type: 'AzurePostgreSqlSink'
            preCopyScript: 'TRUNCATE aquaflow_data.morea_horarios'
            writeBatchSize: 10000
          }
          enableStaging: false
        }
        inputs: [{ referenceName: 'DS_STG_MoreaHorarios', type: 'DatasetReference' }]
        outputs: [{ referenceName: 'DS_TGT_MoreaHorarios', type: 'DatasetReference' }]
      }
      alertActivity
    ]
  }
}

output pipelineNames array = [
  plDataloggers.name
  plMoreaMediciones.name
  plInterrupciones.name
  plMoreaHorarios.name
]
