export function isSameOriginRequest(request: Request) {
  const origin = request.headers.get("origin")
  if (!origin) return false
  try {
    return new URL(origin).origin === new URL(process.env.APP_URL ?? request.url).origin
  } catch {
    return false
  }
}
