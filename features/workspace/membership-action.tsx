import { ConfirmRecordAction } from "./confirm-record-action"

const actions = {
  leave_group: {
    label: "Leave group",
    title: "Leave this group?",
    description: "You will stay in the community. If you are the last member, the group and its board will be deleted.",
  },
  leave_community: {
    label: "Leave community",
    title: "Leave this community?",
    description: "Your community profile and memberships will be removed. If you are the last member of your group, the group and its board will be deleted.",
  },
  remove_member: {
    label: "Remove member",
    title: "Remove this member from the community?",
    description: "Their community profile and memberships will be removed. If they are the last member of their group, the group and its board will be deleted.",
  },
} as const

export function MembershipAction({ communityId, memberId, action, groupId }: {
  communityId: string
  memberId: string
} & ({ action: "leave_group"; groupId: string } | { action: "leave_community" | "remove_member"; groupId?: never })) {
  return (
    <ConfirmRecordAction endpoint={`/api/communities/${communityId}/members/${memberId}/membership`} {...actions[action]}>
      <input type="hidden" name="action" value={action} />
      {groupId && <input type="hidden" name="groupId" value={groupId} />}
    </ConfirmRecordAction>
  )
}
