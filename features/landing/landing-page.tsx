import {
  ArrowDownIcon,
  ArrowRightIcon,
  CalendarDaysIcon,
  ChevronDownIcon,
  ClipboardListIcon,
  GraduationCapIcon,
  HeartHandshakeIcon,
  Layers3Icon,
  Link2Icon,
  UsersRoundIcon,
} from "lucide-react"
import type { Metadata } from "next"
import Image from "next/image"
import Link from "next/link"

import { BrandLogo } from "@/components/chronicle/brand-logo"
import { BRAND } from "@/config/brand"
import { ModeToggle } from "@/kit/shell/mode-toggle"

import styles from "./landing-page.module.css"

export const landingMetadata: Metadata = {
  title: { absolute: "Birarada | Form groups and get work done together" },
  description: "Bring your class, club or event together. Invite members into one community, let them choose a group, and give each team a shared task board.",
}

const navigation = [
  { label: "Why Birarada", href: "#why-birarada" },
  { label: "How it works", href: "#how-it-works" },
  { label: "Who it’s for", href: "#who-its-for" },
  { label: "FAQ", href: "#faq" },
]

const benefits = [
  {
    title: "Bring everyone into one space",
    description: "A single community invite gives members one place to find groups and join the one that fits.",
    icon: Link2Icon,
  },
  {
    title: "Let people choose their team",
    description: "Create groups with a member limit. People see which groups have room and take an open spot themselves.",
    icon: UsersRoundIcon,
  },
  {
    title: "Give every task an owner",
    description: "Use your group’s board to assign tasks, add due dates and checklists, and keep the discussion with the work.",
    icon: ClipboardListIcon,
  },
]

const steps = [
  {
    title: "Create a community",
    description: "Add your groups and decide how many people each can take.",
    icon: Layers3Icon,
  },
  {
    title: "Share an invitation",
    description: "Send one link so members can join the community and pick a group with space.",
    icon: Link2Icon,
  },
  {
    title: "Start the work",
    description: "Activate the group’s board, add the first tasks and decide who does what.",
    icon: ClipboardListIcon,
  },
]

const audiences = [
  {
    title: "Classes & workshops",
    description: "Give students a clear way to choose a project group and keep track of their part of the assignment.",
    icon: GraduationCapIcon,
  },
  {
    title: "Clubs & societies",
    description: "Organize committees or project teams inside one community and give each group a place to plan its work.",
    icon: HeartHandshakeIcon,
  },
  {
    title: "Events & volunteer teams",
    description: "Open groups for event roles, set the number of spots and coordinate what needs to happen before the day.",
    icon: CalendarDaysIcon,
  },
]

const questions = [
  {
    question: "Do invitees need a Birarada account?",
    answer: "Yes. The invite link opens the community invitation. Members can sign in or create an account before joining.",
  },
  {
    question: "Can I set a limit on group size?",
    answer: "Yes. Set a member limit when you create a group. Members can join groups that still have an open spot.",
  },
  {
    question: "Who can access a group’s task board?",
    answer: "The board is available to members of that group and people who manage the community.",
  },
  {
    question: "What can I do on the task board?",
    answer: "Create and assign tasks, set due dates, track progress across lists, add checklists and discuss details in comments.",
  },
]

