import Link from "next/link"
import type { ReactNode } from "react"

import { BrandLogo } from "@/components/chronicle/brand-logo"
import { buttonVariants } from "@/components/ui/button"
import { authLink } from "@/lib/invitations"

export function InvitationFrame({ title, subtitle, children }: { title: string; subtitle: string; children: ReactNode }) {
  return (
    <main className="mx-auto w-full max-w-xl px-4 py-8 sm:py-12">
      <Link href="/" aria-label="Birarada home"><BrandLogo /></Link>
      <article className="mt-7 grid gap-5 rounded-xl border bg-card p-4 sm:p-7">
        <header>
          <p className="text-sm text-muted-foreground">{subtitle}</p>
          <h1 className="mt-1 break-words font-heading text-3xl font-semibold tracking-tight">{title}</h1>
        </header>
        {children}
      </article>
    </main>
  )
}

export function InvitationSignIn({ next }: { next: string }) {
  return (
    <div className="flex flex-wrap gap-2">
      <Link href={authLink("/sign-in", next)} className={buttonVariants()}>Sign in to join</Link>
      <Link href={authLink("/sign-up", next)} className={buttonVariants({ variant: "outline" })}>Create an account</Link>
    </div>
  )
}

