"use client";

import { useState, type FormEvent } from "react";
import { useRouter } from "next/navigation";
import { ArrowDown, ArrowUp, CalendarDays, Check, CheckSquare2, MessageCircle, Plus, X } from "lucide-react";
import styles from "./board.module.css";

export type BoardList = { id: string; name: string; kind: "todo" | "doing" | "done" | null; sort_order: number };
export type BoardMember = { id: string; display_name: string };
export type BoardItem = { id: string; checklist_id: string; title: string; is_complete: boolean; sort_order: number };
export type BoardChecklist = { id: string; card_id: string; title: string; sort_order: number; items: BoardItem[] };
export type BoardComment = { id: string; card_id: string; author_member_id: string | null; body: string; created_at: string };
export type BoardCard = { id: string; group_id: string; list_id: string; title: string; description: string; assignee_member_id: string | null; due_date: string | null; sort_order: number; created_by_member_id: string | null; created_at: string; updated_at: string; comments: BoardComment[]; checklists: BoardChecklist[] };

type Props = { groupId: string; lists: BoardList[]; cards: BoardCard[]; members: BoardMember[]; isLeader: boolean; locale: "en" | "tr" };

export function GroupBoard({ groupId, lists, cards, members, isLeader, locale }: Props) {
  const router = useRouter();
  const tr = locale === "tr";
  const [activeCard, setActiveCard] = useState<BoardCard | null>(null);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState("");
  const [showListForm, setShowListForm] = useState(false);
  const [editingList, setEditingList] = useState<string | null>(null);
  const [listDraft, setListDraft] = useState("");
  const [draggingCardId, setDraggingCardId] = useState<string | null>(null);
  const [draggingListId, setDraggingListId] = useState<string | null>(null);
  const [boardCards, setBoardCards] = useState(cards);
  const [syncedCards, setSyncedCards] = useState(cards);
  const [movingCardId, setMovingCardId] = useState<string | null>(null);
  const [moveSaved, setMoveSaved] = useState(false);

  if (cards !== syncedCards) {
    setSyncedCards(cards);
    setBoardCards(cards);
  }

  async function send(method: "POST" | "PATCH" | "DELETE", data: Record<string, unknown>, query = "") {
    setBusy(true); setError("");
    try {
      const response = await fetch(`/api/groups/${groupId}/board${query}`, { method, headers: { "Content-Type": "application/json" }, body: method === "DELETE" ? undefined : JSON.stringify(data) });
      const payload = await response.json();
      if (!response.ok) { setError(payload.error ?? (tr ? "İşlem tamamlanamadı." : "The change could not be saved.")); return false; }
      router.refresh();
      return true;
    } catch { setError(tr ? "Bağlantı kurulamadı. Yeniden deneyin." : "Couldn't connect. Try again."); return false; }
    finally { setBusy(false); }
  }

  async function addList(event: FormEvent<HTMLFormElement>) {
    event.preventDefault(); const target = event.currentTarget; const form = new FormData(target);
    const ok = await send("POST", { action: "create-list", name: form.get("name") });
    if (ok) { target.reset(); setShowListForm(false); }
  }
  async function addCard(event: FormEvent<HTMLFormElement>, listId: string) {
    event.preventDefault(); const target = event.currentTarget; const form = new FormData(target);
    const ok = await send("POST", { action: "create-card", listId, title: form.get("title") });
    if (ok) target.reset();
  }
  async function saveListName(event: FormEvent<HTMLFormElement>, listId: string) {
    event.preventDefault();
    const ok = await send("PATCH", { action: "rename-list", listId, name: listDraft });
    if (ok) setEditingList(null);
  }
  async function reorderList(listId: string, delta: -1 | 1) {
    const ordered = [...lists]; const from = ordered.findIndex(item => item.id === listId); const to = from + delta;
    if (to < 0 || to >= ordered.length) return;
    const [moved] = ordered.splice(from, 1); ordered.splice(to, 0, moved);
    await send("PATCH", { action: "reorder-lists", listIds: ordered.map(item => item.id) });
  }

  async function moveCard(cardId: string, listId: string) {
    if (movingCardId) return;
    const card = boardCards.find(item => item.id === cardId);
    if (!card || card.list_id === listId) return;
    const previousCards = boardCards;
    const nextOrder = boardCards.filter(item => item.list_id === listId).length;
    setBoardCards(current => current.map(item => item.id === cardId ? { ...item, list_id: listId, sort_order: nextOrder } : item));
    setMovingCardId(cardId);
    setMoveSaved(false);
    const ok = await send("PATCH", { action: "move-card", cardId, listId });
    if (!ok) {
      setBoardCards(previousCards);
      setMovingCardId(null);
      return;
    }
    setMoveSaved(true);
    window.setTimeout(() => {
      setMovingCardId(current => current === cardId ? null : current);
      setMoveSaved(false);
    }, 900);
  }

  return <section className={styles.boardArea} aria-label={tr ? "Grup panosu" : "Group board"}>
    <div className={styles.boardToolbar}>
      <div className={styles.boardHint}><span />{tr ? "Kartları listeler arasında taşıyarak ilerlemeyi gösterin." : "Move cards between lists to show progress."}</div>
      {isLeader && <button type="button" className={styles.addListButton} onClick={() => setShowListForm(value => !value)}><Plus size={16} />{tr ? "Liste ekle" : "Add a list"}</button>}
    </div>
    {showListForm && <form className={styles.listForm} onSubmit={addList}><input name="name" autoFocus maxLength={50} placeholder={tr ? "Liste adı" : "List name"} required /><button disabled={busy}>{tr ? "Ekle" : "Add"}</button><button type="button" className={styles.cancelButton} onClick={() => setShowListForm(false)} aria-label={tr ? "Vazgeç" : "Cancel"}><X size={16} /></button></form>}
    {error && <p className={styles.error} role="alert">{error}</p>}
    <div className={styles.columns}>
      {lists.map(list => {
        const listCards = boardCards.filter(card => card.list_id === list.id);
        const defaultName = list.kind === "todo" ? (tr ? "Yapılacak" : "To do") : list.kind === "doing" ? (tr ? "Devam ediyor" : "In progress") : list.kind === "done" ? (tr ? "Tamamlandı" : "Done") : list.name;
        return <section className={`${styles.column} ${draggingCardId || draggingListId ? styles.dropTarget : ""}`} key={list.id} onDragOver={event => event.preventDefault()} onDrop={event => { event.preventDefault(); if (draggingCardId) void moveCard(draggingCardId, list.id); if (draggingListId && isLeader && draggingListId !== list.id) { const ordered = [...lists]; const from = ordered.findIndex(item => item.id === draggingListId); const to = ordered.findIndex(item => item.id === list.id); const [moved] = ordered.splice(from, 1); ordered.splice(to, 0, moved); void send("PATCH", { action: "reorder-lists", listIds: ordered.map(item => item.id) }); } setDraggingCardId(null); setDraggingListId(null); }}>
          <header className={styles.columnHeader}>
            {editingList === list.id ? <form onSubmit={event => saveListName(event, list.id)} className={styles.renameForm}><input value={listDraft} onChange={event => setListDraft(event.target.value)} maxLength={50} required aria-label={tr ? "Liste adı" : "List name"} /><button disabled={busy} aria-label={tr ? "Kaydet" : "Save list name"}><Check size={15} /></button></form> : <h2 draggable={isLeader} onDragStart={() => setDraggingListId(list.id)} onDragEnd={() => setDraggingListId(null)} title={isLeader ? (tr ? "Sıralamak için sürükle" : "Drag to reorder") : undefined}>{defaultName}</h2>}
            <span>{listCards.length}</span>
            {isLeader && <div className={styles.listActions}><button type="button" disabled={list.sort_order === 0} onClick={() => void reorderList(list.id, -1)} aria-label={tr ? "Listeyi yukarı taşı" : "Move list up"}><ArrowUp size={13} /></button><button type="button" disabled={list.sort_order === lists.length - 1} onClick={() => void reorderList(list.id, 1)} aria-label={tr ? "Listeyi aşağı taşı" : "Move list down"}><ArrowDown size={13} /></button>{list.kind === null && <><button type="button" onClick={() => { setEditingList(list.id); setListDraft(list.name); }} aria-label={tr ? "Listeyi yeniden adlandır" : "Rename list"}>···</button><button type="button" onClick={() => void send("DELETE", {}, `?kind=list&id=${list.id}`)} aria-label={tr ? "Listeyi sil" : "Delete list"}><X size={14} /></button></>}</div>}
          </header>
          <div className={styles.cardStack}>
            {listCards.map(card => {
              const assignee = members.find(member => member.id === card.assignee_member_id);
              const checklistItems = card.checklists.flatMap(item => item.items);
              const completeItems = checklistItems.filter(item => item.is_complete).length;
              return <button type="button" draggable className={`${styles.card} ${draggingCardId === card.id ? styles.dragging : ""} ${movingCardId === card.id ? styles.cardMoved : ""}`} key={card.id} onDragStart={() => setDraggingCardId(card.id)} onDragEnd={() => setDraggingCardId(null)} onClick={() => setActiveCard(card)}>
                <span className={styles.cardTitle}>{card.title}</span>
                {movingCardId === card.id && <span className={styles.moveStatus} role="status">{moveSaved ? (tr ? "Taşındı" : "Moved") : (tr ? "Taşınıyor…" : "Moving…")}</span>}
                {(card.description || checklistItems.length > 0 || card.comments.length > 0) && <span className={styles.cardIndicators}>{card.description && <span>{tr ? "Açıklama" : "Description"}</span>}{checklistItems.length > 0 && <span><CheckSquare2 size={13} />{completeItems}/{checklistItems.length}</span>}{card.comments.length > 0 && <span><MessageCircle size={13} />{card.comments.length}</span>}</span>}
                <span className={styles.cardMeta}>{card.due_date && <span><CalendarDays size={13} />{new Date(`${card.due_date}T00:00:00`).toLocaleDateString(locale, { day: "numeric", month: "short" })}</span>}{assignee && <span className={styles.assignee}>{assignee.display_name.slice(0, 1).toLocaleUpperCase()}</span>}</span>
              </button>;
            })}
          </div>
          <form className={styles.addCardForm} onSubmit={event => addCard(event, list.id)}><input name="title" maxLength={120} required placeholder={tr ? "Bir kart ekle…" : "Add a card…"} aria-label={tr ? `${defaultName} listesine kart ekle` : `Add a card to ${defaultName}`} /><button disabled={busy} aria-label={tr ? "Kart ekle" : "Add card"}><Plus size={17} /></button></form>
        </section>;
      })}
    </div>
    {activeCard && <CardDialog card={boardCards.find(card => card.id === activeCard.id) ?? activeCard} lists={lists} members={members} locale={locale} busy={busy} error={error} onClose={() => { setActiveCard(null); setError(""); }} onSend={send} />}
  </section>;
}

