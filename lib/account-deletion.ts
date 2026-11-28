import type { BetterAuthPlugin } from "better-auth"
import { APIError, createAuthEndpoint, sensitiveSessionMiddleware } from "better-auth/api"
import { deleteSessionCookie } from "better-auth/cookies"
import { getAccountPool } from "@/lib/database/account-pool"

export const accountDeletion = {
  id: "account-deletion",
  endpoints: {
    deleteAccount: createAuthEndpoint("/delete-account", {
      method: "POST",
      use: [sensitiveSessionMiddleware],
    }, async (ctx) => {
      const body = ctx.body as { confirmation?: unknown; password?: unknown } | null | undefined
      if (body?.confirmation !== "DELETE") {
        throw new APIError("UNPROCESSABLE_ENTITY", { code: "CONFIRMATION_REQUIRED", message: "Type DELETE to confirm account removal." })
      }

      const { password } = body
      const { id } = ctx.context.session.user
      if (typeof password !== "string" || !password || password.length > ctx.context.password.config.maxPasswordLength) {
        throw new APIError("BAD_REQUEST", { code: "INVALID_PASSWORD", message: "Enter your current password." })
      }
      const credentials = await ctx.context.internalAdapter.findCredentialAccount(id)
      if (!credentials?.password || !await ctx.context.password.verify({ hash: credentials.password, password })) {
        throw new APIError("BAD_REQUEST", { code: "INVALID_PASSWORD", message: "The password is incorrect." })
      }

      // Foreign keys remove the sessions, credentials, and dependent app data in the same transaction.
      await getAccountPool().query("delete from auth.users where id = $1", [id])
      deleteSessionCookie(ctx)
      return ctx.json({ deleted: true })
    }),
  },
  rateLimit: [{ pathMatcher: (path) => path === "/delete-account", window: 60, max: 5 }],
} satisfies BetterAuthPlugin
