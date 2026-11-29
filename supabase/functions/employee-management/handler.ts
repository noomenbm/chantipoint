// Official Auth Admin REST endpoints; privileged credentials stay server-side.
export type ManagementConfig = {
  supabaseUrl: string;
  serviceRoleKey: string;
  invitationUrl: string;
  allowedOrigins: string[];
};
type Data = Record<string, unknown>;
const uuid = /^[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}$/;
class Failure extends Error {
  readonly code: string;
  readonly status: number;
  constructor(code: string, status = 503) {
    super(code);
    this.code = code;
    this.status = status;
  }
}
const object = (v: unknown): Data => {
  if (!v || typeof v !== "object" || Array.isArray(v)) {
    throw new Failure("management_invalid", 400);
  }
  return v as Data;
};
const id = (v: unknown): string => {
  if (typeof v !== "string" || !uuid.test(v)) {
    throw new Failure("management_invalid", 400);
  }
  return v;
};
function fields(data: Data, required: string[], optional: string[] = []) {
  if (
    required.some((k) => !(k in data)) ||
    Object.keys(data).some((k) => ![...required, ...optional].includes(k))
  ) throw new Failure("management_invalid", 400);
}
function profileInput(data: Data) {
  if (
    typeof data.display_name !== "string" ||
    [...data.display_name.trim()].length < 1 ||
    [...data.display_name.trim()].length > 200 ||
    (data.employee_number != null &&
      (typeof data.employee_number !== "string" ||
        [...data.employee_number.trim()].length > 64))
  ) throw new Failure("management_invalid", 400);
}
async function body(req: Request): Promise<Data> {
  if (
    !req.headers.get("content-type")?.toLowerCase().startsWith(
      "application/json",
    )
  ) throw new Failure("management_invalid", 400);
  const reader = req.body?.getReader();
  if (!reader) throw new Failure("management_invalid", 400);
  let text = "", size = 0;
  const decoder = new TextDecoder("utf-8", { fatal: true });
  try {
    while (true) {
      const part = await reader.read();
      if (part.done) break;
      size += part.value.byteLength;
      if (size > 16384) {
        await reader.cancel();
        throw new Failure("management_invalid", 413);
      }
      text += decoder.decode(part.value, { stream: true });
    }
    return object(JSON.parse(text + decoder.decode()));
  } catch (e) {
    if (e instanceof Failure) throw e;
    throw new Failure("management_invalid", 400);
  } finally {
    reader.releaseLock();
  }
}

