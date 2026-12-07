// =============================================================================
// Secure Campus Cloud Network - Universitas XYZ
// Deploy: az deployment group create -g <rg> -f main.bicep -p adminPassword=<...>
// Membuat: VNet + 6 subnet zona + Bastion subnet, 6 NSG, 3 VM nyata (web, app, db), Bastion,
//          zona Admin/Student/Teacher hanya subnet + NSG (diuji lewat zone-tests.sh),
//          NAT Gateway (opsional), Log Analytics, Storage untuk flow log.
// VNet flow log + Traffic Analytics diaktifkan lewat deploy.sh (Azure CLI).
// =============================================================================
targetScope = 'resourceGroup'

@description('Region Azure. Pastikan region ini diizinkan oleh langganan Azure for Students.')
param location string = resourceGroup().location

@description('Awalan nama resource')
param prefix string = 'campus'

@description('Ukuran VM. B2ats_v2 = 2 vCPU; batas 6 vCPU per region pada akun pelajar hanya muat 3 VM.')
param vmSize string = 'Standard_B2ats_v2'

param adminUsername string = 'azureadmin'

@secure()
@description('Password admin VM (min 12 karakter, huruf besar, kecil, angka, simbol)')
param adminPassword string

@description('Deploy Azure Bastion (SKU Basic, ditagih per jam). Hapus/matikan setelah pengujian.')
param deployBastion bool = true

@description('Deploy NAT Gateway supaya VM tanpa IP publik bisa mengunduh paket (apt). Subnet baru di Azure tidak punya akses keluar default.')
param deployNatGateway bool = true

// ---------------------------------------------------------------------------
// Pengalamatan IP
// ---------------------------------------------------------------------------
var vnetName = '${prefix}-vnet'
var cidrVnet = '10.10.0.0/16'
var cidrWeb = '10.10.1.0/24'
var cidrApp = '10.10.2.0/24'
var cidrDb = '10.10.3.0/24'
var cidrAdmin = '10.10.4.0/24'
var cidrStudent = '10.10.10.0/24'
var cidrTeacher = '10.10.11.0/24'
var cidrBastion = '10.10.250.0/26'

// ---------------------------------------------------------------------------
// Skrip uji + cloud-init (diinjeksi ke setiap VM)
// ---------------------------------------------------------------------------
var testScriptB64 = base64(loadTextContent('run-tests.sh'))
var initWeb = replace(loadTextContent('cloud-init-web.yaml'), '__TESTS_B64__', testScriptB64)
var initApp = replace(loadTextContent('cloud-init-app.yaml'), '__TESTS_B64__', testScriptB64)
var initDb = replace(loadTextContent('cloud-init-db.yaml'), '__TESTS_B64__', testScriptB64)
var initClient = replace(loadTextContent('cloud-init-client.yaml'), '__TESTS_B64__', testScriptB64)

// ---------------------------------------------------------------------------
// Aturan NSG yang dipakai ulang
// ---------------------------------------------------------------------------
var sshFromBastion = { n: 'Allow-Bastion-SSH', p: 200, d: 'Inbound', a: 'Allow', proto: 'Tcp', src: cidrBastion, dst: '*', port: '22' }
var sshFromAdmin = { n: 'Allow-Admin-SSH', p: 210, d: 'Inbound', a: 'Allow', proto: 'Tcp', src: cidrAdmin, dst: '*', port: '22' }
// Wajib: tanpa aturan ini, aturan default AllowVnetInBound (65000) mengizinkan semua trafik antar-subnet.
var denyAllInbound = { n: 'Deny-All-Inbound', p: 4096, d: 'Inbound', a: 'Deny', proto: '*', src: '*', dst: '*', port: '*' }

