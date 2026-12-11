export type QStatus = 'open' | 'answered' | 'dropped'
// n: the digit Greg answers with, 1-9 then 0.
export type Question = { n: number; question: string; context: string; options: string[]; status: QStatus; at: number; answer?: string }
// One line of bazgroly/orch/<group>/decisions.md: "YYYY-MM-DD HH:MM | slug | decision | reason".
export type Decision = { time: string; slug: string; decision: string; reason: string }

declare module 'claude-code' {
  interface PluginState {
    qpanel: { questions: Question[]; decisions: Decision[]; expanded: string[] }
  }
}
