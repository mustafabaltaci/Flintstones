import type { Metadata } from "next"
import Link from "next/link"
import { redirect } from "next/navigation"

import { AccountDeletionControl } from "@/features/auth/account-deletion-control"
import { PageHeader } from "@/kit/ui-patterns/page-header"
import { getCurrentSession } from "@/lib/auth"

export const metadata: Metadata = { title: "Account" }

export default async function Page() {
  const session = await getCurrentSession()
  if (!session) redirect("/sign-in")
  return (
    <>
      <PageHeader title="Account" />
      <dl className="grid max-w-xl gap-4 rounded-2xl border bg-card p-5">
        <div><dt className="text-sm text-muted-foreground">Name</dt><dd className="font-medium">{session.user.name}</dd></div>
        <div><dt className="text-sm text-muted-foreground">Email</dt><dd className="break-all font-medium">{session.user.email}</dd></div>
      </dl>
      <section className="mt-5 grid max-w-xl gap-3 rounded-2xl border bg-card p-5">
        <h2 className="font-semibold">Privacy and terms</h2>
        <div className="flex flex-wrap gap-4 text-sm text-primary">
          <Link href="/privacy" className="underline underline-offset-4">Privacy Policy</Link>
          <Link href="/terms" className="underline underline-offset-4">Terms of Service</Link>
        </div>
      </section>
      <section className="mt-5 grid max-w-xl justify-items-start gap-3 rounded-2xl border border-destructive/30 bg-card p-5 scroll-mt-5" id="delete-account">
        <h2 className="font-semibold">Account deletion</h2>
        <p className="text-sm text-muted-foreground">Permanently delete your account, the communities you own, and the groups you lead.</p>
        <AccountDeletionControl />
      </section>
    </>
  )
}