export function LandingPage() {
  return (
    <div className={styles.landing}>
      <a href="#main" className={styles.skipLink}>Skip to content</a>
      <header className={styles.header}>
        <nav aria-label="Main" className={`${styles.container} ${styles.navigation}`}>
          <Link href="/" className={styles.brand}><BrandLogo /></Link>
          <div className={styles.navLinks}>
            {navigation.map(({ href, label }) => <a key={href} href={href}>{label}</a>)}
          </div>
          <div className={styles.navActions}>
            <span className={styles.modeToggle}><ModeToggle /></span>
            <Link href="/sign-in" className={styles.signIn}>Sign in</Link>
            <Link href="/sign-up" className={`${styles.button} ${styles.navButton}`}>Create account</Link>
          </div>
        </nav>
      </header>

      <main id="main" tabIndex={-1}>
        <section className={`${styles.container} ${styles.hero}`} aria-labelledby="landing-title">
          <div className={styles.heroCopy}>
            <p className={styles.eyebrow}>Team formation &amp; project work</p>
            <h1 id="landing-title">{BRAND.tagline}.</h1>
            <p className={styles.heroDescription}>
              Bring your class, club or event together. Invite people into one community, let them choose a group, and give each team a board to get the work done.
            </p>
            <div className={styles.heroActions}>
              <Link href="/sign-up" className={`${styles.button} ${styles.accentButton}`}>
                Create an account <ArrowRightIcon aria-hidden="true" />
              </Link>
              <a href="#how-it-works" className={`${styles.button} ${styles.secondaryButton}`}>
                See how it works <ArrowDownIcon aria-hidden="true" />
              </a>
            </div>
          </div>
          <div className={styles.heroMedia}>
            <div className={styles.photoFrame}>
              <Image
                src="/landing/team-studio.webp"
                alt="Four teammates sharing ideas around a table in a sunlit studio"
                fill
                preload
                sizes="(max-width: 767px) calc(100vw - 52px), (max-width: 1279px) 47vw, 610px"
                className={styles.heroPhoto}
              />
            </div>
          </div>
        </section>

        <section id="why-birarada" className={styles.benefits} aria-labelledby="benefits-title">
          <div className={styles.container}>
            <div className={styles.sectionIntro}>
              <p className={styles.eyebrow}>Why Birarada</p>
              <h2 id="benefits-title">From finding a team to finishing the work.</h2>
            </div>
            <div className={styles.benefitGrid}>
              {benefits.map(({ title, description, icon: Icon }) => (
                <article key={title} className={styles.benefitCard}>
                  <span className={styles.benefitIcon}><Icon aria-hidden="true" /></span>
                  <h3>{title}</h3>
                  <p>{description}</p>
                </article>
              ))}
            </div>
          </div>
        </section>

        <section id="how-it-works" className={`${styles.container} ${styles.workflowSection}`} aria-labelledby="workflow-title">
          <div className={styles.workflow}>
            <div className={styles.workflowIntro}>
              <p className={styles.eyebrow}>How it works</p>
              <h2 id="workflow-title">Get a group from invite to first task.</h2>
              <Link href="/sign-up" className={`${styles.button} ${styles.accentButton}`}>
                Start your community <ArrowRightIcon aria-hidden="true" />
              </Link>
            </div>
            <ol className={styles.steps}>
              {steps.map(({ title, description, icon: Icon }) => (
                <li key={title} className={styles.step}>
                  <span className={styles.stepIcon}><Icon aria-hidden="true" /></span>
                  <div>
                    <h3>{title}</h3>
                    <p>{description}</p>
                  </div>
                </li>
              ))}
            </ol>
          </div>
        </section>

        <section id="who-its-for" className={`${styles.container} ${styles.audiences}`} aria-labelledby="audiences-title">
          <div className={styles.sectionIntro}>
            <p className={styles.eyebrow}>Who it’s for</p>
            <h2 id="audiences-title">For people who bring people together.</h2>
          </div>
          <div className={styles.audienceGrid}>
            {audiences.map(({ title, description, icon: Icon }) => (
              <article key={title} className={styles.audience}>
                <Icon aria-hidden="true" />
                <h3>{title}</h3>
                <p>{description}</p>
              </article>
            ))}
          </div>
        </section>

        <section id="faq" className={styles.faq} aria-labelledby="faq-title">
          <div className={`${styles.container} ${styles.faqLayout}`}>
            <h2 id="faq-title">Frequently asked questions</h2>
            <div className={styles.questions}>
              {questions.map(({ question, answer }) => (
                <details key={question}>
                  <summary>{question}<ChevronDownIcon aria-hidden="true" /></summary>
                  <p>{answer}</p>
                </details>
              ))}
            </div>
          </div>
        </section>

        <section className={`${styles.container} ${styles.closing}`} aria-labelledby="closing-title">
          <div className={styles.closingPanel}>
            <div>
              <h2 id="closing-title">Ready to bring your people together?</h2>
              <p>Create a community and share your first invite.</p>
            </div>
            <Link href="/sign-up" className={`${styles.button} ${styles.closingButton}`}>
              Create an account <ArrowRightIcon aria-hidden="true" />
            </Link>
          </div>
        </section>
      </main>

      <footer className={styles.footer}>
        <div className={`${styles.container} ${styles.footerLayout}`}>
          <Link href="/" className={styles.brand}><BrandLogo /></Link>
          <nav aria-label="Footer" className={styles.footerLinks}>
            {navigation.map(({ href, label }) => <a key={href} href={href}>{label}</a>)}
            <Link href="/terms">Terms of Service</Link>
            <Link href="/privacy">Privacy Policy</Link>
            <Link href="/sign-in">Sign in</Link>
          </nav>
        </div>
      </footer>
    </div>
  )
}
