# Optional WHOOP recovery import

Register an independent WHOOP app with the redirect URI edenwhoop://oauth/callback and read:sleep and read:recovery scopes. Host worker.mjs as a separate HTTPS Worker. Configure WHOOP_CLIENT_ID and a server-only WHOOP_CLIENT_SECRET using the hosting service’s secret controls. Disable request body logging and rate-limit /exchange before public use.

Set EDEN_WHOOP_BROKER to the HTTPS service origin and EDEN_WHOOP_CLIENT to the matching public client ID in the iOS build environment. Never put the client secret in Xcode. The app checks callback state and requests an access token for one import. The broker does not need health records or persistent storage. Session renewal requires a new sign-in.

The tests use an injected token endpoint. Verify account approval, real redirect handling and scored records on a device before distributing a configured build.
