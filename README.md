# FixSEO
server/  Node/Express backend (deploy to Railway). Env: ANTHROPIC_API_KEY (required), ANTHROPIC_MODEL (optional).
ios/     SwiftUI app (iOS 17+). Set APIClient.baseURL to the Railway URL.
Endpoints: POST /analyze {url} -> scores + checks; POST /fix {scanId, checkId} -> AI copy/paste fix.

## Accounts, sync and Pro (setup)

Server (Railway variables):
- `APPLE_AUDIENCE` = your app's Bundle ID (required for Sign in with Apple)
- `DATA_DIR` = `/data`, and add a **Volume** mounted at `/data` (otherwise accounts are lost on redeploy)
- optional `SESSION_SECRET` (random string). If omitted one is generated and stored in `DATA_DIR`.

App Store Connect: create an auto-renewable subscription `com.fixseo.pro.monthly` ($4.99/month) and a non-consumable `com.fixseo.pro.lifetime` ($99.99). `ios/FixSEO.storekit` mirrors them for testing in Xcode.
