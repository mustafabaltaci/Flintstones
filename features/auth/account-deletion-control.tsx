"use client"

import { useState, type FormEvent } from "react"

import { Button } from "@/components/ui/button"
import { Dialog, DialogClose, DialogContent, DialogDescription, DialogFooter, DialogHeader, DialogTitle, DialogTrigger } from "@/components/ui/dialog"
import { Field, FieldError, FieldLabel } from "@/components/ui/field"
import { Input } from "@/components/ui/input"
import { Spinner } from "@/components/ui/spinner"

export function AccountDeletionControl() {
  const [confirmation, setConfirmation] = useState("")
  const [error, setError] = useState("")
  const [pending, setPending] = useState(false)

  async function removeAccount(event: FormEvent<HTMLFormElement>) {
    event.preventDefault()
    if (pending || confirmation !== "DELETE") return

    const password = new FormData(event.currentTarget).get("password")
    setError("")
    setPending(true)
    try {
      const response = await fetch("/api/account/delete", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ confirmation, password }),
      })
      if (response.ok) {
        window.location.replace("/sign-in?accountDeleted=1")
        return
      }

      const result = await response.json().catch(() => null)
      if (response.status === 401) setError("Your session expired. Sign in again to delete your account.")
      else if (response.status === 429) setError("Too many attempts. Wait a minute and try again.")
      else if (result?.code === "INVALID_PASSWORD") setError("The current password is incorrect.")
      else setError("Your account could not be deleted. Try again later.")
    } catch {
      setError("Your account could not be deleted. Try again later.")
    } finally {
      setPending(false)
    }
  }

  return (
    <Dialog onOpenChange={(open, details) => {
      if (pending && !open) {
        details.cancel()
        return
      }
      if (open) {
        setConfirmation("")
        setError("")
      }
    }}>
      <DialogTrigger render={<Button variant="destructive" />}>Delete account</DialogTrigger>
      <DialogContent className="max-h-[calc(100dvh-2rem)] overflow-y-auto sm:max-w-md" showCloseButton={false}>
        <DialogHeader>
          <DialogTitle>Delete your Birarada account?</DialogTitle>
          <DialogDescription>
            Your profile, memberships, answers, and uploads will be deleted. Other members will lose access to communities you own and groups you lead. This cannot be undone.
          </DialogDescription>
        </DialogHeader>
        <form className="grid gap-4" onSubmit={removeAccount}>
          <Field>
            <FieldLabel htmlFor="delete-account-password">Current password</FieldLabel>
            <Input id="delete-account-password" name="password" type="password" autoComplete="current-password" maxLength={72} readOnly={pending} required />
          </Field>
          <Field>
            <FieldLabel htmlFor="delete-account-confirmation">Type DELETE to confirm</FieldLabel>
            <Input id="delete-account-confirmation" value={confirmation} onChange={(event) => setConfirmation(event.target.value)} autoComplete="off" autoCapitalize="characters" spellCheck={false} readOnly={pending} required />
          </Field>
          <FieldError>{error}</FieldError>
          <DialogFooter>
            <DialogClose render={<Button variant="outline" disabled={pending} />}>Keep account</DialogClose>
            <Button variant="destructive" type="submit" disabled={pending || confirmation !== "DELETE"}>
              {pending && <Spinner data-icon="inline-start" />}
              {pending ? "Deleting" : "Delete permanently"}
            </Button>
          </DialogFooter>
        </form>
      </DialogContent>
    </Dialog>
  )
}
