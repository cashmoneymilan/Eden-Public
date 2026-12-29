// Deploy independently with a public client ID and a server-only secret.
// The broker never receives the diary and does not persist tokens.
export async function exchange(request, env, send = fetch) {
  const respond = (body, status) => Response.json(body, { status, headers: {"Cache-Control":"no-store"} })
  if (request.method !== "POST" || new URL(request.url).pathname !== "/exchange") return respond({},404)
  if (!env.WHOOP_CLIENT_ID || !env.WHOOP_CLIENT_SECRET) return respond({},503)
  if (request.headers.get("content-type") !== "application/json" || Number(request.headers.get("content-length")) > 4096) return respond({},400)
  try {
    const {code} = await request.json()
    if (typeof code !== "string" || !code || code.length > 2048) return respond({},400)
    const body = new URLSearchParams({grant_type:"authorization_code", code, client_id:env.WHOOP_CLIENT_ID,
      client_secret:env.WHOOP_CLIENT_SECRET, redirect_uri:"edenwhoop://oauth/callback"})
    const result = await send("https://api.prod.whoop.com/oauth/oauth2/token", {method:"POST",body,redirect:"error"})
    if (!result.ok) return respond({},401)
    const data = await result.json()
    if (typeof data.access_token !== "string" || !data.access_token) return respond({},502)
    return respond({access_token:data.access_token},200)
  } catch { return respond({},400) }
}
export default {fetch(request,env) { return exchange(request,env) }}
