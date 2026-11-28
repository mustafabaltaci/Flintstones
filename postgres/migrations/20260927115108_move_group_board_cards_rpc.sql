create or replace function public.move_community_group_board_card(
  p_group_id uuid,
  p_card_id uuid,
  p_list_id uuid
)
returns boolean
language plpgsql
security invoker
set search_path = ''
as $$
declare
  v_sort_order integer;
begin
  if (select auth.uid()) is null or not private.is_group_board_member(p_group_id) then
    raise exception 'only group members can move board cards' using errcode = '42501';
  end if;

  if not exists (
    select 1 from public.community_group_board_cards c
    where c.id = p_card_id and c.group_id = p_group_id
  ) then
    raise exception 'the card does not belong to this board' using errcode = '22023';
  end if;

  perform 1 from public.community_group_board_lists l
  where l.id = p_list_id and l.group_id = p_group_id
  for update;
  if not found then
    raise exception 'the list does not belong to this board' using errcode = '22023';
  end if;

  select coalesce(max(c.sort_order), -1) + 1 into v_sort_order
  from public.community_group_board_cards c
  where c.list_id = p_list_id;

  update public.community_group_board_cards c
  set list_id = p_list_id, sort_order = v_sort_order, updated_at = now()
  where c.id = p_card_id and c.group_id = p_group_id;

  return true;
end;
$$;

revoke all on function public.move_community_group_board_card(uuid, uuid, uuid) from public, anon, authenticated;
grant execute on function public.move_community_group_board_card(uuid, uuid, uuid) to authenticated;
