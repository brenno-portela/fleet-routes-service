# Módulo Histórico de Rotas

Este módulo contém **todos os componentes, funções de negócio, algoritmos de telemetria, relatórios agregados e serviços de banco de dados** da aba **Histórico de Rotas**, preparado de forma modular para ser copiado ou importado diretamente em outro projeto React/Node.

---

## 📁 Estrutura do Módulo

```text
historico-rotas-modulo/
├── index.js                     # Ponto de entrada (barrel export) com tudo disponível
├── package.json                 # Metadados e lista de peerDependencies
├── README.md                    # Esta documentação completa
├── components/                  # Componentes visuais (React + Material-UI)
│   ├── Historico.jsx            # Tela principal da aba de histórico
│   ├── RouteReportPanel.jsx     # Painel de métricas (KPIs), filtros avançados e exportação Excel
│   ├── RouteDetailsDrawer.jsx   # Gaveta lateral (drawer) de resumo e auditoria da rota
│   ├── RouteEditDialog.jsx      # Diálogo modal para reordenação/edição administrativa
│   ├── OperationalDetailsDrawer.jsx # Drawer estrutural reutilizável
│   ├── StatusIndicator.jsx      # Indicador visual de status com cores semânticas
│   ├── MetricCard.jsx           # Card numérico de indicadores
│   ├── MinumIcon.jsx            # Wrapper padronizado de ícones
│   ├── MinumLine.jsx            # Linha decorativa de identidade visual
│   ├── PageHeader.jsx           # Cabeçalho da página com título e subtítulo
│   └── EmptyState.jsx           # Feedback visual para listas vazias ou sem resultados
├── hooks/
│   └── useRouteHistoryData.js   # Hook React para conexão e subscrição em tempo real com Firebase
├── services/
│   ├── firebaseClient.js        # Utilitário de injeção/configuração do Firebase
│   ├── routeApi.js              # Funções de exclusão, edição e validação de rotas
│   └── routeSubscriptions.js    # Gerenciador de subscrições sob demanda no Realtime DB
├── utils/
│   ├── routeReport.js           # Agrupamento, métricas consolidadas e regras de filtros
│   ├── routeReportExport.js     # Gerador de planilhas Excel estilizadas (.xlsx)
│   ├── routeTelemetry.js        # Análise de telemetria GPS (amostras, variâncias, tempos)
│   ├── routeAttendances.js      # Cálculos de atendimento 1:N por parada
│   ├── locationDistance.js      # Cálculo de distância esférica (fórmula de Haversine) e precisão
│   ├── routeOptimization.js     # Algoritmos de ordenação e custo de rota
│   ├── customerDisplay.js       # Tratamento e formatação de nomes/contatos de clientes
│   ├── sellerCustomerAssignment.js # Regras de atribuição cliente-vendedor
│   ├── visitEvents.js           # Normalização de eventos de check-in/checkout/visita
│   ├── formatters.js            # Formatadores de data, hora e moeda
│   ├── money.js                 # Parsing de valores monetários
│   └── helpers.js               # Funções utilitárias auxiliares
└── design/
    └── tokens.js                # Paleta de cores, tipografia e tokens de design
```

---

## 📦 Dependências Necessárias no Projeto de Destino

No outro projeto onde você for utilizar este módulo, garanta que as seguintes dependências estejam instaladas:

```bash
npm install @mui/material @mui/icons-material @emotion/react @emotion/styled xlsx-js-style firebase
```

---

## 🚀 Como Integrar e Usar

### Opção 1: Uso Direto do Componente com Props (Recomendado se você já tem os dados)

O componente `Historico` foi desacoplado para aceitar seus dados diretamente via props:

```jsx
import React from 'react';
import { Historico } from './historico-rotas-modulo';

export function MinhaPaginaHistorico() {
  const [routes, setRoutes] = React.useState([...]);
  const [routeStops, setRouteStops] = React.useState({...});
  const [visitEvents, setVisitEvents] = React.useState({...});
  const [customers, setCustomers] = React.useState([...]);
  const [users, setUsers] = React.useState([...]);

  return (
    <Historico
      routes={routes}
      routeStops={routeStops}
      visitEvents={visitEvents}
      customers={customers}
      users={users}
      onDeleteRoute={async (route) => {
        console.log('Excluir rota:', route.id);
      }}
      onUpdateRoute={async (payload) => {
        console.log('Atualizar rota:', payload);
      }}
    />
  );
}
```

---

### Opção 2: Uso com o Hook Integrado ao Firebase Realtime Database

Se o outro projeto também utiliza o Firebase Realtime Database:

