import type { Metadata } from "next"

import { AuthFrame } from "@/features/auth/auth-shell"
import { SignUpForm } from "@/features/auth/sign-up-form"
import { afterAuth } from "@/lib/invitations"

export const metadata: Metadata = { title: "Create an account" }

export default async function Page({ searchParams }: PageProps<"/sign-up">) {
  return (
    <AuthFrame>
      <SignUpForm next={afterAuth((await searchParams).next)} />
    </AuthFrame>
  )
}