function CardDialog({ card, lists, members, locale, busy, error, onClose, onSend }: { card: BoardCard; lists: BoardList[]; members: BoardMember[]; locale: "en" | "tr"; busy: boolean; error: string; onClose: () => void; onSend: (method: "POST" | "PATCH" | "DELETE", data: Record<string, unknown>, query?: string) => Promise<boolean> }) {
  const tr = locale === "tr";
  const [title, setTitle] = useState(card.title);
  const [description, setDescription] = useState(card.description);
  const [dueDate, setDueDate] = useState(card.due_date ?? "");
  const [assigneeMemberId, setAssigneeMemberId] = useState(card.assignee_member_id ?? "");
  const [listId, setListId] = useState(card.list_id);
  const [comment, setComment] = useState("");
  const [itemTitle, setItemTitle] = useState("");
  const [checklistTitle, setChecklistTitle] = useState("");
  async function save(event: FormEvent<HTMLFormElement>) { event.preventDefault(); await onSend("PATCH", { action: "update-card", cardId: card.id, title, description, dueDate, assigneeMemberId }); }
  async function addComment(event: FormEvent<HTMLFormElement>) { event.preventDefault(); if (await onSend("POST", { action: "comment", cardId: card.id, body: comment })) setComment(""); }
  async function addChecklist(event: FormEvent<HTMLFormElement>) { event.preventDefault(); if (await onSend("POST", { action: "checklist", cardId: card.id, title: checklistTitle })) setChecklistTitle(""); }
  async function addItem(event: FormEvent<HTMLFormElement>, checklistId: string) { event.preventDefault(); if (await onSend("POST", { action: "checklist-item", checklistId, title: itemTitle })) setItemTitle(""); }

  return <div className={styles.scrim} role="presentation" onMouseDown={event => { if (event.target === event.currentTarget) onClose(); }}><section className={styles.dialog} role="dialog" aria-modal="true" aria-labelledby="card-dialog-title" onKeyDown={event => { if (event.key === "Escape") onClose(); }}>
    <header><div><span>{tr ? "KART" : "CARD"}</span><h2 id="card-dialog-title">{card.title}</h2></div><button type="button" onClick={onClose} aria-label={tr ? "Kapat" : "Close card"}><X size={18} /></button></header>
    {error && <p className={styles.dialogError} role="alert">{error}</p>}
    <form className={styles.cardEditor} onSubmit={save}>
      <label>{tr ? "Başlık" : "Title"}<input value={title} onChange={event => setTitle(event.target.value)} maxLength={120} required /></label>
      <label>{tr ? "Açıklama" : "Description"}<textarea value={description} onChange={event => setDescription(event.target.value)} maxLength={4000} rows={3} placeholder={tr ? "Bu kartta ne yapılacak?" : "What needs to be done?"} /></label>
      <div className={styles.fieldRow}><label>{tr ? "Sorumlu" : "Assigned to"}<select value={assigneeMemberId} onChange={event => setAssigneeMemberId(event.target.value)}><option value="">{tr ? "Atama yok" : "No assignee"}</option>{members.map(member => <option key={member.id} value={member.id}>{member.display_name}</option>)}</select></label><label>{tr ? "Son tarih" : "Due date"}<input type="date" value={dueDate} onChange={event => setDueDate(event.target.value)} /></label></div>
      <div className={styles.fieldRow}><label>{tr ? "Liste" : "List"}<select value={listId} onChange={event => { setListId(event.target.value); void onSend("PATCH", { action: "move-card", cardId: card.id, listId: event.target.value }); }}>{lists.map(list => <option key={list.id} value={list.id}>{list.kind === "todo" ? (tr ? "Yapılacak" : "To do") : list.kind === "doing" ? (tr ? "Devam ediyor" : "In progress") : list.kind === "done" ? (tr ? "Tamamlandı" : "Done") : list.name}</option>)}</select></label><button className={styles.saveButton} disabled={busy}>{tr ? "Kaydet" : "Save"}</button></div>
    </form>
    <section className={styles.dialogSection}><h3><CheckSquare2 size={16} />{tr ? "Kontrol listesi" : "Checklist"}</h3>
      {card.checklists.map(checklist => <div className={styles.checklist} key={checklist.id}><b>{checklist.title}</b>{checklist.items.map(item => <label key={item.id}><input type="checkbox" checked={item.is_complete} onChange={event => void onSend("PATCH", { action: "toggle-checklist-item", itemId: item.id, isComplete: event.target.checked })} /><span>{item.title}</span></label>)}<form onSubmit={event => addItem(event, checklist.id)}><input value={itemTitle} onChange={event => setItemTitle(event.target.value)} maxLength={160} placeholder={tr ? "Madde ekle…" : "Add an item…"} required /><button disabled={busy} aria-label={tr ? "Madde ekle" : "Add item"}><Plus size={15} /></button></form></div>)}
      <form className={styles.inlineAdd} onSubmit={addChecklist}><input value={checklistTitle} onChange={event => setChecklistTitle(event.target.value)} maxLength={80} placeholder={tr ? "Kontrol listesi ekle…" : "Add a checklist…"} required /><button disabled={busy}><Plus size={15} />{tr ? "Ekle" : "Add"}</button></form>
    </section>
    <section className={styles.dialogSection}><h3><MessageCircle size={16} />{tr ? "Yorumlar" : "Comments"}</h3><div className={styles.comments}>{card.comments.map(item => <article key={item.id}><b>{members.find(member => member.id === item.author_member_id)?.display_name ?? (tr ? "Eski üye" : "Former member")}</b><p>{item.body}</p><time>{new Date(item.created_at).toLocaleString(locale, { dateStyle: "medium", timeStyle: "short" })}</time></article>)}</div><form className={styles.inlineAdd} onSubmit={addComment}><input value={comment} onChange={event => setComment(event.target.value)} maxLength={2000} placeholder={tr ? "Yorum yaz…" : "Write a comment…"} required /><button disabled={busy}><Plus size={15} />{tr ? "Gönder" : "Post"}</button></form></section>
    <footer><button type="button" className={styles.deleteCard} disabled={busy} onClick={async () => { if (await onSend("DELETE", {}, `?kind=card&id=${card.id}`)) onClose(); }}>{tr ? "Kartı sil" : "Delete card"}</button></footer>
  </section></div>;
}