export function createHandler(
  config: ManagementConfig,
  fetcher: typeof fetch = fetch,
) {
  const base = new URL(config.supabaseUrl),
    setup = new URL(config.invitationUrl);
  const safeOrigin = (u: URL) =>
    u.protocol === "https:" ||
    (u.protocol === "http:" && ["localhost", "127.0.0.1"].includes(u.hostname));
  if (
    !safeOrigin(base) || base.pathname !== "/" || base.search || base.hash ||
    base.username || base.password ||
    !safeOrigin(setup) || setup.search || setup.hash || setup.username ||
    setup.password || !config.serviceRoleKey ||
    !config.allowedOrigins.includes(setup.origin) ||
    config.allowedOrigins.some((s) =>
      new URL(s).origin !== s || !safeOrigin(new URL(s))
    )
  ) throw new Error("Invalid server configuration");
  async function api(
    path: string,
    method: string,
    data?: Data,
    bearer = config.serviceRoleKey,
  ): Promise<Data> {
    const result = await fetcher(new URL(path, base), {
      method,
      headers: {
        apikey: config.serviceRoleKey,
        Authorization: `Bearer ${bearer}`,
        "Content-Type": "application/json",
      },
      body: data === undefined ? undefined : JSON.stringify(data),
      signal: AbortSignal.timeout(20000),
    });
    const value = await result.json().catch(() => ({}));
    if (!result.ok) {
      if (path.startsWith("/rest/v1/rpc/")) {
        const known: Record<string, number> = {
          management_denied: 403,
          administrator_protected: 403,
          invitation_unavailable: 403,
          invitation_password_required: 409,
          invitation_busy: 409,
          employee_session_active: 409,
          management_invalid: 400,
          management_conflict: 409,
          employee_duplicate: 409,
        };
        const message = typeof value?.message === "string" ? value.message : "";
        if (Object.hasOwn(known, message)) {
          throw new Failure(message, known[message]);
        }
        if (value?.code === "23505") {
          throw new Failure("employee_duplicate", 409);
        }
      }
      if (path === "/auth/v1/user") throw new Failure("management_denied", 401);
      if (
        method === "GET" && path.startsWith("/auth/v1/admin/users/") &&
        result.status === 404
      ) throw new Failure("auth_user_missing", 404);
      throw new Failure("management_unavailable");
    }
    return object(value);
  }
  const rpc = (actor: string, action: string, payload: Data) =>
    api("/rest/v1/rpc/employee_management", "POST", {
      p_actor_auth_id: actor,
      p_action: action,
      p_payload: payload,
    });
  function matchUser(user: Data, invitation: Data) {
    if (
      user.id !== invitation.auth_user_id || user.email !== invitation.email ||
      object(user.app_metadata).chantipoint_invitation_id !==
        invitation.invitation_id
    ) throw new Failure("invitation_unavailable", 403);
  }
  async function link(actor: string, invitation: string) {
    const prepared = await rpc(actor, "prepare_invitation", {
      invitation_id: invitation,
    });
    matchUser(
      await api(`/auth/v1/admin/users/${id(prepared.auth_user_id)}`, "GET"),
      prepared,
    );
    const lease = await rpc(actor, "begin_link", { invitation_id: invitation });
    const type = lease.confirmed === true ? "recovery" : "invite";
    const generated = await api("/auth/v1/admin/generate_link", "POST", {
      type,
      email: lease.email,
      redirect_to: setup.toString(),
    });
    // generate_link may CREATE for invite. A mismatched identity/type is never
    // returned; an uncertain issuance stays closed until a later safe retry.
    matchUser(generated, lease);
    if (
      generated.verification_type !== type ||
      typeof generated.hashed_token !== "string" ||
      !/^[A-Za-z0-9_-]{32,256}$/.test(generated.hashed_token)
    ) throw new Failure("invitation_unavailable", 403);
    await rpc(actor, "finish_link", {
      invitation_id: invitation,
      issuance_id: id(lease.issuance_id),
    });
    const url = new URL(setup);
    url.hash = new URLSearchParams({
      invitation: "1",
      invitation_id: invitation,
      issuance_id: id(lease.issuance_id),
      token_hash: generated.hashed_token,
      type,
    }).toString();
    return { profile_id: id(lease.profile_id), invitation_url: url.toString() };
  }
  return async (req: Request): Promise<Response> => {
    const origin = req.headers.get("origin");
    const headers: Record<string, string> = {
      "Content-Type": "application/json",
      "Cache-Control": "no-store",
      "Referrer-Policy": "no-referrer",
      Vary: "Origin",
    };
    if (origin && !config.allowedOrigins.includes(origin)) {
      return new Response(null, { status: 403, headers });
    }
    if (origin) headers["Access-Control-Allow-Origin"] = origin;
    headers["Access-Control-Allow-Headers"] =
      "authorization, apikey, content-type, x-client-info";
    headers["Access-Control-Allow-Methods"] = "POST, OPTIONS";
    if (req.method === "OPTIONS") {
      return new Response(null, { status: 204, headers });
    }
    try {
      if (req.method !== "POST") throw new Failure("management_invalid", 405);
      const bearer = req.headers.get("authorization")?.match(
        /^Bearer ([A-Za-z0-9._-]{1,8192})$/i,
      )?.[1];
      if (!bearer) throw new Failure("management_denied", 401);
      const input = await body(req), action = input.action;
      if (typeof action !== "string") {
        throw new Failure("management_invalid", 400);
      }
      const actor = id(
        (await api("/auth/v1/user", "GET", undefined, bearer)).id,
      );
      let result: Data;
      if (action === "create_invitation") {
        fields(input, ["action", "display_name", "email"], ["employee_number"]);
        profileInput(input);
        if (
          typeof input.email !== "string" || input.email.length > 255 ||
          !/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(input.email.trim())
        ) throw new Failure("management_invalid", 400);
        const reservation = await rpc(actor, "reserve_invitation", input);
        let authUser: Data | undefined;
        try {
          authUser = await api(
            `/auth/v1/admin/users/${id(reservation.auth_user_id)}`,
            "GET",
          );
        } catch (e) {
          if (!(e instanceof Failure && e.code === "auth_user_missing")) {
            throw e;
          }
        }
        if (!authUser) {
          try {
            authUser = await api("/auth/v1/admin/users", "POST", {
              id: id(reservation.auth_user_id),
              email: reservation.email,
              email_confirm: false,
              app_metadata: {
                chantipoint_invitation_id: id(reservation.invitation_id),
              },
            });
          } catch (_) {
            // Unknown response/concurrent create: resume only the same stamped UUID.
            try {
              authUser = await api(
                `/auth/v1/admin/users/${id(reservation.auth_user_id)}`,
                "GET",
              );
            } catch (_) {
              throw new Failure("management_unavailable");
            }
          }
        }
        matchUser(authUser, reservation);
        result = await link(actor, id(reservation.invitation_id));
      } else if (action === "reissue_invitation") {
        fields(input, ["action", "profile_id"]);
        const invitation = await rpc(actor, "invitation_for_profile", {
          profile_id: id(input.profile_id),
        });
        result = await link(actor, id(invitation.invitation_id));
      } else if (
        action === "check_invitation" || action === "complete_invitation"
      ) {
        fields(input, ["action", "invitation_id", "issuance_id"]);
        result = await rpc(actor, action, {
          invitation_id: id(input.invitation_id),
          issuance_id: id(input.issuance_id),
        });
      } else if (action === "list") {
        fields(input, ["action"], ["after"]);
        result = await rpc(
          actor,
          action,
          input.after == null ? {} : { after: id(input.after) },
        );
      } else if (["edit", "disable", "reactivate"].includes(action)) {
        fields(input, [
          "action",
          "profile_id",
          "request_id",
          ...(action === "edit" ? ["display_name", "expected_updated_at"] : []),
        ], action === "edit" ? ["employee_number"] : []);
        id(input.profile_id);
        id(input.request_id);
        if (action === "edit") {
          profileInput(input);
          if (
            typeof input.expected_updated_at !== "string" ||
            !Number.isFinite(Date.parse(input.expected_updated_at))
          ) throw new Failure("management_invalid", 400);
        }
        result = await rpc(actor, action, input);
      } else throw new Failure("management_invalid", 400);
      return new Response(JSON.stringify(result), { status: 200, headers });
    } catch (error) {
      // Never log/echo provider messages, request bodies, links, tokens or PII.
      const failure = error instanceof Failure
        ? error
        : new Failure("management_unavailable");
      return new Response(JSON.stringify({ error: failure.code }), {
        status: failure.status,
        headers,
      });
    }
  };
}