```jsx
import React from 'react';
import { Historico, configureFirebase } from './historico-rotas-modulo';
import { database, auth } from './meuFirebase';

// Opcional: injeta suas instâncias do Firebase
configureFirebase({ database, auth });

export function PaginaComFirebase() {
  // Se não passar props, o componente usará o hook useRouteHistoryData automaticamente!
  return <Historico />;
}
```

---

### Opção 3: Usando Somente as Funções e Utilitários (Sem UI)

Você pode importar apenas os cálculos matemáticos, telemetria GPS ou gerador de Excel:

```javascript
import {
  buildRouteReport,
  exportRouteReportWorkbook,
  buildRouteTelemetry,
  distanceBetweenCustomersMeters,
  formatTelemetryDuration,
  formatDistanceMeters
} from './historico-rotas-modulo';

// 1. Calcular a telemetria GPS de um conjunto de rotas
const telemetria = buildRouteTelemetry(rotas, paradasPorRota, eventosVisitaPorRota);

// 2. Construir relatório com filtros de data e status
const relatorio = buildRouteReport({
  customers: listaClientes,
  routes: rotas,
  routeStops: paradasPorRota,
  users: vendedores,
  visitEvents: eventos,
  filters: { dateFrom: '2026-01-01', status: 'completed' }
});

// 3. Gerar e baixar arquivo Excel completo (.xlsx) com 4 abas (Resumo, Rotas, Paradas, Vendedores)
exportRouteReportWorkbook({
  report: relatorio,
  filterLabels: ['Status: Concluída']
});

// 4. Calcular distância em metros entre dois pontos geográficos (Haversine)
const distancia = distanceBetweenCustomersMeters(
  { latitude: -23.55052, longitude: -46.633308 },
  { latitude: -23.561414, longitude: -46.655881 }
);
console.log('Distância formatada:', formatDistanceMeters(distancia));
```

---

## 🔍 Catálogo Completo de Funções Selecionadas

### 1. Funções de Relatório e Agregação (`utils/routeReport.js`)

| Função | Parâmetros | Descrição |
| :--- | :--- | :--- |
| `buildRouteReport` | `({ customers, routes, routeStops, users, visitEvents, filters })` | Processa todas as rotas, paradas e eventos de telemetria aplicando os filtros, calculando taxas de conclusão, tempo médio e agrupamentos por vendedor. |
| `routeStatusLabel` | `(status)` | Converte status técnico de rota (`planned`, `assigned`, `in_progress`, `completed`, `not_completed`) em rótulo em português. |
| `stopStatusLabel` | `(status)` | Rótulo em português para paradas (`visited`, `not_visited`, `pending`). |
| `routeTypeLabel` | `(type)` | Identifica se a rota foi planejada pelo vendedor (`seller_planned`) ou atribuída pela administração (`admin_assignment`). |
| `feedbackCoverageLabel` | `(percent)` | Rótulo descritivo de cobertura de feedback com base na porcentagem. |

---

### 2. Funções de Exportação Excel (`utils/routeReportExport.js`)

| Função | Parâmetros | Descrição |
| :--- | :--- | :--- |
| `exportRouteReportWorkbook` | `({ report, filterLabels })` | Gera um arquivo Excel (.xlsx) profissional com estilização corporativa, cabeçalhos destacados, bordas e fórmulas nas abas: `Resumo Executivo`, `Rotas`, `Paradas` e `Desempenho Vendedores`. |

---

### 3. Funções de Telemetria GPS (`utils/routeTelemetry.js`)

| Função | Parâmetros | Descrição |
| :--- | :--- | :--- |
| `buildRouteTelemetry` | `(routes, routeStopsMap, visitEventsMap)` | Analisa amostras reais de GPS capturadas pelo app em campo vs rota planejada, gerando distância percorrida, tempo em trânsito, tempo parado e variância percentual. |
| `summarizeSellerTelemetry` | `(routeMetrics)` | Consolida métricas de telemetria por vendedor. |
| `stopVisitDurationSeconds` | `(stop)` | Retorna o tempo de permanência no cliente em segundos. |
| `formatTelemetryDistance` | `(meters)` | Formata metros em km legíveis (ex: `12,4 km` ou `850 m`). |
| `formatTelemetryDuration` | `(seconds)` | Formata segundos em horas e minutos (ex: `1h 45m` ou `28m`). |
| `formatTelemetryVariance` | `(percent)` | Formata a discrepância entre o planejado e o realizado com sinal (ex: `+15%`). |
| `telemetryVarianceColor` | `(percent)` | Retorna a cor semântica do chip de variância (`success`, `warning`, `error`). |

---

### 4. Funções de Atendimento (`utils/routeAttendances.js`)

