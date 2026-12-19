@description('Name of the existing Data Factory.')
param factoryName string

@description('Name of the Linked Service to ADLS Gold.')
param lsAdlsGoldName string

@description('Name of the Linked Service to PostgreSQL.')
param lsPostgreSqlName string

resource factory 'Microsoft.DataFactory/factories@2018-06-01' existing = {
  name: factoryName
}

// ── Source datasets (ADLS bronze) — binary copy bronze→gold ─────────────────

resource dsBronzeDataloggers 'Microsoft.DataFactory/factories/datasets@2018-06-01' = {
  parent: factory
  name: 'DS_BRONZE_Dataloggers'
  properties: {
    type: 'Binary'
    linkedServiceName: { referenceName: lsAdlsGoldName, type: 'LinkedServiceReference' }
    typeProperties: {
      location: {
        type: 'AzureBlobFSLocation'
        fileSystem: 'bronze'
        folderPath: 'ingest/dataloggers'
        fileName: 'dataloggers_2025_SINT_v2 (2).csv'
      }
    }
  }
}

resource dsBronzeMoreaMediciones 'Microsoft.DataFactory/factories/datasets@2018-06-01' = {
  parent: factory
  name: 'DS_BRONZE_MoreaMediciones'
  properties: {
    type: 'Binary'
    linkedServiceName: { referenceName: lsAdlsGoldName, type: 'LinkedServiceReference' }
    typeProperties: {
      location: {
        type: 'AzureBlobFSLocation'
        fileSystem: 'bronze'
        folderPath: 'ingest/morea-mediciones'
        fileName: 'BASE_MEDICIONES_SINTETICA (1).xlsx'
      }
    }
  }
}

resource dsBronzeMoreaHorarios 'Microsoft.DataFactory/factories/datasets@2018-06-01' = {
  parent: factory
  name: 'DS_BRONZE_MoreaHorarios'
  properties: {
    type: 'Binary'
    linkedServiceName: { referenceName: lsAdlsGoldName, type: 'LinkedServiceReference' }
    typeProperties: {
      location: {
        type: 'AzureBlobFSLocation'
        fileSystem: 'bronze'
        folderPath: 'ingest/morea-horarios'
        fileName: 'BASE_HORARIOS_SINTETICA.xlsx'
      }
    }
  }
}

resource dsBronzeInterrupciones 'Microsoft.DataFactory/factories/datasets@2018-06-01' = {
  parent: factory
  name: 'DS_BRONZE_Interrupciones'
  properties: {
    type: 'Binary'
    linkedServiceName: { referenceName: lsAdlsGoldName, type: 'LinkedServiceReference' }
    typeProperties: {
      location: {
        type: 'AzureBlobFSLocation'
        fileSystem: 'bronze'
        folderPath: 'ingest/interrupciones'
        fileName: 'DATOS INTERRUPCIONES SINT (1).xls'
      }
    }
  }
}

// ── Target datasets (ADLS gold, binary) — sink of the bronze→gold copy ──────

resource dsGoldBinDataloggers 'Microsoft.DataFactory/factories/datasets@2018-06-01' = {
  parent: factory
  name: 'DS_GOLD_BIN_Dataloggers'
  properties: {
    type: 'Binary'
    linkedServiceName: { referenceName: lsAdlsGoldName, type: 'LinkedServiceReference' }
    typeProperties: {
      location: {
        type: 'AzureBlobFSLocation'
        fileSystem: 'gold'
        folderPath: 'ingest/dataloggers'
        fileName: 'dataloggers_2025_SINT_v2 (2).csv'
      }
    }
  }
}

resource dsGoldBinMoreaMediciones 'Microsoft.DataFactory/factories/datasets@2018-06-01' = {
  parent: factory
  name: 'DS_GOLD_BIN_MoreaMediciones'
  properties: {
    type: 'Binary'
    linkedServiceName: { referenceName: lsAdlsGoldName, type: 'LinkedServiceReference' }
    typeProperties: {
      location: {
        type: 'AzureBlobFSLocation'
        fileSystem: 'gold'
        folderPath: 'ingest/morea-mediciones'
        fileName: 'BASE_MEDICIONES_SINTETICA (1).xlsx'
      }
    }
  }
}

