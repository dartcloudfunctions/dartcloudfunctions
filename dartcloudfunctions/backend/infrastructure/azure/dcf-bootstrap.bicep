@description('DCF app registration (client) ID')
param dcfAppId string

@description('DCF project ID for correlation')
param dcfProjectId string

@description('Role definition ID for RBAC assignment')
param roleDefinitionId string = 'b24988ac-6180-42a0-ab88-20f7382dd24c'

resource dcfSp 'Microsoft.Graph/servicePrincipals@v1.0' = {
  name: dcfAppId
  properties: {
    appId: dcfAppId
  }
}

resource dcfRole 'Microsoft.Authorization/roleAssignments@2022-04-01' = {
  name: guid(resourceGroup().id, dcfAppId, roleDefinitionId)
  scope: resourceGroup()
  properties: {
    roleDefinitionId: subscriptionResourceId('Microsoft.Authorization/roleDefinitions', roleDefinitionId)
    principalId: dcfSp.id
    principalType: 'ServicePrincipal'
  }
}

output servicePrincipalObjectId string = dcfSp.id
output tenantId string = tenant().tenantId
output subscriptionId string = subscription().subscriptionId
output resourceGroupName string = resourceGroup().name
output dcfProjectId string = dcfProjectId
