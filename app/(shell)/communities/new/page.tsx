import type { Metadata } from "next"
import { redirect } from "next/navigation"

import { CommunityBuilder } from "@/features/workspace/community-builder"
import { PageHeader } from "@/kit/ui-patterns/page-header"
import { getCurrentSession } from "@/lib/auth"

export const metadata: Metadata = { title: "Create community" }

export default async function Page() {
  const session = await getCurrentSession()
  if (!session) redirect("/sign-in")
  return (
    <>
      <PageHeader title="Create community" />
      <CommunityBuilder initialName={session.user.name.slice(0, 60)} />
    </>
  )
}

