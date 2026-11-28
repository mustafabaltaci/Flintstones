"use client"

import { useRouter } from "next/navigation"
import { useState, type FormEvent } from "react"

import { Button } from "@/components/ui/button"
import { recordFormData } from "@/lib/form-answers"

export function RecordForm({ endpoint, label, children, decisions, variant = "default" }: {
  endpoint: string
  label: string
  children?: React.ReactNode
  decisions?: boolean
  variant?: "default" | "outline" | "destructive"
}) {
  const router = useRouter()
  const [error, setError] = useState("")
  const [message, setMessage] = useState("")
  const [pending, setPending] = useState(false)

  async function submit(event: FormEvent<HTMLFormElement>) {
    event.preventDefault()
    if (pending) return
    setPending(true)
    setError("")
    setMessage("")
    const submitter = (event.nativeEvent as SubmitEvent).submitter
    const data = recordFormData(new FormData(event.currentTarget, submitter))

    try {
      const response = await fetch(endpoint, {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify(data),
      })
      const result = await response.json() as { error?: string; href?: string; message?: string }
      if (!response.ok) {
        setError(result.error ?? "The request could not be completed.")
      } else if (result.href) {
        router.push(result.href)
        router.refresh()
      } else {
        setMessage(result.message ?? "")
        router.refresh()
      }
    } catch {
      setError("Could not reach Birarada. Try again.")
    } finally {
      setPending(false)
    }
  }

  return (
    <form onSubmit={submit} aria-busy={pending} className="flex flex-col items-start gap-4">
      {children}
      {error && <p className="text-sm text-destructive" role="alert">{error}</p>}
      {message && <p className="text-sm text-muted-foreground" role="status">{message}</p>}
      {decisions ? (
        <div className="flex flex-wrap items-center gap-2">
          <Button disabled={pending} type="submit" name="decision" value="approved">{pending ? "Saving…" : label}</Button>
          <Button disabled={pending} type="submit" variant="outline" name="decision" value="rejected">Decline</Button>
        </div>
      ) : <Button disabled={pending} type="submit" variant={variant}>{pending ? "Saving…" : label}</Button>}
    </form>
  )
}