| Função | Parâmetros | Descrição |
| :--- | :--- | :--- |
| `attendancesForStop` | `(stop)` | Normaliza e ordena a lista de atendimentos 1:N de uma parada (suporta histórico e legados). |
| `completedAttendancesForStop` | `(stop)` | Filtra atendimentos concluídos (`visited` ou `not_visited`). |
| `latestAttendanceForStop` | `(stop)` | Retorna o atendimento mais recente de uma parada. |
| `attendanceDurationSeconds` | `(attendance)` | Calcula a duração do atendimento entre check-in e check-out. |
| `normalizeAttendanceStatus` | `(value)` | Normaliza o status do atendimento para padrão do sistema. |

---

### 5. Funções de Distância Geográfica e Coordenadas (`utils/locationDistance.js`)

| Função | Parâmetros | Descrição |
| :--- | :--- | :--- |
| `coordinatesFromFeedback` | `(stop)` | Extrai latitude/longitude gravada no checkout/feedback. |
| `coordinatesFromCustomer` | `(customer)` | Extrai coordenadas cadastradas do cliente. |
| `distanceBetweenCustomersMeters`| `(clienteA, clienteB)` | Calcula a distância em linha reta usando o algoritmo de Haversine esférico. |
| `buildCustomerLookup` | `(customers)` | Indexa clientes por chaves primárias e alternativas para busca em O(1). |
| `feedbackDistanceFromCustomer`| `(stop, customerLookup)` | Compara onde o vendedor estava no feedback com a coordenada cadastrada do cliente. |
| `formatDistanceMeters` | `(meters)` | Formata metros com unidade (ex: `45 m` ou `3,2 km`). |
| `distanceAssessment` | `(meters)` | Classifica a distância em `No local` (≤150m), `Proximo` (≤500m), `Afastado` (≤2km) ou `Muito distante` (>2km), atribuindo cores semânticas para auditoria de fraude de GPS. |

---

### 6. Funções de Banco de Dados e API Firebase (`services/routeApi.js` e `services/routeSubscriptions.js`)

| Função | Parâmetros | Descrição |
| :--- | :--- | :--- |
| `deleteRoute` | `(route, { database, auth })` | Exclui atomicamente a rota em `plannedRoutes`, `plannedRouteStops`, `sharedRoutesBySeller` e `visitEvents`. |
| `updateSharedRouteAssignment` | `(params, { database, auth })` | Edita administrativamente vendedor, prazo, observações e paradas da rota com proteção contra alteração de rotas que já tenham histórico de execução em campo. |
| `subscribeRecentRoutes` | `(limit, callback, onError)` | Subscrição em tempo real das últimas `N` rotas criadas. |
| `subscribeRoutesByStatus` | `(status, callback, onError)` | Subscrição em tempo real de rotas por status (`in_progress`, `planned`, etc.). |
| `createRouteSubscriptions` | `(subscribe, onValue, onError)` | Gerenciador inteligente de listeners de paradas e telemetria por rota, evitando recriar assinaturas existentes. |

---

## 📋 Modelo de Dados Esperado

Caso você use outro backend (PostgreSQL, MongoDB, REST API), basta fornecer os dados nos formatos descritos abaixo:

### Rota (`route`):
```json
{
  "id": "-OG123456789",
  "name": "Rota Segunda-feira Zona Sul",
  "sellerUid": "uid_do_vendedor",
  "sellerName": "Carlos Silva",
  "status": "completed", // "planned" | "assigned" | "in_progress" | "completed" | "not_completed"
  "createdAt": 1730800000000,
  "dueDate": "2026-11-05",
  "targetCompletionPercent": 90,
  "origin": { "latitude": -23.55, "longitude": -46.63 },
  "assignmentType": "shared"
}
```

### Paradas (`routeStops[routeId]`):
```json
[
  {
    "id": "stop_001_cliente_123",
    "routeId": "-OG123456789",
    "customerId": "123",
    "customerName": "Padaria Estrela",
    "order": 1,
    "status": "visited", // "visited" | "not_visited" | "assigned"
    "latitude": -23.551,
    "longitude": -46.632,
    "feedback": "Cliente realizou pedido de R$ 500.",
    "checkInAt": 1730810000000,
    "checkOutAt": 1730811200000,
    "attendances": [
      {
        "checkInAt": 1730810000000,
        "checkOutAt": 1730811200000,
        "status": "visited",
        "feedback": "Cliente realizou pedido de R$ 500."
      }
    ]
  }
]
```

### Eventos de Telemetria (`visitEvents[routeId]`):
```json
{
  "stop_001_cliente_123": {
    "evt_01": {
      "eventType": "location_sample",
      "latitude": -23.5508,
      "longitude": -46.6321,
      "timestamp": 1730810500000
    }
  }
}
```

