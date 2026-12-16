import { useEffect, useReducer, useRef, useState } from 'react';
import { asArray } from '../utils/helpers.js';
import {
  subscribePath,
  subscribeRecentRoutes,
  subscribeRoutesByStatus,
  createRouteSubscriptions,
} from '../services/routeSubscriptions.js';

const initialState = {
  routesMap: {},
  routeStopsMap: {},
  visitEventsMap: {},
  usersMap: {},
  customersMap: {},
  loading: true,
  error: null,
};

function dataReducer(state, action) {
  switch (action.type) {
    case 'SET_COLLECTION':
      return { ...state, [action.key]: action.value || {}, loading: false };
    case 'SET_ROUTE_CHILD':
      return {
        ...state,
        [action.key]: {
          ...state[action.key],
          [action.id]: action.value || {},
        },
      };
    case 'PRUNE_ROUTE_CHILDREN': {
      const ids = new Set(action.ids.map(String));
      return {
        ...state,
        routeStopsMap: Object.fromEntries(
          Object.entries(state.routeStopsMap).filter(([id]) => ids.has(String(id)))
        ),
        visitEventsMap: Object.fromEntries(
          Object.entries(state.visitEventsMap).filter(([id]) => ids.has(String(id)))
        ),
      };
    }
    case 'DATA_ERROR':
      return { ...state, error: action.error, loading: false };
    case 'RESET':
      return initialState;
    default:
      return state;
  }
}

/**
 * Hook completo para carregar e sincronizar os dados do Histórico de Rotas com Firebase Realtime Database.
 */
export function useRouteHistoryData({
  initialLimit = 50,
  autoSubscribe = true,
  database,
} = {}) {
  const [routeLimit, setRouteLimit] = useState(initialLimit);
  const [routesReady, setRoutesReady] = useState(false);
  const childSubscriptions = useRef(null);
  const [state, dispatch] = useReducer(dataReducer, initialState);

  // Assinar usuarios e clientes
  useEffect(() => {
    if (!autoSubscribe) return undefined;

    const unsubs = [
      subscribePath('users', (val) => dispatch({ type: 'SET_COLLECTION', key: 'usersMap', value: val }), (err) => dispatch({ type: 'DATA_ERROR', error: err.message }), database),
      subscribePath('customers', (val) => dispatch({ type: 'SET_COLLECTION', key: 'customersMap', value: val }), (err) => dispatch({ type: 'DATA_ERROR', error: err.message }), database),
    ];

    return () => unsubs.forEach((u) => u());
  }, [autoSubscribe, database]);

  // Assinar rotas recentes e ativas
  useEffect(() => {
    if (!autoSubscribe) return undefined;
    setRoutesReady(false);
    const collections = new Map();
    const activeStatuses = ['assigned', 'planned', 'in_progress', 'em andamento', 'awaiting_feedback'];
    let active = true;

    const receive = (key) => (value) => {
      if (!active) return;
      collections.set(key, value);
      if (collections.size !== activeStatuses.length + 1) return;
      dispatch({
        type: 'SET_COLLECTION',
        key: 'routesMap',
        value: Object.assign({}, ...collections.values()),
      });
      setRoutesReady(true);
    };

    const onError = (error) => dispatch({ type: 'DATA_ERROR', error: error.message });
    const unsubscribe = [
      subscribeRecentRoutes(routeLimit, receive('recent'), onError, database),
      ...activeStatuses.map((status) => subscribeRoutesByStatus(status, receive(status), onError, database)),
    ];

    return () => {
      active = false;
      unsubscribe.forEach((stop) => stop());
    };
  }, [autoSubscribe, routeLimit, database]);

  // Inscricoes granulares para paradas e telemetria de cada rota
  useEffect(() => {
    if (!autoSubscribe) return undefined;
    const subPath = (path, cb, err) => subscribePath(path, cb, err, database);
    const manager = createRouteSubscriptions(
      subPath,
      (key, id, value) => dispatch({ type: 'SET_ROUTE_CHILD', key, id, value }),
      (error) => dispatch({ type: 'DATA_ERROR', error: error.message })
    );
    childSubscriptions.current = manager;
    return () => {
      manager.close();
      childSubscriptions.current = null;
    };
  }, [autoSubscribe, database]);

  const routeIdsKey = JSON.stringify(Object.keys(state.routesMap).sort());
  useEffect(() => {
    if (!autoSubscribe) return;
    const ids = JSON.parse(routeIdsKey);
    childSubscriptions.current?.reconcile(ids);
    dispatch({ type: 'PRUNE_ROUTE_CHILDREN', ids });
  }, [routeIdsKey, autoSubscribe]);

  const routes = asArray(state.routesMap);
  const customers = asArray(state.customersMap);
  const users = asArray(state.usersMap);

  return {
    routes,
    routeStops: state.routeStopsMap,
    visitEvents: state.visitEventsMap,
    customers,
    users,
    loading: state.loading || !routesReady,
    error: state.error,
    routeLimit,
    loadMoreRoutes: () => setRouteLimit((limit) => limit + 50),
  };
}

