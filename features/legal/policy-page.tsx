import type { Metadata } from "next"
import Link from "next/link"

import { BrandLogo } from "@/components/chronicle/brand-logo"
import { getCurrentSession } from "@/lib/auth"
import { accountDeletionPath, authLink } from "@/lib/invitations"
import { privacyVersion, termsVersion } from "@/lib/legal-versions"

type Locale = "en" | "tr"
type PolicyKind = "privacy" | "terms"
type Section = { title: string; text: string[]; id?: string }

const titles = {
  en: { privacy: "Privacy Policy", terms: "Terms of Service" },
  tr: { privacy: "Gizlilik Politikası", terms: "Kullanım Koşulları" },
}

export function legalLocale(lang: string | string[] | undefined): Locale {
  return lang === "tr" ? "tr" : "en"
}

export function policyMetadata(locale: Locale, kind: PolicyKind): Metadata {
  return {
    title: titles[locale][kind],
    alternates: { languages: { en: policyPath(kind, "en"), tr: policyPath(kind, "tr") } },
  }
}

function policyPath(kind: PolicyKind, locale: Locale) {
  return "/" + kind + (locale === "tr" ? "?lang=tr" : "")
}

const privacy: Record<Locale, Section[]> = {
  en: [
    {
      title: "Information we collect",
      text: [
        "When you create an account, we collect your email address, display name, and language preference. We store a password hash and record which version of the Terms of Service you accepted and when. To keep your session secure, we process session identifiers, IP addresses, browser information, and sign-in attempts.",
        "When you use Birarada, we store the communities and groups you create or join, invitations and applications, answers to participation questions, and any optional age range and profile note you provide. We also store the images, tasks, comments, and other workspace content you add.",
      ],
    },
    {
      title: "How we use and share information",
      text: [
        "We use this information to operate and secure accounts, show membership and workspace information, administer invitations and applications, and send service notifications when enabled.",
        "People with an invitation link can see the invitation preview and its banner. Community and group information, including profile details and answers, is available to members or administrators according to their access and the question’s audience. Group workspace content is available to group members. Your account email is used for sign-in and service messages.",
        "The application, database, and processed images run on the project’s server. If email notifications are enabled, Resend receives the recipient address and the notification content needed for delivery. We may disclose information when legally required. We do not sell personal information or use it for advertising.",
      ],
    },
    {
      title: "Images and cookies",
      text: [
        "The app re-encodes uploaded banners as WebP and stores the processed copy without the source metadata. Anyone with the image URL can view that copy.",
        "Birarada uses session cookies to keep you signed in. The current version uses no advertising or analytics cookies.",
      ],
    },
    {
      id: "account-deletion",
      title: "Account deletion and retention",
      text: [
        "You can permanently delete your account in Account settings. This ends all your sessions and removes your account, profile, memberships, answers, uploaded images, and the communities you own. Groups you lead in other communities are also deleted, along with their shared content.",
        "Tasks, comments, and other shared content in surviving groups may stay available to their members with your account attribution removed. Information already delivered in emails, and copies in backups or provider logs, may persist. The project operator is still finalizing the retention periods for those copies.",
      ],
    },
    {
      title: "Your privacy choices",
      text: [
        "You can update your display name and notification language in your profile. Where applicable, you may also ask the data controller about processing, request access or correction, ask who receives your data, or request erasure when the legal requirements are met.",
        "Use fictitious participant details when testing with children’s profiles. Birarada does not currently provide a verified parent or guardian process.",
      ],
    },
  ],
  tr: [
    {
      title: "Topladığımız bilgiler",
      text: [
        "Hesap oluşturduğunda e-posta adresini, görünen adını ve dil tercihini alırız. Parolanın özetini saklarız. Kullanım Koşulları’nın hangi sürümünü ne zaman kabul ettiğini de kaydederiz. Oturumunun güvenliği için oturum kimliklerini, IP adresini, tarayıcı bilgilerini ve giriş denemelerini işleriz.",
        "Birarada’yı kullanırken oluşturduğun veya katıldığın toplulukları ve grupları, davetleri, başvuruları, katılım sorularına verdiğin yanıtları ve paylaştığın isteğe bağlı yaş aralığı ile profil notunu saklarız. Yüklediğin görseller, görevler, yorumlar ve diğer çalışma alanı içerikleri de saklanır.",
      ],
    },
    {
      title: "Bilgileri nasıl kullanır ve paylaşırız?",
      text: [
        "Bu bilgileri hesapları işletmek ve korumak, üyelik ve çalışma alanı bilgilerini göstermek, davetleri ve başvuruları yönetmek ve etkinleştirildiyse hizmet bildirimlerini göndermek için kullanırız.",
        "Davet bağlantısına sahip olanlar davet önizlemesini ve kapak görselini görebilir. Profil bilgileri ve yanıtlar dahil topluluk ve grup bilgileri, erişim yetkisine ve sorunun hedef kitlesine göre üyelere veya yöneticilere gösterilir. Grup çalışma alanı içeriklerini grup üyeleri görebilir. Hesap e-postan giriş ve hizmet mesajları için kullanılır.",
        "Uygulama, veritabanı ve işlenen görseller proje sunucusunda barındırılır. E-posta bildirimleri etkinleştirilirse Resend, iletim için gereken alıcı adresini ve bildirim içeriğini alır. Hukuki bir zorunluluk varsa bilgileri yetkili mercilerle paylaşabiliriz. Kişisel verileri satmıyor veya reklam amacıyla kullanmıyoruz.",
      ],
    },
    {
      title: "Görseller ve çerezler",
      text: [
        "Uygulama, yüklediğin kapak görsellerini WebP biçiminde yeniden kodlar ve kaynak görselin üst verilerini içermeyen işlenmiş kopyayı saklar. Görselin bağlantısına sahip olan herkes bu kopyayı görebilir.",
        "Birarada, oturumunun açık kalması için oturum çerezleri kullanır. Bu sürümde reklam veya analiz çerezleri kullanılmaz.",
      ],
    },
    {
      id: "account-deletion",
      title: "Hesap silme ve saklama",
      text: [
        "Hesap ayarlarından hesabını kalıcı olarak silebilirsin. İşlem tüm oturumlarını kapatır, hesabını, profilini, üyeliklerini, yanıtlarını, yüklediğin görselleri ve sahibi olduğun toplulukları kaldırır. Başka topluluklarda lideri olduğun gruplar da ortak içerikleriyle birlikte silinir.",
        "Açık kalan gruplardaki görev, yorum ve diğer ortak içerikler, hesabınla olan bağlantıları kaldırıldıktan sonra grup üyelerine görünmeye devam edebilir. Daha önce gönderilmiş e-postalardaki bilgiler ile yedeklerde ve hizmet sağlayıcı günlüklerinde bulunan kopyalar bir süre kalabilir. Proje işletmecisi bu kopyaların saklama sürelerini henüz kesinleştirmedi.",
      ],
    },
    {
      title: "Gizlilik seçeneklerin",
      text: [
        "Profilinden görünen adını ve bildirim dilini değiştirebilirsin. Uygulanabildiği durumlarda veri sorumlusundan kişisel verilerinin işlenmesine ilişkin bilgi alabilir, erişim veya düzeltme isteyebilir, verilerinin kimlere aktarıldığını öğrenebilir ve yasal şartlar sağlandığında silinmesini talep edebilirsin.",
        "Çocuk profillerini test ederken kurgusal katılımcı bilgileri kullan. Birarada’da doğrulanmış ebeveyn veya veli süreci henüz bulunmuyor.",
      ],
    },
  ],
};

