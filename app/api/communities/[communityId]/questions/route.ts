import { updateCommunityQuestions } from "@/lib/database/update-community-questions"

export async function POST(request: Request, { params }: RouteContext<"/api/communities/[communityId]/questions">) {
  const { communityId } = await params
  return updateCommunityQuestions(request, communityId, null)
}