resource dsGoldBinMoreaHorarios 'Microsoft.DataFactory/factories/datasets@2018-06-01' = {
  parent: factory
  name: 'DS_GOLD_BIN_MoreaHorarios'
  properties: {
    type: 'Binary'
    linkedServiceName: { referenceName: lsAdlsGoldName, type: 'LinkedServiceReference' }
    typeProperties: {
      location: {
        type: 'AzureBlobFSLocation'
        fileSystem: 'gold'
        folderPath: 'ingest/morea-horarios'
        fileName: 'BASE_HORARIOS_SINTETICA.xlsx'
      }
    }
  }
}

resource dsGoldBinInterrupciones 'Microsoft.DataFactory/factories/datasets@2018-06-01' = {
  parent: factory
  name: 'DS_GOLD_BIN_Interrupciones'
  properties: {
    type: 'Binary'
    linkedServiceName: { referenceName: lsAdlsGoldName, type: 'LinkedServiceReference' }
    typeProperties: {
      location: {
        type: 'AzureBlobFSLocation'
        fileSystem: 'gold'
        folderPath: 'ingest/interrupciones'
        fileName: 'DATOS INTERRUPCIONES SINT (1).xls'
      }
    }
  }
}

// ── Source datasets (ADLS gold) ──────────────────────────────────────────────

resource dsAdlsDataloggers 'Microsoft.DataFactory/factories/datasets@2018-06-01' = {
  parent: factory
  name: 'DS_ADLS_Dataloggers'
  properties: {
    type: 'DelimitedText'
    linkedServiceName: { referenceName: lsAdlsGoldName, type: 'LinkedServiceReference' }
    typeProperties: {
      location: {
        type: 'AzureBlobFSLocation'
        fileSystem: 'gold'
        folderPath: 'ingest/dataloggers'
        fileName: 'dataloggers_2025_SINT_v2 (2).csv'
      }
      columnDelimiter: ','
      firstRowAsHeader: true
    }
  }
}

resource dsAdlsMoreaMediciones 'Microsoft.DataFactory/factories/datasets@2018-06-01' = {
  parent: factory
  name: 'DS_ADLS_MoreaMediciones'
  properties: {
    type: 'Excel'
    linkedServiceName: { referenceName: lsAdlsGoldName, type: 'LinkedServiceReference' }
    typeProperties: {
      location: {
        type: 'AzureBlobFSLocation'
        fileSystem: 'gold'
        folderPath: 'ingest/morea-mediciones'
        fileName: 'BASE_MEDICIONES_SINTETICA (1).xlsx'
      }
      sheetName: 'Sheet1'
      firstRowAsHeader: true
    }
  }
}

resource dsAdlsMoreaHorarios 'Microsoft.DataFactory/factories/datasets@2018-06-01' = {
  parent: factory
  name: 'DS_ADLS_MoreaHorarios'
  properties: {
    type: 'Excel'
    linkedServiceName: { referenceName: lsAdlsGoldName, type: 'LinkedServiceReference' }
    typeProperties: {
      location: {
        type: 'AzureBlobFSLocation'
        fileSystem: 'gold'
        folderPath: 'ingest/morea-horarios'
        fileName: 'BASE_HORARIOS_SINTETICA.xlsx'
      }
      sheetName: 'Sheet1'
      firstRowAsHeader: true
    }
  }
}

resource dsAdlsInterrupciones 'Microsoft.DataFactory/factories/datasets@2018-06-01' = {
  parent: factory
  name: 'DS_ADLS_Interrupciones'
  properties: {
    type: 'Excel'
    linkedServiceName: { referenceName: lsAdlsGoldName, type: 'LinkedServiceReference' }
    typeProperties: {
      location: {
        type: 'AzureBlobFSLocation'
        fileSystem: 'gold'
        folderPath: 'ingest/interrupciones'
        fileName: 'DATOS INTERRUPCIONES SINT (1).xls'
      }
      sheetName: 'Sheet1'
      firstRowAsHeader: true
    }
  }
}

// ── Staging datasets (PostgreSQL) ────────────────────────────────────────────

resource dsStgDataloggers 'Microsoft.DataFactory/factories/datasets@2018-06-01' = {
  parent: factory
  name: 'DS_STG_Dataloggers'
  properties: {
    type: 'AzurePostgreSqlTable'
    linkedServiceName: { referenceName: lsPostgreSqlName, type: 'LinkedServiceReference' }
    typeProperties: { tableName: 'aquaflow_data.stg_dataloggers' }
  }
}

