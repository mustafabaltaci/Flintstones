import { legalLocale, PolicyPage, policyMetadata } from "@/features/legal/policy-page"

export async function generateMetadata({ searchParams }: PageProps<"/terms">) {
  return policyMetadata(legalLocale((await searchParams).lang), "terms")
}

export default async function Page({ searchParams }: PageProps<"/terms">) {
  return <PolicyPage locale={legalLocale((await searchParams).lang)} kind="terms" />
}
