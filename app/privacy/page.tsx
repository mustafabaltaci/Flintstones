import { legalLocale, PolicyPage, policyMetadata } from "@/features/legal/policy-page"

export async function generateMetadata({ searchParams }: PageProps<"/privacy">) {
  return policyMetadata(legalLocale((await searchParams).lang), "privacy")
}

export default async function Page({ searchParams }: PageProps<"/privacy">) {
  return <PolicyPage locale={legalLocale((await searchParams).lang)} kind="privacy" />
}