resource dsStgMoreaMediciones 'Microsoft.DataFactory/factories/datasets@2018-06-01' = {
  parent: factory
  name: 'DS_STG_MoreaMediciones'
  properties: {
    type: 'AzurePostgreSqlTable'
    linkedServiceName: { referenceName: lsPostgreSqlName, type: 'LinkedServiceReference' }
    typeProperties: { tableName: 'aquaflow_data.stg_morea_mediciones' }
  }
}

resource dsStgMoreaHorarios 'Microsoft.DataFactory/factories/datasets@2018-06-01' = {
  parent: factory
  name: 'DS_STG_MoreaHorarios'
  properties: {
    type: 'AzurePostgreSqlTable'
    linkedServiceName: { referenceName: lsPostgreSqlName, type: 'LinkedServiceReference' }
    typeProperties: { tableName: 'aquaflow_data.stg_morea_horarios' }
  }
}

resource dsStgInterrupciones 'Microsoft.DataFactory/factories/datasets@2018-06-01' = {
  parent: factory
  name: 'DS_STG_Interrupciones'
  properties: {
    type: 'AzurePostgreSqlTable'
    linkedServiceName: { referenceName: lsPostgreSqlName, type: 'LinkedServiceReference' }
    typeProperties: { tableName: 'aquaflow_data.stg_interrupciones' }
  }
}

// ── Target datasets (PostgreSQL) ─────────────────────────────────────────────

resource dsTgtDataloggers 'Microsoft.DataFactory/factories/datasets@2018-06-01' = {
  parent: factory
  name: 'DS_TGT_Dataloggers'
  properties: {
    type: 'AzurePostgreSqlTable'
    linkedServiceName: { referenceName: lsPostgreSqlName, type: 'LinkedServiceReference' }
    typeProperties: { tableName: 'aquaflow_data.dataloggers' }
  }
}

resource dsTgtMoreaMediciones 'Microsoft.DataFactory/factories/datasets@2018-06-01' = {
  parent: factory
  name: 'DS_TGT_MoreaMediciones'
  properties: {
    type: 'AzurePostgreSqlTable'
    linkedServiceName: { referenceName: lsPostgreSqlName, type: 'LinkedServiceReference' }
    typeProperties: { tableName: 'aquaflow_data.morea_mediciones' }
  }
}

resource dsTgtMoreaHorarios 'Microsoft.DataFactory/factories/datasets@2018-06-01' = {
  parent: factory
  name: 'DS_TGT_MoreaHorarios'
  properties: {
    type: 'AzurePostgreSqlTable'
    linkedServiceName: { referenceName: lsPostgreSqlName, type: 'LinkedServiceReference' }
    typeProperties: { tableName: 'aquaflow_data.morea_horarios' }
  }
}

resource dsTgtInterrupciones 'Microsoft.DataFactory/factories/datasets@2018-06-01' = {
  parent: factory
  name: 'DS_TGT_Interrupciones'
  properties: {
    type: 'AzurePostgreSqlTable'
    linkedServiceName: { referenceName: lsPostgreSqlName, type: 'LinkedServiceReference' }
    typeProperties: { tableName: 'aquaflow_data.interrupciones' }
  }
}

output datasetNames object = {
  bronzeDataloggers: dsBronzeDataloggers.name
  bronzeMoreaMediciones: dsBronzeMoreaMediciones.name
  bronzeMoreaHorarios: dsBronzeMoreaHorarios.name
  bronzeInterrupciones: dsBronzeInterrupciones.name
  goldBinDataloggers: dsGoldBinDataloggers.name
  goldBinMoreaMediciones: dsGoldBinMoreaMediciones.name
  goldBinMoreaHorarios: dsGoldBinMoreaHorarios.name
  goldBinInterrupciones: dsGoldBinInterrupciones.name
  adlsDataloggers: dsAdlsDataloggers.name
  adlsMoreaMediciones: dsAdlsMoreaMediciones.name
  adlsMoreaHorarios: dsAdlsMoreaHorarios.name
  adlsInterrupciones: dsAdlsInterrupciones.name
  stgDataloggers: dsStgDataloggers.name
  stgMoreaMediciones: dsStgMoreaMediciones.name
  stgMoreaHorarios: dsStgMoreaHorarios.name
  stgInterrupciones: dsStgInterrupciones.name
  tgtDataloggers: dsTgtDataloggers.name
  tgtMoreaMediciones: dsTgtMoreaMediciones.name
  tgtMoreaHorarios: dsTgtMoreaHorarios.name
  tgtInterrupciones: dsTgtInterrupciones.name
}
