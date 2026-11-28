import { PostgrestClient } from "@supabase/postgrest-js"
import { SignJWT } from "jose"
import { cache } from "react"

import { getCurrentSession } from "@/lib/auth"

export const createClient = cache(async () => {
  const user = (await getCurrentSession())?.user ?? null
  const url = process.env.POSTGREST_URL
  const secret = process.env.POSTGREST_JWT_SECRET
  if (!url || !secret) throw new Error("PostgREST settings are required.")

  const token = user && await new SignJWT({ role: "authenticated" })
    .setProtectedHeader({ alg: "HS256" })
    .setSubject(user.id)
    .setAudience("birarada")
    .setIssuedAt()
    .setExpirationTime("1m")
    .sign(new TextEncoder().encode(secret))

  return Object.assign(new PostgrestClient(url, {
    headers: token ? { Authorization: `Bearer ${token}` } : undefined,
    fetch: (input, init) => fetch(input, { ...init, cache: "no-store", signal: AbortSignal.timeout(10000) }),
  }), { user })
})

export type DatabaseClient = Awaited<ReturnType<typeof createClient>>
