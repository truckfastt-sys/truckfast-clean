/**
 * Firebase Cloud Functions entry point.
 *
 * This file re-exports all cloud functions from their respective modules.
 * Each function should be defined in its own file in this directory.
 *
 * Import function triggers from their respective submodules:
 * import {onCall} from "firebase-functions/v2/https";
 * import {onDocumentWritten} from "firebase-functions/v2/firestore";
 *
 * See a full list of supported triggers at https://firebase.google.com/docs/functions
 */

import {setGlobalOptions} from "firebase-functions/v2";

// For cost control, you can set the maximum number of containers that can be
// running at the same time. This helps mitigate the impact of unexpected
// traffic spikes by instead downgrading performance. This limit is a
// per-function limit. You can override the limit for each function using the
// `maxInstances` option in the function's options, e.g.
// `onRequest({ maxInstances: 5 }, (req, res) => { ... })`.
//
// NOTE: setGlobalOptions does not apply to functions using the v1 API. V1
// functions should each use functions.runWith({ maxInstances: 10 }) instead.
// In the v1 API, each function can only serve one request per container, so
// this will be the maximum concurrent request count.
setGlobalOptions({maxInstances: 10, region: "southamerica-east1"});

// Cloud functions are exported from their individual files below.
// IMPORTANT: Only export functions that should be deployed.
// Deprecated/legacy functions must NOT be exported here, otherwise Firebase will recreate them on deploy.

export * from "./admin_daily_deal";


export * from "./nextOrderNumberV2";

export * from "./createPix";
export * from "./getCardPublicKey";
export * from "./createCardOrder";
export * from "./calculateCardFees";

export * from "./pagbank_webhook";

// AI/OpenAI related functions were removed.





export * from "./send_test_push";

export * from "./resetBadgeCount";

export * from "./processEndedAuctions";

export * from "./fanoutNotification";


export * from "./admin_update_order";


export * from "./debitInventoryOnPaymentConfirmed";

export * from "./sendOrderFinalizedEmailOnPaymentConfirmed";

export * from "./generateListingDescription";
