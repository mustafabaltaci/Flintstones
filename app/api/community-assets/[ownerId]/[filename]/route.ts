import { getAccountPool } from "@/lib/database/account-pool"
import { UUID } from "@/lib/database/workspace"

export async function GET(_: Request, { params }: RouteContext<"/api/community-assets/[ownerId]/[filename]">) {
  const { ownerId, filename } = await params
  const assetId = filename.endsWith(".webp") ? filename.slice(0, -5) : ""
  if (!UUID.test(ownerId) || !UUID.test(assetId)) return new Response(null, { status: 404 })

  const { rows } = await getAccountPool().query<{ content: Buffer }>(
    "select content from auth.community_assets where owner_id = $1 and id = $2", [ownerId, assetId],
  )
  if (!rows[0]) return new Response(null, { status: 404 })
  return new Response(new Uint8Array(rows[0].content), {
    headers: {
      "Content-Type": "image/webp",
      "Cache-Control": "public, max-age=3600",
      "X-Content-Type-Options": "nosniff",
    },
  })
}

