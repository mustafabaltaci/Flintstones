export const COMMUNITY_TOKEN = /^[a-f0-9]{32}$/i

export const accountDeletionPath = "/settings#delete-account"

export function afterAuth(value: string | string[] | undefined) {
  if (value === accountDeletionPath) return accountDeletionPath
  return typeof value === "string" && /^\/(?:g\/[a-f0-9]{32}|c\/[a-f0-9]{32}(?:\?group=[a-f0-9]{32})?)$/i.test(value)
    ? value
    : "/dashboard"
}

export function authLink(path: "/sign-in" | "/sign-up", next: string) {
  return next === "/dashboard" ? path : `${path}?next=${encodeURIComponent(next)}`
}

