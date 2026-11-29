// Fictional Fetch fixtures only. No hosted network or credentials.
import { test } from "node:test";
import assert from "node:assert/strict";
import { createHandler } from "./handler.ts";

const admin = "10000000-0000-4000-8000-000000000001";
const employee = "10000000-0000-4000-8000-000000000002";
const auth = "10000000-0000-4000-8000-000000000003";
const invitation = "20000000-0000-4000-8000-000000000001";
const profile = "30000000-0000-4000-8000-000000000001";
const issuance = "40000000-0000-4000-8000-000000000001";
const foreign = "30000000-0000-4000-8000-000000000099";
const hash = "fictional-hashed-token-0000000000000000000000000000";
const config = {
  supabaseUrl: "https://project.example.test",
  serviceRoleKey: "fictional-server-only-key",
  invitationUrl: "https://admin.example.test/",
  allowedOrigins: ["https://admin.example.test"],
};
type Data = Record<string, any>;
function fixture() {
  const calls: {
    path: string;
    method: string;
    body: Data;
    headers: Headers;
  }[] = [];
  let user: Data | undefined;
  const state = {
    confirmed: false,
    mismatched: false,
    failCreate: false,
    createLost: false,
    failFinalize: false,
    failFinish: false,
    failedRpc: "",
    authUnavailable: false,
  };
  const reserved = {
    invitation_id: invitation,
    auth_user_id: auth,
    profile_id: profile,
    email: "fictional@example.test",
  };
  const response = (data: Data, status = 200) =>
    new Response(JSON.stringify(data), {
      status,
      headers: { "Content-Type": "application/json" },
    });
  const fetcher: typeof fetch = async (url, options) => {
    const path = new URL(url.toString()).pathname;
    const body = options?.body ? JSON.parse(options.body as string) : {};
    const headers = new Headers(options?.headers);
    calls.push({ path, method: options?.method ?? "GET", body, headers });
    assert.equal(headers.get("apikey"), config.serviceRoleKey);
    if (path === "/auth/v1/user") {
      if (state.authUnavailable) {
        return response({ msg: "PRIVATE PROVIDER RESPONSE" }, 500);
      }
      return response({
        id: headers.get("authorization") === "Bearer employee-token"
          ? employee
          : admin,
      });
    }
    assert.equal(
      headers.get("authorization"),
      "Bearer " + config.serviceRoleKey,
    );
    if (path === "/rest/v1/rpc/employee_management") {
      const { p_actor_auth_id: actor, p_action: action, p_payload: payload } =
        body;
      if (
        actor !== admin &&
        !["check_invitation", "complete_invitation"].includes(action)
      ) return response({ message: "management_denied" }, 403);
      if (action === state.failedRpc) {
        return response({
          message: "PRIVATE PROVIDER RESPONSE",
          details: "PRIVATE ROW",
        }, 500);
      }
      if (payload.profile_id === foreign) {
        return response({ message: "management_denied" }, 403);
      }
      if (action === "reserve_invitation") return response(reserved);
      if (action === "invitation_for_profile") {
        return response({ invitation_id: invitation });
      }
      if (action === "prepare_invitation" && state.failFinalize) {
        return response({ message: "management_denied" }, 403);
      }
      if (["prepare_invitation", "begin_link"].includes(action)) {
        return response({
          ...reserved,
          issuance_id: issuance,
          confirmed: state.confirmed,
        });
      }
      if (action === "finish_link" && state.failFinish) {
        return response({ message: "management_denied" }, 403);
      }
      if (["check_invitation", "complete_invitation"].includes(action)) {
        return response({
          status: action === "check_invitation" ? "invited" : "active",
        });
      }
      return response({ status: "ok" });
    }
    if (path === `/auth/v1/admin/users/${auth}`) {
      return user
        ? response(user)
        : response({ error_code: "user_not_found" }, 404);
    }
    if (path === "/auth/v1/admin/users") {
      if (state.failCreate) {
        return response({ msg: "PRIVATE CREATE FAILURE" }, 500);
      }
      assert.equal(body.id, auth);
      assert.equal(body.email_confirm, false);
      assert.equal(body.password, undefined);
      user = {
        id: body.id,
        email: body.email,
        app_metadata: body.app_metadata,
      };
      if (state.createLost) throw new Error("PRIVATE timeout");
      return response(user);
    }
    if (path === "/auth/v1/admin/generate_link") {
      assert.equal(body.type, state.confirmed ? "recovery" : "invite");
      assert.equal(body.redirect_to, config.invitationUrl);
      return response({
        ...user,
        id: state.mismatched ? employee : auth,
        verification_type: body.type,
        hashed_token: hash,
        action_link: "PRIVATE UNUSED AUTH LINK",
        email_otp: "PRIVATE UNUSED OTP",
      });
    }
    throw new Error("Unexpected fixture endpoint");
  };
  const handler = createHandler(config, fetcher);
  const request = (
    data: Data,
    token = "admin-token",
    origin = "https://admin.example.test",
  ) =>
    handler(
      new Request("https://edge.example.test/employee-management", {
        method: "POST",
        headers: {
          "content-type": "application/json",
          authorization: "Bearer " + token,
          origin,
        },
        body: JSON.stringify(data),
      }),
    );
  return { calls, state, request, handler };
}
const create = {
  action: "create_invitation",
  display_name: "Fictional employee",
  email: "fictional@example.test",
  employee_number: "F-01",
};