const terms: Record<Locale, Section[]> = {
  en: [
    {
      title: "Using Birarada",
      text: [
        "Birarada is a course project for creating communities, forming groups, and working together. Keep your sign-in details secure and use an email address you control. Use your own account and follow the participation rules of the communities you join.",
      ],
    },
    {
      title: "Community questions and content",
      text: [
        "Community owners are responsible for choosing relevant, lawful questions and explaining who can see the answers. Do not ask for or share passwords, identity numbers, financial credentials, health information, or other sensitive details through Birarada. Use fictitious details for any child profiles you create during testing.",
        "Only upload material you have permission to share. Birarada stores and displays content to provide the service and apply the access settings for the community, group, or invitation.",
      ],
    },
    {
      title: "Conduct and access",
      text: [
        "Do not use Birarada to harass, threaten, impersonate, or defraud anyone. Respect other people’s rights and the site’s access controls. We may remove content or restrict access to protect participants, the service, or the rights of others.",
      ],
    },
    {
      id: "account-deletion",
      title: "Closing your account",
      text: [
        "You can delete your account in Account settings. Your communities and any groups you lead will also be deleted. Account deletion is permanent. See the Privacy Policy for details about shared content and data retention.",
      ],
    },
    {
      title: "Availability and changes",
      text: [
        "As the project evolves, features may change or become unavailable. The site lists the latest version of these terms. Rights and obligations that apply by law continue to apply.",
      ],
    },
  ],
  tr: [
    {
      title: "Birarada’yı kullanma",
      text: [
        "Birarada, topluluk kurmak, gruplar oluşturmak ve birlikte çalışmak için geliştirilmiş bir ders projesidir. Giriş bilgilerini güvenli tut ve kontrol ettiğin bir e-posta adresi kullan. Kendi hesabını kullan ve katıldığın toplulukların katılım kurallarına uy.",
      ],
    },
    {
      title: "Topluluk soruları ve içerik",
      text: [
        "Topluluk sahipleri, amaca uygun ve hukuka uygun sorular seçmekten ve yanıtları kimlerin görebileceğini açıklamaktan sorumludur. Birarada üzerinden parola, kimlik numarası, finansal giriş bilgisi, sağlık bilgisi veya başka hassas bilgiler isteme ve paylaşma. Test için oluşturduğun çocuk profillerinde kurgusal bilgiler kullan.",
        "Paylaşma iznin olan içerikleri yükle. Birarada, hizmeti sunmak ve topluluk, grup veya davet erişim kurallarını uygulamak için içerikleri saklar ve gösterir.",
      ],
    },
    {
      title: "Davranış ve erişim",
      text: [
        "Birarada’yı taciz, tehdit, başkası gibi davranma veya dolandırıcılık amacıyla kullanma. Başkalarının haklarına ve sitenin erişim kurallarına saygı göster. Katılımcıları, hizmeti veya başkalarının haklarını korumak için içeriği kaldırabilir ya da erişimi kısıtlayabiliriz.",
      ],
    },
    {
      id: "account-deletion",
      title: "Hesabını kapatma",
      text: [
        "Hesap ayarlarından hesabını silebilirsin. Sahibi olduğun topluluklar ve lideri olduğun gruplar da silinir. Hesap silme işlemi geri alınamaz. Ortak içeriklerin ve verilerin ne kadar süre saklanabileceğini Gizlilik Politikası’ndan inceleyebilirsin.",
      ],
    },
    {
      title: "Kullanılabilirlik ve değişiklikler",
      text: [
        "Proje ilerledikçe özellikler değişebilir veya kullanımdan kaldırılabilir. Koşulların güncel sürümü bu sayfada yayımlanır. Yasadan doğan hak ve yükümlülükler geçerliliğini korur.",
      ],
    },
  ],
};

