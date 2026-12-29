import test from "node:test"
import assert from "node:assert/strict"
import {exchange} from "./worker.mjs"
const req = code => new Request("https://example.org/exchange",{method:"POST",headers:{"content-type":"application/json"},body:JSON.stringify({code})})
const cfg = {WHOOP_CLIENT_ID:"example",WHOOP_CLIENT_SECRET:"fixture"}
test("missing configuration and missing codes are rejected",async()=>{
  assert.equal((await exchange(req("abc"),{})).status,503)
  assert.equal((await exchange(req(""),cfg)).status,400)
})
test("returns only the temporary token",async()=>{
  const result = await exchange(req("example"),cfg,async(url,options)=>{
    assert.equal(new URL(url).hostname,"api.prod.whoop.com")
    assert.equal(options.body.get("code"),"example")
    return Response.json({access_token:"test",refresh_token:"excluded"})
  })
  assert.equal(result.headers.get("Cache-Control"),"no-store")
  assert.deepEqual(await result.json(),{access_token:"test"})
})
