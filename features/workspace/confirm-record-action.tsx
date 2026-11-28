import type { ReactNode } from "react"

import {
  AlertDialog, AlertDialogCancel, AlertDialogContent, AlertDialogDescription, AlertDialogFooter,
  AlertDialogHeader, AlertDialogTitle, AlertDialogTrigger,
} from "@/components/ui/alert-dialog"
import { Button } from "@/components/ui/button"
import { RecordForm } from "./record-form"

export function ConfirmRecordAction({ endpoint, label, title, description, children }: {
  endpoint: string
  label: string
  title: string
  description: string
  children?: ReactNode
}) {
  return (
    <AlertDialog>
      <AlertDialogTrigger render={<Button variant="outline" />}>{label}</AlertDialogTrigger>
      <AlertDialogContent>
        <AlertDialogHeader>
          <AlertDialogTitle>{title}</AlertDialogTitle>
          <AlertDialogDescription>{description}</AlertDialogDescription>
        </AlertDialogHeader>
        <AlertDialogFooter>
          <AlertDialogCancel>Cancel</AlertDialogCancel>
          <RecordForm endpoint={endpoint} label={label} variant="destructive">{children}</RecordForm>
        </AlertDialogFooter>
      </AlertDialogContent>
    </AlertDialog>
  )
}
