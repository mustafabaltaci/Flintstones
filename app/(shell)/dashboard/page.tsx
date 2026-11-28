import type { Metadata } from "next"
import Link from "next/link"

import { buttonVariants } from "@/components/ui/button"
import { BoardList } from "@/features/workspace/board-list"
import { CommunityList } from "@/features/workspace/community-list"
import { PageHeader } from "@/kit/ui-patterns/page-header"
import { createClient } from "@/lib/database/server"
import { accessibleBoards, myCommunities } from "@/lib/database/workspace"

export const metadata: Metadata = { title: "Overview" }

export default async function Page() {
  const db = await createClient()
  const communities = await myCommunities(db)
  const boards = await accessibleBoards(db, communities)
  return (
    <>
      <PageHeader title="Birarada overview" description="Your communities and group task boards."
        actions={<Link href="/communities/new" className={buttonVariants()}>Create community</Link>}
      />
      <div className="grid items-start gap-4 lg:grid-cols-2">
        <CommunityList communities={communities} />
        <BoardList boards={boards} communities={communities} />
      </div>
    </>
  )
}
