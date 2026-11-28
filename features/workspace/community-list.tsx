import { ArrowUpRightIcon, UsersRoundIcon } from "lucide-react"
import Link from "next/link"

import { buttonVariants } from "@/components/ui/button"
import { Widget, WidgetHeader } from "@/kit/widgets/widget"
import { categoryLabel, type Community } from "@/lib/database/workspace"

export function CommunityList({ communities }: { communities: Community[] }) {
  return (
    <Widget>
      <WidgetHeader title={<h2>Your communities</h2>} icon={UsersRoundIcon} />
      {communities.length ? (
        <ul className="divide-y px-(--card-spacing)">
          {communities.map((community) => (
            <li key={community.id}>
              <Link href={`/communities/${community.id}`} className="flex items-center justify-between gap-4 rounded-md py-3.5 hover:text-primary focus-visible:outline-2 focus-visible:outline-ring">
                <span>
                  <span className="block font-medium">{community.name}</span>
                  <span className="text-sm text-muted-foreground">{categoryLabel(community.category, community.category_detail)}</span>
                </span>
                <ArrowUpRightIcon className="size-4 shrink-0" aria-hidden />
              </Link>
            </li>
          ))}
        </ul>
      ) : (
        <div className="flex flex-col items-start gap-3 px-(--card-spacing)">
          <p className="text-sm text-muted-foreground">Your communities will appear here after you create one or accept an invitation.</p>
          <Link href="/communities/new" className={buttonVariants({ variant: "outline" })}>Create your first community</Link>
        </div>
      )}
    </Widget>
  )
}
