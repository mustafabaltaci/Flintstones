import Link from "next/link"
import { notFound } from "next/navigation"

import { Badge } from "@/components/ui/badge"
import { buttonVariants } from "@/components/ui/button"
import { PageHeader } from "@/kit/ui-patterns/page-header"
import { createClient } from "@/lib/database/server"
import { communityMembership, records, UUID } from "@/lib/database/workspace"

const pageSize = 40
type Member = { id: string; display_name: string; group_id: string | null; role: "member" | "owner" | "manager" }

export default async function Page({ params, searchParams }: PageProps<"/communities/[communityId]/members">) {
  const { communityId } = await params
  if (!UUID.test(communityId)) notFound()
  const db = await createClient()
  const membership = await communityMembership(db, communityId)
  if (!membership) notFound()

  const { page } = await searchParams
  const number = typeof page === "string" && /^[1-9][0-9]{0,5}$/.test(page) ? Number(page) : 1
  const offset = (number - 1) * pageSize
  const [communityResult, membersResult] = await Promise.all([
    db.from("communities").select("name").eq("id", communityId).single(),
    db.from("community_members").select("id,display_name,group_id,role", { count: "exact" }).eq("community_id", communityId)
      .order("display_name").order("id").range(offset, offset + pageSize - 1).overrideTypes<Member[]>(),
  ])

  const community = records(communityResult)
  if (!community) notFound()
  if (membersResult.error?.code === "PGRST103") notFound()
  const members = records(membersResult) ?? []
  const pages = Math.ceil((membersResult.count ?? 0) / pageSize)
  const href = `/communities/${communityId}/members`
  if (number > Math.max(pages, 1)) notFound()

  return (
    <>
      <PageHeader title="Members" description={community.name}
        actions={<Link href={`/communities/${communityId}`} className={buttonVariants({ variant: "outline" })}>Back to community</Link>} />
      <section className="max-w-2xl rounded-xl border bg-card p-4 sm:p-5">
        <ul className="divide-y">
          {members.map((member) => (
            <li key={member.id}>
              <Link href={`${href}/${member.id}`}
                className="flex flex-wrap items-center justify-between gap-2 rounded-md py-3 hover:text-primary focus-visible:outline-2 focus-visible:outline-ring">
                <span className="wrap-anywhere font-medium">{member.display_name}{member.id === membership.member_id && " (you)"}</span>
                <div className="flex flex-wrap gap-2">
                  {member.role !== "member" && <Badge variant="outline">{member.role === "owner" ? "Owner" : "Manager"}</Badge>}
                  {!member.group_id && <Badge variant="secondary">Without a group</Badge>}
                </div>
              </Link>
            </li>
          ))}
        </ul>
        {pages > 1 && (
          <nav aria-label="Member pages" className="mt-3 flex flex-wrap items-center gap-3 border-t pt-3 text-sm">
            {number > 1 && <Link className={buttonVariants({ variant: "outline" })} href={`${href}?page=${number - 1}`}>Previous</Link>}
            <span className="text-muted-foreground">Page {number} of {pages}</span>
            {number < pages && <Link className={buttonVariants({ variant: "outline" })} href={`${href}?page=${number + 1}`}>Next</Link>}
          </nav>
        )}
      </section>
    </>
  )
}
