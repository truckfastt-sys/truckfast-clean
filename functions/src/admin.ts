import * as admin from 'firebase-admin';

/**
 * Single, centralized Firebase Admin initialization.
 *
 * IMPORTANT:
 * - Do not call admin.initializeApp() anywhere else.
 * - Import { admin, db } from './admin' in every function module.
 */
function getOrInitAdminApp(): admin.app.App {
  // In Cloud Functions, the same process can serve multiple invocations.
  // This guarantees we only initialize once per process.
  if (admin.apps.length) return admin.app();
  return admin.initializeApp();
}

const adminApp = getOrInitAdminApp();
const db = adminApp.firestore();

export { admin, adminApp, db };
