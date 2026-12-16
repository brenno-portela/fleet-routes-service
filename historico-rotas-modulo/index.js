// ============================================================================
// MÓDULO: HISTÓRICO DE ROTAS (Exportação Reutilizável)
// ============================================================================

// 1. Componentes de Interface (UI)
export { default as Historico } from './components/Historico.jsx';
export { default } from './components/Historico.jsx';
export { default as RouteReportPanel } from './components/RouteReportPanel.jsx';
export { default as RouteDetailsDrawer } from './components/RouteDetailsDrawer.jsx';
export { default as RouteEditDialog } from './components/RouteEditDialog.jsx';
export {
  default as OperationalDetailsDrawer,
  OperationalDrawerSection,
} from './components/OperationalDetailsDrawer.jsx';
export { default as StatusIndicator } from './components/StatusIndicator.jsx';
export { default as MetricCard } from './components/MetricCard.jsx';
export { default as MinumIcon } from './components/MinumIcon.jsx';
export { default as MinumLine } from './components/MinumLine.jsx';
export { default as PageHeader } from './components/PageHeader.jsx';
export { default as EmptyState } from './components/EmptyState.jsx';

// 2. Hooks de Dados
export { useRouteHistoryData } from './hooks/useRouteHistoryData.js';

// 3. Serviços e API Firebase
export {
  deleteRoute,
  updateSharedRouteAssignment,
  hasValidCoordinates,
  toFirebaseKey,
  routeCustomerKey,
  routeStopCustomerKey,
  routeHasRecordedExecution,
  buildRouteStop,
} from './services/routeApi.js';
export {
  subscribePath,
  subscribeRecentRoutes,
  subscribeRoutesByStatus,
  createRouteSubscriptions,
} from './services/routeSubscriptions.js';
export { configureFirebase } from './services/firebaseClient.js';

// 4. Utilitários e Lógica de Negócio: Relatório de Rotas
export {
  buildRouteReport,
  routeStatusLabel,
  stopStatusLabel,
  routeTypeLabel,
  feedbackCoverageLabel,
} from './utils/routeReport.js';

// 5. Utilitários: Exportação Excel (.xlsx)
export { exportRouteReportWorkbook } from './utils/routeReportExport.js';

// 6. Utilitários: Telemetria GPS e Variâncias
export {
  buildRouteTelemetry,
  summarizeSellerTelemetry,
  stopVisitDurationSeconds,
  formatTelemetryDistance,
  formatTelemetryDuration,
  formatTelemetryVariance,
  telemetryVarianceColor,
} from './utils/routeTelemetry.js';

// 7. Utilitários: Atendimentos de Paradas
export {
  attendancesForStop,
  completedAttendancesForStop,
  latestAttendanceForStop,
  attendanceDurationSeconds,
  attendanceTimestamp,
  normalizeAttendanceStatus,
} from './utils/routeAttendances';

// 8. Utilitários: Distância GPS e Coordenadas (Haversine)
export {
  coordinatesFromFeedback,
  coordinatesFromCustomer,
  distanceBetweenCustomersMeters,
  buildCustomerLookup,
  customerForStop,
  feedbackDistanceFromCustomer,
  formatDistanceMeters,
  distanceAssessment,
} from './utils/locationDistance.js';

// 9. Utilitários: Otimização de Rota
export {
  routeCost,
  optimizeRoadOrder,
} from './utils/routeOptimization.js';

// 10. Utilitários: Exibição de Clientes
export {
  customerPrimaryName,
  customerContactName,
  customerSearchText,
  stopPrimaryName,
} from './utils/customerDisplay.js';

// 11. Utilitários: Atribuição de Vendedores
export {
  getSellerDisplayName,
  isCustomerAssignedToSeller,
} from './utils/sellerCustomerAssignment.js';

// 12. Utilitários: Formatadores de Data, Hora e Moeda
export {
  formatDateTime,
  formatDate,
  normalizeDate,
  currencyBRL,
  todayKey,
} from './utils/formatters.js';

// 13. Utilitários: Helpers Gerais
export {
  asArray,
} from './utils/helpers.js';

// 14. Design Tokens
export {
  minumTokens,
  minumTypography,
} from './design/tokens.js';

