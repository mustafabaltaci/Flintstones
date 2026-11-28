"use client"

import { AlertCircleIcon } from "lucide-react"
import Link from "next/link"
import { useState } from "react"

import { Alert, AlertDescription } from "@/components/ui/alert"
import { Button } from "@/components/ui/button"
import { Field, FieldDescription, FieldError, FieldGroup, FieldLabel } from "@/components/ui/field"
import { Input } from "@/components/ui/input"
import { Spinner } from "@/components/ui/spinner"
import { authClient } from "@/kit/auth/auth-client"
import { StrengthMeter } from "@/kit/auth/password-strength"
import { authLink } from "@/lib/invitations"
import { termsVersion } from "@/lib/legal-versions"

import { AuthHeader } from "./auth-shell"
import { PasswordInput } from "./password-input"
import { emailError, messageOf, PASSWORD_MINIMUM, passwordError } from "./validate"

type Values = { name: string; email: string; password: string }
type Errors = Partial<Record<keyof Values | "terms", string>>

export function SignUpForm({ next }: { next: string }) {
  const [values, setValues] = useState<Values>({ name: "", email: "", password: "" })
  const [errors, setErrors] = useState<Errors>({})
  const [formError, setFormError] = useState<string>()
  const [pending, setPending] = useState(false)

  function update(field: keyof Values) {
    return (event: React.ChangeEvent<HTMLInputElement>) => {
      setValues((current) => ({ ...current, [field]: event.target.value }))
      setErrors((current) => ({ ...current, [field]: undefined }))
    }
  }

  async function onSubmit(event: React.FormEvent<HTMLFormElement>) {
    event.preventDefault()
    if (pending) return
    const acceptedTerms = new FormData(event.currentTarget).get("termsVersion")
    const found: Errors = {
      name: values.name.trim() ? undefined : "Enter your name.",
      email: emailError(values.email),
      password: passwordError(values.password),
      terms: acceptedTerms === termsVersion ? undefined : "Accept the Terms of Service to create an account.",
    }
    setErrors(found)
    setFormError(undefined)
    const first = (Object.keys(found) as (keyof Errors)[]).find((key) => found[key])
    if (first) {
      event.currentTarget.querySelector<HTMLElement>(`#sign-up-${first}`)?.focus()
      return
    }
    setPending(true)
    try {
      await authClient.signUp({
        name: values.name.trim(),
        email: values.email.trim(),
        password: values.password,
        termsVersion,
      })
      window.location.replace(new URL(next, window.location.origin))
    } catch (error) {
      setFormError(messageOf(error))
      setPending(false)
    }
  }

  return (
    <>
      <AuthHeader
        title="Create your account"
        description={
          <>
            Already have one?{" "}
            <Link href={authLink("/sign-in", next)} className="font-medium text-primary underline-offset-4 hover:underline">
              Sign in
            </Link>
          </>
        }
      />
      <form noValidate onSubmit={onSubmit}>
        <FieldGroup className="gap-5">
          {formError && (
            <Alert variant="destructive">
              <AlertCircleIcon />
              <AlertDescription>{formError}</AlertDescription>
            </Alert>
          )}
          <Field data-invalid={!!errors.name || undefined}>
            <FieldLabel htmlFor="sign-up-name">Full name</FieldLabel>
            <Input
              id="sign-up-name"
              name="name"
              autoComplete="name"
              maxLength={100}
              autoFocus
              className="h-9"
              value={values.name}
              onChange={update("name")}
              aria-invalid={!!errors.name || undefined}
              aria-describedby={errors.name ? "sign-up-name-error" : undefined}
            />
            <FieldError id="sign-up-name-error">{errors.name}</FieldError>
          </Field>
          <Field data-invalid={!!errors.email || undefined}>
            <FieldLabel htmlFor="sign-up-email">Email</FieldLabel>
            <Input
              id="sign-up-email"
              name="email"
              type="email"
              inputMode="email"
              autoComplete="email"
              maxLength={254}
              className="h-9"
              value={values.email}
              onChange={update("email")}
              aria-invalid={!!errors.email || undefined}
              aria-describedby={errors.email ? "sign-up-email-error" : undefined}
            />
            <FieldError id="sign-up-email-error">{errors.email}</FieldError>
          </Field>
          <Field data-invalid={!!errors.password || undefined}>
            <FieldLabel htmlFor="sign-up-password">Password</FieldLabel>
            <PasswordInput
              id="sign-up-password"
              name="password"
              autoComplete="new-password"
              value={values.password}
              onChange={update("password")}
              aria-invalid={!!errors.password || undefined}
              aria-describedby={errors.password ? "sign-up-password-error sign-up-password-strength" : "sign-up-password-hint sign-up-password-strength"}
            />
            <StrengthMeter id="sign-up-password-strength" password={values.password} />
            {errors.password ? (
              <FieldError id="sign-up-password-error">{errors.password}</FieldError>
            ) : (
              <FieldDescription id="sign-up-password-hint">At least {PASSWORD_MINIMUM} characters. A short phrase is stronger than a clever word.</FieldDescription>
            )}
          </Field>
          <Field data-invalid={!!errors.terms || undefined}>
            <label htmlFor="sign-up-terms" className="flex items-center gap-2 text-sm font-medium">
              <input
                id="sign-up-terms"
                name="termsVersion"
                type="checkbox"
                className="size-4 shrink-0 accent-primary"
                value={termsVersion}
                required
                aria-invalid={!!errors.terms || undefined}
                aria-describedby={errors.terms ? "sign-up-terms-error" : undefined}
                onChange={() => setErrors((current) => ({ ...current, terms: undefined }))}
              />
              I accept the Terms of Service.
            </label>
            <FieldDescription>
              <Link href="/terms" target="_blank" rel="noopener">Terms of Service</Link>
              {" · "}
              <Link href="/privacy" target="_blank" rel="noopener">Privacy Policy</Link>
            </FieldDescription>
            <FieldError id="sign-up-terms-error">{errors.terms}</FieldError>
          </Field>
          <Button type="submit" size="lg" className="h-9 w-full" disabled={pending}>
            {pending && <Spinner data-icon="inline-start" />}
            {pending ? "Creating account" : "Create account"}
          </Button>
        </FieldGroup>
      </form>
    </>
  )
}
