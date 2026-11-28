import type { Metadata } from "next"

import { AuthFrame } from "@/features/auth/auth-shell"
import { SignInForm } from "@/features/auth/sign-in-form"
import { afterAuth } from "@/lib/invitations"

export const metadata: Metadata = { title: "Sign in" }

export default async function Page({ searchParams }: PageProps<"/sign-in">) {
  const { accountDeleted, next } = await searchParams
  return (
    <AuthFrame>
      {accountDeleted === "1" && (
        <p role="status" className="mb-5 rounded-lg border bg-muted p-3 text-sm">Your Birarada account was permanently deleted.</p>
      )}
      <SignInForm next={afterAuth(next)} />
    </AuthFrame>
  )
}
