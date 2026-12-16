import {
  ref,
  onValue,
  query,
  orderByChild,
  limitToLast,
  equalTo,
} from 'firebase/database';
import { getFirebaseDatabase } from './firebaseClient.js';

/**
 * Inscreve-se em um caminho do Firebase Realtime Database.
 */
export function subscribePath(path, callback, onError, dbInstance) {
  const database = dbInstance || getFirebaseDatabase();
  if (!database) {
    throw new Error('Firebase Database nao configurado no modulo de rotas.');
  }
  return onValue(
    ref(database, path),
    (snapshot) => callback(snapshot.exists() ? snapshot.val() : {}),
    (error) => onError?.(error),
  );
}

/**
 * Escuta as rotas mais recentes ordenadas por createdAt.
 */
export function subscribeRecentRoutes(limit, callback, onError, dbInstance) {
  const database = dbInstance || getFirebaseDatabase();
  if (!database) {
    throw new Error('Firebase Database nao configurado no modulo de rotas.');
  }
  return onValue(
    query(ref(database, 'plannedRoutes'), orderByChild('createdAt'), limitToLast(limit)),
    (snapshot) => callback(snapshot.val() || {}),
    onError,
  );
}

/**
 * Escuta rotas filtradas pelo status no Firebase.
 */
export function subscribeRoutesByStatus(status, callback, onError, dbInstance) {
  const database = dbInstance || getFirebaseDatabase();
  if (!database) {
    throw new Error('Firebase Database nao configurado no modulo de rotas.');
  }
  return onValue(
    query(ref(database, 'plannedRoutes'), orderByChild('status'), equalTo(status)),
    (snapshot) => callback(snapshot.val() || {}),
    onError,
  );
}

/**
 * Gerenciador de inscricoes sob demanda para paradas (stops) e eventos de visita (visitEvents)
 * de cada rota, sem recriar listeners desnecessarios quando rotas existentes permanecem.
 */
export function createRouteSubscriptions(subscribe, onValueCallback, onError) {
  const subscriptions = new Map();
  return {
    reconcile(ids) {
      const wanted = new Set(ids);
      for (const [id, entry] of subscriptions) {
        if (wanted.has(id)) continue;
        entry.active = false;
        entry.stops();
        entry.events();
        subscriptions.delete(id);
      }
      for (const id of wanted) {
        if (subscriptions.has(id)) continue;
        const entry = { active: true };
        entry.stops = subscribe(`plannedRouteStops/${id}`, (value) => {
          if (entry.active) onValueCallback('routeStopsMap', id, value);
        }, onError);
        entry.events = subscribe(`visitEvents/${id}`, (value) => {
          if (entry.active) onValueCallback('visitEventsMap', id, value);
        }, onError);
        subscriptions.set(id, entry);
      }
    },
    close() {
      for (const entry of subscriptions.values()) {
        entry.active = false;
        entry.stops();
        entry.events();
      }
      subscriptions.clear();
    },
  };
}