export async function PolicyPage({ locale, kind }: { locale: Locale; kind: PolicyKind }) {
  const tr = locale === "tr"
  const isPrivacy = kind === "privacy"
  const otherKind = isPrivacy ? "terms" : "privacy"
  const version = isPrivacy ? privacyVersion : termsVersion
  const updated = new Intl.DateTimeFormat(tr ? "tr-TR" : "en-GB", { dateStyle: "long", timeZone: "UTC" }).format(new Date(version))
  const operator = process.env.BIRARADA_LEGAL_NAME?.trim()
  const address = process.env.BIRARADA_LEGAL_ADDRESS?.trim()
  const email = process.env.BIRARADA_LEGAL_EMAIL?.trim()
  const empty = tr ? "Doldurulacak" : "To be filled in"
  const deletionHref = isPrivacy && await getCurrentSession() ? accountDeletionPath : authLink("/sign-in", accountDeletionPath)

  return (
    <div lang={locale} className="min-h-svh bg-background text-foreground">
      <header className="mx-auto flex w-full max-w-7xl flex-wrap items-center justify-between gap-x-6 gap-y-3 border-b px-4 py-5 sm:px-8">
        <Link href="/" aria-label={tr ? "Birarada ana sayfası" : "Birarada home"}><BrandLogo /></Link>
        <nav aria-label={tr ? "Yasal sayfalar" : "Legal pages"} className="flex flex-wrap gap-x-5 gap-y-2 text-sm">
          <Link href={policyPath(otherKind, locale)} className="text-muted-foreground underline-offset-4 hover:underline">{titles[locale][otherKind]}</Link>
          <Link href={policyPath(kind, tr ? "en" : "tr")} hrefLang={tr ? "en" : "tr"} lang={tr ? "en" : "tr"} className="font-medium text-primary underline-offset-4 hover:underline">
            {tr ? "English" : "Türkçe"}
          </Link>
        </nav>
      </header>
      <main className="mx-auto w-full max-w-3xl px-4 py-12 sm:px-8 sm:py-16">
        <h1 className="text-3xl font-semibold tracking-tight sm:text-5xl">{titles[locale][kind]}</h1>
        <p className="mt-3 text-sm text-muted-foreground">{tr ? "Son güncelleme" : "Last updated"} <time dateTime={version}>{updated}</time></p>
        <p className="mt-6 rounded-lg border bg-muted/50 p-4 text-sm text-muted-foreground">
          {tr ? "Birarada, ücretsiz bir dönem projesidir." : "Birarada is a free course project."}
        </p>
        <div className="mt-7">
          {(isPrivacy ? privacy : terms)[locale].map((section) => (
            <section className="scroll-mt-4 space-y-3 border-t py-6" key={section.title} id={section.id}>
              <h2 className="text-xl font-semibold">{section.title}</h2>
              {section.text.map((paragraph) => <p className="text-base leading-relaxed text-muted-foreground" key={paragraph}>{paragraph}</p>)}
              {section.id === "account-deletion" && (
                <Link className="font-medium text-primary underline underline-offset-4" href={isPrivacy ? deletionHref : policyPath("privacy", locale) + "#account-deletion"}>
                  {isPrivacy ? (tr ? "Hesap silme ayarlarına git" : "Go to account deletion settings") : (tr ? "Silme ve saklama ayrıntıları" : "Deletion and retention details")}
                </Link>
              )}
            </section>
          ))}
          <section className="space-y-3 border-t py-6">
            <h2 className="text-xl font-semibold">{tr ? "İşletmeci ve iletişim" : "Operator and contact"}</h2>
            <dl className="grid gap-3 text-sm text-muted-foreground">
              <div><dt className="font-medium text-foreground">{tr ? "İşletmecinin hukuki adı" : "Operator’s legal name"}</dt><dd>{operator || empty}</dd></div>
              <div><dt className="font-medium text-foreground">{tr ? "Başvuru adresi" : "Mailing address"}</dt><dd>{address || empty}</dd></div>
              <div><dt className="font-medium text-foreground">{tr ? "İletişim e-postası" : "Contact email"}</dt><dd>{email ? <a href={"mailto:" + email} className="text-primary underline underline-offset-4">{email}</a> : empty}</dd></div>
            </dl>
            {isPrivacy && (
              <p className="text-sm text-muted-foreground">
                {tr ? "Veri sorumlusu, işleme şartları, saklama süreleri ve veri aktarımı ayrıntıları doldurulacak." : "Data controller, legal bases, retention periods, and transfer details are to be filled in."}
              </p>
            )}
          </section>
        </div>
      </main>
    </div>
  )
}
