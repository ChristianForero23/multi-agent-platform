@description('Name of the existing Data Factory.')
param factoryName string

@description('Start date/time (UTC) of the triggers, ISO 8601 format. E.g.: 2026-06-20T05:00:00Z (midnight in Colombia).')
param startTime string

resource factory 'Microsoft.DataFactory/factories@2018-06-01' existing = {
  name: factoryName
}

resource plDataloggers 'Microsoft.DataFactory/factories/pipelines@2018-06-01' existing = {
  parent: factory
  name: 'pl_ingest_dataloggers'
}

resource plMoreaMediciones 'Microsoft.DataFactory/factories/pipelines@2018-06-01' existing = {
  parent: factory
  name: 'pl_ingest_morea_mediciones'
}

resource plInterrupciones 'Microsoft.DataFactory/factories/pipelines@2018-06-01' existing = {
  parent: factory
  name: 'pl_ingest_interrupciones'
}

resource plMoreaHorarios 'Microsoft.DataFactory/factories/pipelines@2018-06-01' existing = {
  parent: factory
  name: 'pl_ingest_morea_horarios'
}

resource trDataloggers 'Microsoft.DataFactory/factories/triggers@2018-06-01' = {
  parent: factory
  name: 'tr_schedule_dataloggers'
  properties: {
    type: 'ScheduleTrigger'
    typeProperties: {
      recurrence: { frequency: 'Day', interval: 1, startTime: startTime, timeZone: 'UTC' }
    }
    pipelines: [{ pipelineReference: { referenceName: plDataloggers.name, type: 'PipelineReference' } }]
  }
}

resource trMoreaMediciones 'Microsoft.DataFactory/factories/triggers@2018-06-01' = {
  parent: factory
  name: 'tr_schedule_morea_mediciones'
  properties: {
    type: 'ScheduleTrigger'
    typeProperties: {
      recurrence: { frequency: 'Day', interval: 1, startTime: startTime, timeZone: 'UTC' }
    }
    pipelines: [{ pipelineReference: { referenceName: plMoreaMediciones.name, type: 'PipelineReference' } }]
  }
}

resource trInterrupciones 'Microsoft.DataFactory/factories/triggers@2018-06-01' = {
  parent: factory
  name: 'tr_schedule_interrupciones'
  properties: {
    type: 'ScheduleTrigger'
    typeProperties: {
      recurrence: { frequency: 'Day', interval: 1, startTime: startTime, timeZone: 'UTC' }
    }
    pipelines: [{ pipelineReference: { referenceName: plInterrupciones.name, type: 'PipelineReference' } }]
  }
}

resource trMoreaHorarios 'Microsoft.DataFactory/factories/triggers@2018-06-01' = {
  parent: factory
  name: 'tr_schedule_morea_horarios'
  properties: {
    type: 'ScheduleTrigger'
    typeProperties: {
      recurrence: { frequency: 'Day', interval: 1, startTime: startTime, timeZone: 'UTC' }
    }
    pipelines: [{ pipelineReference: { referenceName: plMoreaHorarios.name, type: 'PipelineReference' } }]
  }
}

output triggerNames array = [
  trDataloggers.name
  trMoreaMediciones.name
  trInterrupciones.name
  trMoreaHorarios.name
]