test("official Admin API creates one reserved identity and returns only a private setup link", async () => {
  const f = fixture(), result = await f.request(create);
  assert.equal(result.status, 200);
  const body = await result.json();
  assert.deepEqual(Object.keys(body).sort(), ["invitation_url", "profile_id"]);
  const url = new URL(body.invitation_url);
  assert.equal(url.origin, "https://admin.example.test");
  assert.equal(url.search, "");
  const fragment = new URLSearchParams(url.hash.slice(1));
  assert.equal(fragment.get("token_hash"), hash);
  assert.equal(fragment.get("issuance_id"), issuance);
  assert.equal(result.headers.get("cache-control"), "no-store");
  assert.equal(
    f.calls.filter((c) => c.path === "/auth/v1/admin/users").length,
    1,
  );
  assert.ok(!f.calls.some((c) => c.path === "/auth/v1/invite")); // no email delivery
});
test("same invitation retry reuses Auth identity; no second create", async () => {
  const f = fixture();
  assert.equal((await f.request(create)).status, 200);
  assert.equal((await f.request(create)).status, 200);
  assert.equal(
    f.calls.filter((c) => c.path === "/auth/v1/admin/users").length,
    1,
  );
});
test("lost Auth-create response resumes the exact stamped UUID", async () => {
  const f = fixture();
  f.state.createLost = true;
  assert.equal((await f.request(create)).status, 200);
  assert.equal(
    f.calls.filter((c) => c.path === "/auth/v1/admin/users").length,
    1,
  );
});
test("nonadministrator denied before any Auth Admin mutation", async () => {
  const f = fixture();
  assert.equal((await f.request(create, "employee-token")).status, 403);
  assert.ok(!f.calls.some((c) => c.path.startsWith("/auth/v1/admin")));
});
test("cross-company target stays denied", async () => {
  const f = fixture();
  assert.equal(
    (await f.request({
      action: "disable",
      profile_id: foreign,
      request_id: issuance,
    })).status,
    403,
  );
});
for (
  const name of [
    "failCreate",
    "failFinalize",
    "failFinish",
    "mismatched",
  ] as const
) {
  test(`${name}: no invitation credential escapes a partial failure`, async () => {
    const f = fixture();
    f.state[name] = true;
    const r = await f.request(create), text = await r.text();
    assert.notEqual(r.status, 200);
    for (const s of [hash, "PRIVATE", config.serviceRoleKey, auth]) {
      assert.ok(!text.includes(s));
    }
  });
}
test("already-confirmed invited identity uses recovery only while SQL still permits invitation", async () => {
  const f = fixture();
  f.state.confirmed = true;
  const r = await f.request(create);
  assert.equal(r.status, 200);
  assert.equal(
    new URLSearchParams(new URL((await r.json()).invitation_url).hash.slice(1))
      .get("type"),
    "recovery",
  );
});
for (
  const extra of [{ company_id: foreign }, { actor_auth_id: admin }, {
    role: "administrator",
  }, { redirect_to: "https://attacker.example.test" }]
) {
  test("browser cannot inject actor/company/roles/redirect", async () => {
    const f = fixture();
    assert.equal((await f.request({ ...create, ...extra })).status, 400);
    assert.ok(!f.calls.some((c) => c.path.startsWith("/auth/v1/admin")));
  });
}
test("completion forwards verified Auth identity, never a browser-supplied actor", async () => {
  const f = fixture();
  const r = await f.request({
    action: "complete_invitation",
    invitation_id: invitation,
    issuance_id: issuance,
  }, "employee-token");
  assert.equal(r.status, 200);
  assert.equal(f.calls.at(-1)!.body.p_actor_auth_id, employee);
});
test("untrusted origin rejected without any backend call", async () => {
  const f = fixture();
  const r = await f.request(
    create,
    "admin-token",
    "https://attacker.example.test",
  );
  assert.equal(r.status, 403);
  assert.equal(f.calls.length, 0);
  assert.equal(r.headers.get("access-control-allow-origin"), null);
});
test("missing authentication and oversized requests fail closed", async () => {
  const f = fixture();
  assert.equal(
    (await f.handler(
      new Request("https://edge.example.test", { method: "POST" }),
    )).status,
    401,
  );
  assert.equal(
    (await f.request({ ...create, display_name: "x".repeat(17000) })).status,
    413,
  );
  assert.equal(f.calls.length, 0);
});
test("provider errors are sanitized and not mistaken for a successful empty directory", async () => {
  const f = fixture();
  f.state.failedRpc = "list";
  const r = await f.request({ action: "list" });
  assert.equal(r.status, 503);
  assert.deepEqual(await r.json(), { error: "management_unavailable" });
});
test("prototype-like provider error text is never accepted as an allowed error code", async () => {
  const handler = createHandler(
    config,
    async (url) =>
      new Response(
        JSON.stringify(
          new URL(url.toString()).pathname === "/auth/v1/user"
            ? { id: admin }
            : { message: "constructor" },
        ),
        {
          status: new URL(url.toString()).pathname === "/auth/v1/user"
            ? 200
            : 500,
        },
      ),
  );
  const r = await handler(
    new Request("https://edge.example.test", {
      method: "POST",
      headers: {
        authorization: "Bearer fictional-token",
        "content-type": "application/json",
      },
      body: JSON.stringify({ action: "list" }),
    }),
  );
  assert.equal(r.status, 503);
  assert.deepEqual(await r.json(), { error: "management_unavailable" });
});
