import { createHandler } from "./handler.ts";

Deno.serve(createHandler({
  supabaseUrl: Deno.env.get("SUPABASE_URL") ?? "",
  serviceRoleKey: Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "",
  invitationUrl: Deno.env.get("EMPLOYEE_INVITATION_URL") ?? "",
  allowedOrigins: (Deno.env.get("EMPLOYEE_MANAGEMENT_ORIGINS") ?? "").split(",")
    .map((s) => s.trim()).filter(Boolean),
}));
