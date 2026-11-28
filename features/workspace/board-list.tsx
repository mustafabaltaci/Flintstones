import Link from "next/link"
import { ClipboardListIcon } from "lucide-react"

import { buttonVariants } from "@/components/ui/button"
import { Widget, WidgetHeader } from "@/kit/widgets/widget"
import { groupTitle, type Community, type Group } from "@/lib/database/workspace"

export function BoardList({ boards, communities }: { boards: Group[]; communities: Community[] }) {
  return (
    <Widget>
      <WidgetHeader title={<h2>Your task boards</h2>} icon={ClipboardListIcon} />
      {boards.length ? (
        <ul className="divide-y px-(--card-spacing)">
          {boards.map((board) => (
            <li key={board.id}>
              <Link href={`/tasks/${board.id}`} className="block rounded-md py-3 font-medium hover:text-primary focus-visible:outline-2 focus-visible:outline-ring">
                {groupTitle(board)}
                <span className="block text-sm font-normal text-muted-foreground">{communities.find((community) => community.id === board.community_id)?.name}</span>
              </Link>
            </li>
          ))}
        </ul>
      ) : (
        <div className="flex flex-col items-start gap-3 px-(--card-spacing)">
          <p className="text-sm text-muted-foreground">Open a group in one of your communities to create its task board.</p>
          <Link href="/communities" className={buttonVariants({ variant: "outline" })}>Open communities</Link>
        </div>
      )}
    </Widget>
  )
}
