import type { Metadata } from "next"
import Link from "next/link"

import { buttonVariants } from "@/components/ui/button"
import { CommunityList } from "@/features/workspace/community-list"
import { PageHeader } from "@/kit/ui-patterns/page-header"
import { createClient } from "@/lib/database/server"
import { myCommunities } from "@/lib/database/workspace"

export const metadata: Metadata = { title: "Communities" }

export default async function Page() {
  const db = await createClient()
  const communities = await myCommunities(db)
  return (
    <>
      <PageHeader title="Communities" actions={<Link href="/communities/new" className={buttonVariants()}>Create community</Link>} />
      <CommunityList communities={communities} />
    </>
  )
}
