import { getApps, initializeApp, getApp } from 'firebase/app';
import { getAuth } from 'firebase/auth';
import { getDatabase } from 'firebase/database';

let customAuth = null;
let customDatabase = null;

/**
 * Permite que outro projeto injete suas proprias instancias do Firebase auth e database.
 * Caso nao seja chamado, tenta usar a instancia padrao do Firebase.
 */
export function configureFirebase({ auth, database } = {}) {
  if (auth) customAuth = auth;
  if (database) customDatabase = database;
}

export function getFirebaseAuth() {
  if (customAuth) return customAuth;
  const apps = getApps();
  if (apps.length > 0) {
    return getAuth(apps[0]);
  }
  return null;
}

export function getFirebaseDatabase() {
  if (customDatabase) return customDatabase;
  const apps = getApps();
  if (apps.length > 0) {
    return getDatabase(apps[0]);
  }
  return null;
}

