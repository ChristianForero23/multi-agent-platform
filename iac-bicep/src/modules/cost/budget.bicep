targetScope = 'resourceGroup'

@description('Name of the consumption budget.')
param budgetName string

@description('Total monthly budget amount in USD.')
@minValue(1)
param budgetAmount int

@description('Alert step in USD. Example: 30 to alert at 30/60/90/120 when budgetAmount=120.')
@minValue(1)
param alertStepAmount int

@description('List of email addresses that will receive consumption alerts.')
param contactEmails array

@description('Budget start date (first day of the current month, UTC).')
param startDate string

var thresholdStepPercent = int((alertStepAmount * 100) / budgetAmount)
var threshold2Percent = thresholdStepPercent * 2
var threshold3Percent = thresholdStepPercent * 3
var threshold4Percent = thresholdStepPercent * 4

resource budget 'Microsoft.Consumption/budgets@2023-11-01' = {
  name: budgetName
  properties: {
    category: 'Cost'
    amount: budgetAmount
    timeGrain: 'Monthly'
    timePeriod: {
      startDate: startDate
    }
    notifications: {
      Actual_1: {
        enabled: true
        operator: 'GreaterThan'
        threshold: thresholdStepPercent
        thresholdType: 'Actual'
        contactEmails: contactEmails
      }
      Actual_2: {
        enabled: true
        operator: 'GreaterThan'
        threshold: threshold2Percent
        thresholdType: 'Actual'
        contactEmails: contactEmails
      }
      Actual_3: {
        enabled: true
        operator: 'GreaterThan'
        threshold: threshold3Percent
        thresholdType: 'Actual'
        contactEmails: contactEmails
      }
      Actual_4: {
        enabled: true
        operator: 'GreaterThan'
        threshold: threshold4Percent
        thresholdType: 'Actual'
        contactEmails: contactEmails
      }
    }
  }
}

output budgetId string = budget.id
output budgetName string = budget.name