// ---------------------------------------------------------------------------
// Definisi zona: subnet + NSG + VM
// ---------------------------------------------------------------------------
var nodes = [
  {
    subnet: 'snet-web'
    cidr: cidrWeb
    nsg: 'nsg-web'
    vm: 'vm-web'
    hasVm: true
    ip: '10.10.1.10'
    publicIp: true
    init: initWeb
    rules: [
      { n: 'Allow-Internet-HTTPS', p: 100, d: 'Inbound', a: 'Allow', proto: 'Tcp', src: 'Internet', dst: '*', port: '443' }
      { n: 'Allow-Student-HTTPS', p: 110, d: 'Inbound', a: 'Allow', proto: 'Tcp', src: cidrStudent, dst: '*', port: '443' }
      { n: 'Allow-Teacher-HTTPS', p: 120, d: 'Inbound', a: 'Allow', proto: 'Tcp', src: cidrTeacher, dst: '*', port: '443' }
      sshFromBastion
      sshFromAdmin
      denyAllInbound
    ]
  }
  {
    subnet: 'snet-app'
    cidr: cidrApp
    nsg: 'nsg-app'
    vm: 'vm-app'
    hasVm: true
    ip: '10.10.2.10'
    publicIp: false
    init: initApp
    rules: [
      { n: 'Allow-Web-to-App', p: 100, d: 'Inbound', a: 'Allow', proto: 'Tcp', src: cidrWeb, dst: '*', port: '8080' }
      sshFromBastion
      sshFromAdmin
      denyAllInbound
    ]
  }
  {
    subnet: 'snet-db'
    cidr: cidrDb
    nsg: 'nsg-db'
    vm: 'vm-db'
    hasVm: true
    ip: '10.10.3.10'
    publicIp: false
    init: initDb
    rules: [
      { n: 'Allow-App-to-DB', p: 100, d: 'Inbound', a: 'Allow', proto: 'Tcp', src: cidrApp, dst: '*', port: '3306' }
      sshFromBastion
      sshFromAdmin
      denyAllInbound
    ]
  }
  {
    subnet: 'snet-admin'
    cidr: cidrAdmin
    nsg: 'nsg-admin'
    vm: 'vm-admin'
    hasVm: false
    ip: '10.10.4.10'
    publicIp: false
    init: initClient
    rules: [
      sshFromBastion
      denyAllInbound
    ]
  }
  {
    subnet: 'snet-student'
    cidr: cidrStudent
    nsg: 'nsg-student'
    vm: 'vm-student'
    hasVm: false
    ip: '10.10.10.10'
    publicIp: false
    init: initClient
    rules: [
      sshFromBastion
      denyAllInbound
      // Defense in depth: blokir juga di sisi keluar
      { n: 'Deny-Student-to-App', p: 100, d: 'Outbound', a: 'Deny', proto: '*', src: '*', dst: cidrApp, port: '*' }
      { n: 'Deny-Student-to-DB', p: 110, d: 'Outbound', a: 'Deny', proto: '*', src: '*', dst: cidrDb, port: '*' }
      { n: 'Deny-Student-to-Admin', p: 120, d: 'Outbound', a: 'Deny', proto: '*', src: '*', dst: cidrAdmin, port: '*' }
    ]
  }
  {
    subnet: 'snet-teacher'
    cidr: cidrTeacher
    nsg: 'nsg-teacher'
    vm: 'vm-teacher'
    hasVm: false
    ip: '10.10.11.10'
    publicIp: false
    init: initClient
    rules: [
      sshFromBastion
      denyAllInbound
      { n: 'Deny-Teacher-to-App', p: 100, d: 'Outbound', a: 'Deny', proto: '*', src: '*', dst: cidrApp, port: '*' }
      { n: 'Deny-Teacher-to-DB', p: 110, d: 'Outbound', a: 'Deny', proto: '*', src: '*', dst: cidrDb, port: '*' }
      { n: 'Deny-Teacher-to-Admin', p: 120, d: 'Outbound', a: 'Deny', proto: '*', src: '*', dst: cidrAdmin, port: '*' }
    ]
  }
]

// Hanya zona dengan hasVm = true yang mendapat VM (batas kuota vCPU akun pelajar).
var vmNodes = filter(nodes, n => n.hasVm)

// ---------------------------------------------------------------------------
// NSG
// ---------------------------------------------------------------------------
resource nsgs 'Microsoft.Network/networkSecurityGroups@2024-05-01' = [for n in nodes: {
  name: n.nsg
  location: location
  properties: {
    securityRules: [for r in n.rules: {
      name: r.n
      properties: {
        priority: r.p
        direction: r.d
        access: r.a
        protocol: r.proto
        sourcePortRange: '*'
        sourceAddressPrefix: r.src
        destinationPortRange: r.port
        destinationAddressPrefix: r.dst
      }
    }]
  }
}]

// ---------------------------------------------------------------------------
// NAT Gateway (akses keluar terkontrol untuk instalasi paket)
// ---------------------------------------------------------------------------
resource pipNat 'Microsoft.Network/publicIPAddresses@2024-05-01' = if (deployNatGateway) {
  name: 'pip-nat'
  location: location
  sku: { name: 'Standard' }
  properties: { publicIPAllocationMethod: 'Static' }
}

resource natGw 'Microsoft.Network/natGateways@2024-05-01' = if (deployNatGateway) {
  name: 'nat-campus'
  location: location
  sku: { name: 'Standard' }
  properties: {
    idleTimeoutInMinutes: 4
    publicIpAddresses: [ { id: pipNat.id } ]
  }
}

// ---------------------------------------------------------------------------
// VNet
// ---------------------------------------------------------------------------
var zoneSubnets = [for n in nodes: {
  name: n.subnet
  properties: {
    addressPrefix: n.cidr
    defaultOutboundAccess: false
    networkSecurityGroup: { id: resourceId('Microsoft.Network/networkSecurityGroups', n.nsg) }
    natGateway: deployNatGateway ? { id: resourceId('Microsoft.Network/natGateways', 'nat-campus') } : null
  }
}]

