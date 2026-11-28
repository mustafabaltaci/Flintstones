import type { Metadata } from "next"

import { BoardList } from "@/features/workspace/board-list"
import { PageHeader } from "@/kit/ui-patterns/page-header"
import { createClient } from "@/lib/database/server"
import { accessibleBoards, myCommunities } from "@/lib/database/workspace"

export const metadata: Metadata = { title: "Task boards" }

export default async function Page() {
  const db = await createClient()
  const communities = await myCommunities(db)
  const boards = await accessibleBoards(db, communities)
  return (
    <>
      <PageHeader title="Task boards" description="Shared work in your groups." />
      <BoardList boards={boards} communities={communities} />
    </>
  )
}
