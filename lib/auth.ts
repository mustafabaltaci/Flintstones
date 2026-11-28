import { betterAuth } from "better-auth"
import { APIError, createAuthMiddleware } from "better-auth/api"
import { nextCookies } from "better-auth/next-js"
import { headers } from "next/headers"
import { cache } from "react"

import { accountDeletion } from "@/lib/account-deletion"
import { getAccountPool } from "@/lib/database/account-pool"
import { termsVersion } from "@/lib/legal-versions"

function configureAuth() {
  const baseURL = process.env.APP_URL
  const secret = process.env.BETTER_AUTH_SECRET
  if (!baseURL || !secret) throw new Error("APP_URL and BETTER_AUTH_SECRET are required.")

  return betterAuth({
    baseURL,
    secret,
    database: getAccountPool(),
    user: {
      modelName: "users",
      additionalFields: {
        preferredLocale: { type: ["en", "tr"], defaultValue: "en", required: false },
        termsAcceptedVersion: { type: "string", fieldName: "terms_accepted_version", input: false, returned: false, required: false },
        termsAcceptedAt: { type: "date", fieldName: "terms_accepted_at", input: false, returned: false, required: false },
      },
    },
    hooks: {
      before: createAuthMiddleware(async (ctx) => {
        if (ctx.path === "/sign-up/email" && ctx.body?.termsVersion !== termsVersion) {
          throw new APIError("BAD_REQUEST", {
            code: "TERMS_ACCEPTANCE_REQUIRED",
            message: "Accept the current Terms of Service to create an account.",
          })
        }
      }),
    },
    databaseHooks: {
      user: {
        create: {
          before: async (user, ctx) => {
            if (ctx?.path === "/sign-up/email") {
              return { data: { ...user, termsAcceptedVersion: termsVersion, termsAcceptedAt: new Date() } }
            }
          },
        },
      },
    },
    emailAndPassword: { enabled: true, minPasswordLength: 8, maxPasswordLength: 72 },
    advanced: {
      database: { generateId: "uuid" },
      ipAddress: { ipAddressHeaders: ["x-real-ip"] },
    },
    rateLimit: { enabled: true, storage: "database", modelName: "rate_limit" },
    plugins: [accountDeletion, nextCookies()],
  })
}

let auth: ReturnType<typeof configureAuth> | undefined

export function getAuth() {
  return auth ??= configureAuth()
}

export const getCurrentSession = cache(async () => {
  const requestHeaders = await headers()
  if (!requestHeaders.has("cookie")) return null
  return getAuth().api.getSession({ headers: requestHeaders })
})

