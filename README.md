# FixSEO
server/  Node/Express backend (deploy to Railway). Env: ANTHROPIC_API_KEY (required), ANTHROPIC_MODEL (optional).
ios/     SwiftUI app (iOS 17+). Set APIClient.baseURL to the Railway URL.
Endpoints: POST /analyze {url} -> scores + checks; POST /fix {scanId, checkId} -> AI copy/paste fix.
