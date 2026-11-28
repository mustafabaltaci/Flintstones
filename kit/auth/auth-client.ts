async function postAuth(path: string, body: Record<string, string>, errorMessage: string) {
  const response = await fetch(`/api/auth/${path}`, {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify(body),
  })

  if (response.status === 429) throw new Error("Too many attempts. Try again in a minute.")
  if (!response.ok) {
    const body = await response.json().catch(() => null)
    if (body?.code === "TERMS_ACCEPTANCE_REQUIRED") {
      throw new Error("Reload this page and review the current Terms of Service before signing up.")
    }
    throw new Error(errorMessage)
  }
}

export const authClient = {
  signIn(email: string, password: string) {
    return postAuth("sign-in/email", { email, password }, "Check your email and password and try again.")
  },
  signUp(input: { name: string; email: string; password: string; termsVersion: string }) {
    return postAuth("sign-up/email", input, "Could not create your account. Check your details and try again.")
  },
  signOut() {
    return postAuth("sign-out", {}, "Could not sign out. Please try again.")
  },
}