resource vnet 'Microsoft.Network/virtualNetworks@2024-05-01' = {
  name: vnetName
  location: location
  properties: {
    addressSpace: { addressPrefixes: [ cidrVnet ] }
    subnets: concat(zoneSubnets, [
      {
        name: 'AzureBastionSubnet'
        properties: { addressPrefix: cidrBastion }
      }
    ])
  }
  dependsOn: [
    nsgs
    natGw
  ]
}

// ---------------------------------------------------------------------------
// IP publik hanya untuk Web. App, DB, Admin, Student, Teacher tanpa IP publik.
// ---------------------------------------------------------------------------
resource pipWeb 'Microsoft.Network/publicIPAddresses@2024-05-01' = {
  name: 'pip-web'
  location: location
  sku: { name: 'Standard' }
  properties: { publicIPAllocationMethod: 'Static' }
}

resource nics 'Microsoft.Network/networkInterfaces@2024-05-01' = [for n in vmNodes: {
  name: 'nic-${n.vm}'
  location: location
  properties: {
    ipConfigurations: [
      {
        name: 'ipconfig1'
        properties: {
          privateIPAllocationMethod: 'Static'
          privateIPAddress: n.ip
          subnet: { id: '${vnet.id}/subnets/${n.subnet}' }
          publicIPAddress: n.publicIp ? { id: pipWeb.id } : null
        }
      }
    ]
  }
}]

resource vms 'Microsoft.Compute/virtualMachines@2024-07-01' = [for (n, i) in vmNodes: {
  name: n.vm
  location: location
  properties: {
    hardwareProfile: { vmSize: vmSize }
    osProfile: {
      computerName: n.vm
      adminUsername: adminUsername
      adminPassword: adminPassword
      customData: base64(n.init)
      linuxConfiguration: { disablePasswordAuthentication: false }
    }
    storageProfile: {
      imageReference: {
        publisher: 'Canonical'
        offer: '0001-com-ubuntu-server-jammy'
        sku: '22_04-lts-gen2'
        version: 'latest'
      }
      osDisk: {
        createOption: 'FromImage'
        managedDisk: { storageAccountType: 'Standard_LRS' }
      }
    }
    networkProfile: {
      networkInterfaces: [ { id: nics[i].id } ]
    }
  }
}]

// ---------------------------------------------------------------------------
// Azure Bastion (akses admin tanpa SSH/RDP publik)
// ---------------------------------------------------------------------------
resource pipBastion 'Microsoft.Network/publicIPAddresses@2024-05-01' = if (deployBastion) {
  name: 'pip-bastion'
  location: location
  sku: { name: 'Standard' }
  properties: { publicIPAllocationMethod: 'Static' }
}

resource bastion 'Microsoft.Network/bastionHosts@2024-05-01' = if (deployBastion) {
  name: 'bas-campus'
  location: location
  sku: { name: 'Basic' }
  properties: {
    ipConfigurations: [
      {
        name: 'ipconfig'
        properties: {
          subnet: { id: '${vnet.id}/subnets/AzureBastionSubnet' }
          publicIPAddress: { id: pipBastion.id }
        }
      }
    ]
  }
}

// ---------------------------------------------------------------------------
// Monitoring: Log Analytics + diagnostic NSG/Bastion + storage untuk flow log
// ---------------------------------------------------------------------------
resource law 'Microsoft.OperationalInsights/workspaces@2023-09-01' = {
  name: '${prefix}-law'
  location: location
  properties: {
    sku: { name: 'PerGB2018' }
    retentionInDays: 30
    workspaceCapping: { dailyQuotaGb: 1 }
  }
}

resource flowStorage 'Microsoft.Storage/storageAccounts@2023-05-01' = {
  name: toLower('${prefix}flow${uniqueString(resourceGroup().id)}')
  location: location
  sku: { name: 'Standard_LRS' }
  kind: 'StorageV2'
  properties: {
    minimumTlsVersion: 'TLS1_2'
    allowBlobPublicAccess: false
    supportsHttpsTrafficOnly: true
  }
}

resource nsgDiag 'Microsoft.Insights/diagnosticSettings@2021-05-01-preview' = [for (n, i) in nodes: {
  name: 'diag-${n.nsg}'
  scope: nsgs[i]
  properties: {
    workspaceId: law.id
    logs: [
      { category: 'NetworkSecurityGroupEvent', enabled: true }
      { category: 'NetworkSecurityGroupRuleCounter', enabled: true }
    ]
  }
}]

resource bastionDiag 'Microsoft.Insights/diagnosticSettings@2021-05-01-preview' = if (deployBastion) {
  name: 'diag-bastion'
  scope: bastion
  properties: {
    workspaceId: law.id
    logs: [
      { category: 'BastionAuditLogs', enabled: true }
    ]
  }
}

output webPublicIp string = pipWeb.properties.ipAddress
output vnetName string = vnet.name
output workspaceName string = law.name
output workspaceId string = law.id
output flowStorageName string = flowStorage.name
