import { updateCommunityQuestions } from "@/lib/database/update-community-questions"

export async function POST(request: Request, { params }: RouteContext<"/api/communities/[communityId]/group-types/[groupTypeId]/questions">) {
  const { communityId, groupTypeId } = await params
  return updateCommunityQuestions(request, communityId, groupTypeId)
}
