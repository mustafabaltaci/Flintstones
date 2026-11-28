"use client"

import { CheckIcon, CopyIcon } from "lucide-react"
import { useRef, useState } from "react"

import { Button } from "@/components/ui/button"
import { Input } from "@/components/ui/input"

export function InviteLink({ href }: { href: string }) {
  const input = useRef<HTMLInputElement>(null)
  const [copied, setCopied] = useState(false)

  async function copy() {
    try {
      await navigator.clipboard.writeText(href)
      setCopied(true)
    } catch {
      input.current?.focus()
      input.current?.select()
    }
  }

  return (
    <div className="flex w-full flex-wrap gap-2">
      <Input ref={input} aria-label="Invitation link" readOnly value={href} className="min-w-40 flex-1" />
      <Button type="button" variant="outline" onClick={copy}>{copied ? <CheckIcon /> : <CopyIcon />}{copied ? "Copied" : "Copy link"}</Button>
      <span role="status" className="sr-only">{copied && "Invitation link copied"}</span>
    </div>
  )
}

